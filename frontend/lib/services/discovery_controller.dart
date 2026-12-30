import 'offline_repository.dart';
import 'offline_status.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../models/map_place.dart' show MapPlace, mapDistanceMeters;
import '../models/discovery_query.dart';
import 'app_http.dart';
import 'places_service.dart';

class DiscoveryController extends ChangeNotifier {
  final PlacesService service;
  final bool catalog;
  DiscoveryController({
    this.service = const PlacesService(),
    this.catalog = false,
  }) {
    AppHttp.sessionRevision.addListener(_sessionChanged);
    OfflineStatus.instance.retries.addListener(_retryOffline);
  }
  void _retryOffline() {
    if (!_disposed && !loading && (error != null || places.any((p) => p.data['_saved_at'] != null))) reset(query);
  }
  DiscoveryQuery query = DiscoveryQuery();
  List<MapPlace> places = [];
  int count = 0, _generation = 0;
  bool loading = false, _disposed = false, _loadingRemaining = false;
  bool get loadingRemaining => _loadingRemaining;
  Object? error;
  String? next;
  String? catalogVersion;
  bool complete = true, available = true, restartRequired = false;
  static const maxLoaded = 1000;
  bool get atLimit =>
      (catalog || query.unified) && places.length >= maxLoaded && next != null;
  Timer? _timer;
  final _visited = <String>{};
  bool _firstPending = true;
  void _emit() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _sessionChanged() {
    places = [];
    count = 0;
    next = null;
    reset(DiscoveryQuery());
  }

  void reset(DiscoveryQuery value, {bool debounce = false}) {
    _generation++;
    _timer?.cancel();
    final changed = query.identity != value.identity;
    query = value;
    if (changed) {
      places = [];
      count = 0;
      next = null;
    }
    _firstPending = true;
    catalogVersion = null;
    restartRequired = false;
    error = null;
    loading = false;
    _visited.clear();
    _emit();
    if (debounce) {
      _timer = Timer(const Duration(milliseconds: 350), load);
    } else {
      unawaited(load());
    }
  }

  Future<void> load() async {
    if (_disposed ||
        loading ||
        (!_firstPending && atLimit) ||
        restartRequired) {
      return;
    }
    final generation = _generation, session = AppHttp.sessionRevision.value;
    final first = _firstPending;
    final link = first ? null : next;
    if (!first && link == null) {
      return;
    }
    loading = true;
    error = null;
    _emit();
    try {
      final endpoint = Uri.parse(
        '${Config.baseUrl}/api/locais/${catalog ? 'catalogo/' : ''}',
      );
      final uri = link == null
          ? endpoint.replace(queryParameters: query.parameters)
          : endpoint.resolve(link);
      final identity = pageIdentity(uri);
      if (_visited.contains(identity)) {
        throw const FormatException('Cyclic discovery page');
      }
      final page = catalog
          ? await service.fetchCatalogPage(
              query: query,
              next: link,
              version: catalogVersion,
            )
          : await service.fetchDiscoveryPage(query: query, next: link);
      if (_disposed ||
          generation != _generation ||
          session != AppHttp.sessionRevision.value) {
        return;
      }
      _visited.add(identity);
      places = {
        for (final p in [...(first ? <MapPlace>[] : places), ...page.places])
          p.id: p,
      }.values.toList();
      next = page.next;
      count = page.count;
      catalogVersion = page.catalogVersion;
      complete = page.complete;
      available = page.available;
      _firstPending = false;
    } catch (failure) {
      if (_disposed ||
          generation != _generation ||
          session != AppHttp.sessionRevision.value) {
        return;
      }
      error = failure;
      if ((catalog || query.unified) &&
          failure is PlacesException &&
          failure.status == 409) {
        restartRequired = true;
      }
      if (failure is PlacesException &&
          failure.status == 401 &&
          AppHttp.authenticated) {
        AppHttp.clearSession();
      }
    } finally {
      if (!_disposed && generation == _generation) {
        loading = false;
        _emit();
      }
    }
  }

  /// Loads the remaining stable catalog pages on explicit user action.
  /// Honors the existing 1,000-POI budget and stops on query/session changes.
  Future<void> loadRemaining() async {
    if (_disposed ||
        loading ||
        _loadingRemaining ||
        !catalog ||
        restartRequired) {
      return;
    }
    final generation = _generation;
    final session = AppHttp.sessionRevision.value;
    _loadingRemaining = true;
    _emit();
    try {
      while (!_disposed &&
          generation == _generation &&
          session == AppHttp.sessionRevision.value &&
          next != null &&
          !atLimit &&
          !restartRequired &&
          error == null) {
        final previous = next;
        final previousLength = places.length;
        await load();
        if (next == previous || places.length == previousLength) {
          break;
        }
      }
    } finally {
      _loadingRemaining = false;
      _emit();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _timer?.cancel();
    AppHttp.sessionRevision.removeListener(_sessionChanged);
    OfflineStatus.instance.retries.removeListener(_retryOffline);
    super.dispose();
  }
}

/// Independent provider state: compatible refreshes retain data; an older request owns no current state.
class ExternalDiscoveryController extends ChangeNotifier {
  final PlacesService service;
  final DateTime Function() now;
  final Duration freshFor, maxAge;
  ExternalDiscoveryController({
    this.service = const PlacesService(),
    DateTime Function()? clock,
    Duration? freshFor,
    Duration? maxAge,
  }) : now = clock ?? DateTime.now,
       freshFor =
           freshFor ?? const Duration(seconds: Config.externalFreshSeconds),
       maxAge = maxAge ?? const Duration(seconds: Config.externalMaxAgeSeconds);
  static const storageKey = 'public_external_area_cache_v1';
  ExternalAreaQuery? query;
  final Map<String, _ExternalAreaSnapshot> _snapshots = {};
  DateTime? retryUntil;
  PlacesException? error;
  bool loading = false, _disposed = false, _blockedForever = false;
  int _generation = 0;
  Timer? _timer;
  bool get usable =>
      _snapshots.values.any((snapshot) => snapshot.usable(now()));
  DateTime? get obtainedAt => _snapshots.values
      .map((snapshot) => snapshot.obtainedAt)
      .fold<DateTime?>(
        null,
        (latest, value) =>
            latest == null || value.isAfter(latest) ? value : latest,
      );
  bool get stale => _snapshots.values.any((snapshot) => snapshot.stale(now()));
  bool get truncated => _snapshots.values.any(
    (snapshot) => snapshot.result.truncated && snapshot.usable(now()),
  );
  List<MapPlace> get places {
    final merged = <String, MapPlace>{};
    for (final snapshot in _snapshots.values) {
      if (!snapshot.usable(now())) continue;
      for (final place in snapshot.result.places) {
        merged[place.id] = place;
      }
    }
    return merged.values.toList(growable: false);
  }

  bool covers(ExternalAreaQuery requested) => _snapshots.values.any((snapshot) {
    final area = snapshot.query;
    if (!snapshot.usable(now()) ||
        snapshot.result.truncated ||
        area.category != requested.category ||
        area.radius < requested.radius) {
      return false;
    }
    return mapDistanceMeters(
              area.center.latitude,
              area.center.longitude,
              requested.center.latitude,
              requested.center.longitude,
            ) +
            requested.radius <=
        area.radius;
  });

  Future<void> restore() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final encoded = preferences.getString(storageKey);
      if (encoded == null) return;
      final decoded = jsonDecode(encoded);
      if (decoded is! Map ||
          decoded['schema_version'] != 1 ||
          decoded['areas'] is! List) {
        throw const FormatException('Invalid external area cache');
      }
      final restored = <String, _ExternalAreaSnapshot>{};
      for (final raw in decoded['areas'] as List) {
        if (raw is! Map ||
            raw['latitude'] is! num ||
            raw['longitude'] is! num ||
            raw['radius'] is! int ||
            raw['truncated'] is! bool ||
            raw['obtained_at'] is! String ||
            raw['fresh_until'] is! String ||
            raw['valid_until'] is! String ||
            raw['places'] is! List) {
          throw const FormatException('Invalid external area entry');
        }
        final query = ExternalAreaQuery(
          LatLng(
            (raw['latitude'] as num).toDouble(),
            (raw['longitude'] as num).toDouble(),
          ),
          raw['radius'] as int,
          category: raw['category'] as String?,
        );
        final result = ExternalPlacesResult(
          [
            for (final item in raw['places'] as List)
              if (item is Map)
                MapPlace.external(Map<String, dynamic>.from(item)),
          ],
          raw['truncated'] as bool,
          fetchedAt: DateTime.parse(raw['obtained_at'] as String),
        );
        if (result.places.length != (raw['places'] as List).length ||
            result.places.any(
              (place) => !place.hasCoordinates || place.externalId == null,
            )) {
          throw const FormatException('Invalid external area places');
        }
        final snapshot = _ExternalAreaSnapshot(
          query: query,
          result: result,
          obtainedAt: DateTime.parse(raw['obtained_at'] as String),
          freshUntil: DateTime.parse(raw['fresh_until'] as String),
          validUntil: DateTime.parse(raw['valid_until'] as String),
        );
        if (snapshot.usable(now()) && restored.length < 6) {
          restored[query.identity] = snapshot;
        }
      }
      _snapshots
        ..clear()
        ..addAll(restored);
      _schedule();
      _emit();
    } on Object {
      try {
        final preferences = await SharedPreferences.getInstance();
        await preferences.remove(storageKey);
      } on Object {
        // Keep the in-memory public index usable if device storage is unavailable.
      }
    }
  }

  Future<void> _persist() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(
        storageKey,
        jsonEncode({
          'schema_version': 1,
          'areas': [
            for (final snapshot in _snapshots.values)
              {
                'latitude': snapshot.query.center.latitude,
                'longitude': snapshot.query.center.longitude,
                'radius': snapshot.query.radius,
                'category': snapshot.query.category,
                'truncated': snapshot.result.truncated,
                'obtained_at': snapshot.obtainedAt.toUtc().toIso8601String(),
                'fresh_until': snapshot.freshUntil.toUtc().toIso8601String(),
                'valid_until': snapshot.validUntil.toUtc().toIso8601String(),
                'places': [
                  for (final place in snapshot.result.places)
                    OfflineRepository.publicPlace(place.toMap()),
                ],
              },
          ],
        }),
      );
    } on Object {
      // Persistence is best-effort; never discard a usable in-memory result.
    }
  }

  bool get canRetry =>
      !_blockedForever && (retryUntil == null || !now().isBefore(retryUntil!));
  int get waitSeconds => retryUntil == null
      ? 0
      : ((retryUntil!.difference(now()).inMilliseconds) / 1000).ceil().clamp(
          0,
          9007199254740991,
        );
  void _emit() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void clear() {
    _generation++;
    _timer?.cancel();
    query = null;
    _snapshots.clear();
    retryUntil = null;
    error = null;
    loading = false;
    _blockedForever = false;
    _emit();
  }

  Future<void> load(ExternalAreaQuery requested, {bool force = false}) async {
    if (_disposed ||
        (!force && covers(requested)) ||
        (loading && query?.identity == requested.identity)) {
      return;
    }
    final generation = ++_generation;
    query = requested;
    if (!canRetry) {
      loading = false;
      _schedule();
      _emit();
      return;
    }
    loading = true;
    error = null;
    _emit();
    try {
      final result = await service.fetchExternalPlaces(
        latitude: requested.center.latitude,
        longitude: requested.center.longitude,
        radius: requested.radius,
        category: requested.category,
      );
      if (_disposed || generation != _generation) {
        return;
      }
      if (!result.complete || (result.truncated && result.places.isEmpty)) {
        throw const PlacesException(
          'incomplete_response',
          502,
          code: 'incomplete_response',
          stage: 'validate',
        );
      }
      final received = now();
      final fetched =
          result.fetchedAt == null || result.fetchedAt!.isAfter(received)
          ? received
          : result.fetchedAt!;
      final validSeconds = (result.validSeconds ?? maxAge.inSeconds).clamp(
        1,
        maxAge.inSeconds.clamp(1, 86400),
      );
      final freshSeconds = (result.freshSeconds ?? freshFor.inSeconds).clamp(
        0,
        freshFor.inSeconds.clamp(0, validSeconds),
      );
      if (!received.isBefore(fetched.add(Duration(seconds: validSeconds)))) {
        throw const PlacesException(
          'expired_response',
          502,
          code: 'expired_response',
          stage: 'validate',
        );
      }
      final previous = _snapshots[requested.identity];
      if (previous != null && previous.obtainedAt.isAfter(fetched)) return;
      if (!_snapshots.containsKey(requested.identity) &&
          _snapshots.length >= 6) {
        _snapshots.remove(_snapshots.keys.first);
      }
      _snapshots[requested.identity] = _ExternalAreaSnapshot(
        query: requested,
        result: result,
        obtainedAt: fetched,
        freshUntil: fetched.add(Duration(seconds: freshSeconds)),
        validUntil: fetched.add(Duration(seconds: validSeconds)),
      );
      await _persist();
      retryUntil = null;
      _blockedForever = false;
      error = null;
    } catch (failure) {
      if (_disposed || generation != _generation) {
        return;
      }
      error = failure is PlacesException
          ? failure
          : PlacesException(
              'external_unavailable',
              failure is TimeoutException ? 504 : 502,
              code: failure is TimeoutException
                  ? 'client_timeout'
                  : failure is FormatException
                  ? 'invalid_response'
                  : 'client_network',
              stage: 'client',
            );
      final wait = error!.retryAfterSeconds ?? (error!.status == 429 ? 60 : 15);
      _blockedForever =
          (!error!.retryable &&
              error!.retrySource == 'upstream' &&
              error!.retryAfterSeconds == null) ||
          wait > 253402300799;
      retryUntil = _blockedForever ? null : now().add(Duration(seconds: wait));
    } finally {
      if (!_disposed && generation == _generation) {
        loading = false;
        _schedule();
        _emit();
      }
    }
  }

  void _schedule() {
    _timer?.cancel();
    final current = now();
    final deadlines = [
      ..._snapshots.values.expand(
        (snapshot) => [snapshot.freshUntil, snapshot.validUntil],
      ),
      retryUntil,
    ].whereType<DateTime>().where((t) => t.isAfter(current)).toList()..sort();
    if (deadlines.isEmpty) {
      return;
    }
    final delay =
        deadlines.first.difference(current) + const Duration(milliseconds: 1);
    _timer = Timer(
      delay > const Duration(minutes: 30) ? const Duration(minutes: 30) : delay,
      () {
        if (_disposed) {
          return;
        }
        _snapshots.removeWhere((_, snapshot) => !snapshot.usable(now()));
        if (_snapshots.isEmpty && error == null) {
          error = const PlacesException(
            'expired_snapshot',
            503,
            code: 'expired_snapshot',
            stage: 'client',
          );
        }
        _schedule();
        _emit();
      },
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _timer?.cancel();
    super.dispose();
  }
}

class _ExternalAreaSnapshot {
  const _ExternalAreaSnapshot({
    required this.query,
    required this.result,
    required this.obtainedAt,
    required this.freshUntil,
    required this.validUntil,
  });

  final ExternalAreaQuery query;
  final ExternalPlacesResult result;
  final DateTime obtainedAt, freshUntil, validUntil;

  bool usable(DateTime now) => now.isBefore(validUntil);
  bool stale(DateTime now) => usable(now) && !now.isBefore(freshUntil);
}
