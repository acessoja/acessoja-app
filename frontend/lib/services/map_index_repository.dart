import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;

import '../config.dart';
import '../models/map_place.dart';
import 'app_http.dart';
import 'card127_performance_probe.dart';
import 'offline_repository.dart';
import 'places_service.dart';

class MapIndexSnapshot {
  const MapIndexSnapshot({
    required this.places,
    required this.version,
    required this.etag,
    required this.complete,
    required this.storedAt,
    required this.coverage,
  });

  final List<MapPlace> places;
  final String version;
  final String etag;
  final bool complete;
  final DateTime storedAt;
  final Map<String, dynamic> coverage;
}

class MapIndexRepository {
  MapIndexRepository({
    Future<SharedPreferences> Function()? preferences,
    DateTime Function()? clock,
  }) : _preferences = preferences ?? (() => SharedPreferences.getInstance()),
       _clock = clock ?? DateTime.now;

  static const schemaVersion = 1;
  static const storageKey = 'public_map_index_v1';
  static const endpointPath = '/api/locais/indice-mapa/';
  static const maxPlaces = 5000, maxBytes = 4 * 1024 * 1024;
  static const ttl = Duration(days: 30);
  final Future<SharedPreferences> Function() _preferences;
  final DateTime Function() _clock;

  Future<MapIndexSnapshot?> readCached() async {
    final prefs = await _preferences();
    final encoded = prefs.getString(storageKey);
    if (encoded == null) return null;
    try {
      if (utf8.encode(encoded).length > maxBytes) {
        throw const FormatException('Map index budget');
      }
      final raw = jsonDecode(encoded);
      if (raw is! Map ||
          raw['schema_version'] != schemaVersion ||
          raw['catalog_version'] is! String ||
          raw['etag'] is! String ||
          raw['complete'] is! bool ||
          raw['stored_at'] is! String ||
          raw['coverage'] is! Map ||
          raw['results'] is! List) {
        throw const FormatException('Invalid saved map index');
      }
      final places = _parsePlaces(raw['results'] as List);
      final storedAt = DateTime.parse(raw['stored_at'] as String);
      if (_clock().difference(storedAt) >= ttl ||
          storedAt.isAfter(_clock()) ||
          places.length > maxPlaces) {
        throw const FormatException('Expired map index');
      }
      if (places.length != (raw['results'] as List).length) {
        throw const FormatException('Invalid saved map index entries');
      }
      return MapIndexSnapshot(
        places: List.unmodifiable(
          places.map(
            (p) => p.isExternal
                ? MapPlace.external({
                    ...p.data,
                    '_saved_at': storedAt.toUtc().toIso8601String(),
                  })
                : MapPlace.internal({
                    ...p.data,
                    '_saved_at': storedAt.toUtc().toIso8601String(),
                  }),
          ),
        ),
        version: raw['catalog_version'] as String,
        etag: raw['etag'] as String,
        complete: raw['complete'] as bool,
        storedAt: DateTime.parse(raw['stored_at'] as String),
        coverage: Map<String, dynamic>.unmodifiable(
          Map<String, dynamic>.from(raw['coverage'] as Map),
        ),
      );
    } on Object {
      await prefs.remove(storageKey);
      return null;
    }
  }

  Future<MapIndexSnapshot> refresh({MapIndexSnapshot? cached}) async {
    final started = _clock();
    final previous = cached ?? await readCached();
    final requestClock = Stopwatch()..start();
    late final http.Response response;
    try {
      response = await AppHttp.getPublic(
        Uri.parse('${Config.baseUrl}$endpointPath'),
        headers: {
          if (previous != null && previous.etag.isNotEmpty)
            'If-None-Match': previous.etag,
        },
      );
    } on Object catch (error) {
      Card127PerformanceProbe.duration(
        'map_index_http_response',
        requestClock,
        fields: {
          'outcome': 'transport_error',
          'error_type': error.runtimeType.toString(),
        },
      );
      rethrow;
    }
    Card127PerformanceProbe.duration(
      'map_index_http_response',
      requestClock,
      fields: {
        'status_code': response.statusCode,
        'response_bytes': response.bodyBytes.length,
        'outcome': response.statusCode == 304 ? 'not_modified' : 'body',
        'had_cached_index': previous != null,
      },
    );
    if (response.statusCode == 304) {
      if (previous == null) {
        throw const FormatException('Map index returned 304 without cache');
      }
      final refreshed = MapIndexSnapshot(
        places: previous.places,
        version: previous.version,
        etag: previous.etag,
        complete: previous.complete,
        storedAt: started,
        coverage: previous.coverage,
      );
      await _store(refreshed);
      return refreshed;
    }
    if (response.statusCode != 200) {
      throw PlacesException.fromResponse(response);
    }
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (body is! Map ||
        body['schema_version'] != schemaVersion ||
        body['catalog_version'] is! String ||
        body['municipality'] is! String ||
        body['count'] is! int ||
        body['complete'] is! bool ||
        body['coverage'] is! Map ||
        body['results'] is! List ||
        body['count'] != (body['results'] as List).length) {
      throw const FormatException('Invalid public map index');
    }
    final places = _parsePlaces(body['results'] as List);
    if (places.length > maxPlaces ||
        places.length != (body['results'] as List).length ||
        (places.map((place) => place.id).toSet().length != places.length)) {
      throw const FormatException(
        'Duplicate or invalid public map index entry',
      );
    }
    final etag = response.headers['etag'];
    if (etag == null || etag.isEmpty) {
      throw const FormatException('Public map index has no ETag');
    }
    final snapshot = MapIndexSnapshot(
      places: List.unmodifiable(places),
      version: body['catalog_version'] as String,
      etag: etag,
      complete: body['complete'] as bool,
      storedAt: started,
      coverage: Map<String, dynamic>.unmodifiable(
        Map<String, dynamic>.from(body['coverage'] as Map),
      ),
    );
    if (!snapshot.complete && previous?.complete == true) {
      return previous!;
    }
    await _store(snapshot);
    return snapshot;
  }

  Future<void> _store(MapIndexSnapshot snapshot) async {
    final prefs = await _preferences();
    final previous = await readCached();
    if (previous != null && previous.storedAt.isAfter(snapshot.storedAt)) {
      return;
    }
    final encoded = jsonEncode({
      'schema_version': schemaVersion,
      'catalog_version': snapshot.version,
      'etag': snapshot.etag,
      'complete': snapshot.complete,
      'stored_at': snapshot.storedAt.toUtc().toIso8601String(),
      'coverage': snapshot.coverage,
      'results': [
        for (final place in snapshot.places)
          OfflineRepository.publicPlace(place.toMap()),
      ],
    });
    if (utf8.encode(encoded).length > maxBytes) {
      throw const FormatException('Map index budget');
    }
    await prefs.setString(storageKey, encoded);
  }

  List<MapPlace> _parsePlaces(List raw) => [
    for (final value in raw)
      if (value is Map) _parsePlace(Map<String, dynamic>.from(value)),
  ];

  MapPlace _parsePlace(Map<String, dynamic> value) {
    final place = value['id_local'] != null
        ? MapPlace.internal(value)
        : MapPlace.external(value);
    if (value['canonical_id'] != place.id || !place.hasCoordinates) {
      throw const FormatException('Map index identity or coordinates invalid');
    }
    return place;
  }
}
