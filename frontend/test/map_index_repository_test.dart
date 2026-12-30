import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_application_1/services/app_http.dart';
import 'package:flutter_application_1/services/map_index_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, Object?> payload({bool complete = true, String name = 'Local'}) =>
      {
        'schema_version': 1,
        'catalog_version': 'v1',
        'municipality': 'anapolis',
        'count': 1,
        'complete': complete,
        'coverage': {
          'coverage_complete': false,
          'sources': {'openstreetmap': 'partial'},
        },
        'results': [
          {
            'canonical_id': 'acessoja:7',
            'id_local': 7,
            'nome': name,
            'latitude': -16.3,
            'longitude': -48.9,
            'categoria': 'saude',
            'accessibility': {},
            'accessibility_classification': {'status': 'not_evaluated'},
          },
        ],
      };

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'loads, persists and reuses public snapshot with conditional ETag',
    () async {
      final calls = <Map<String, String>>[];
      AppHttp.client = MockClient((request) async {
        calls.add(request.headers);
        return httpResponse(payload(), headers: {'etag': '"v1"'});
      });
      final repository = MapIndexRepository();
      final first = await repository.refresh();
      expect(first.places.single.id, 'acessoja:7');
      expect(first.complete, isTrue);

      final cached = await MapIndexRepository().readCached();
      expect(cached?.places.single.name, 'Local');
      AppHttp.client = MockClient((request) async {
        calls.add(request.headers);
        expect(request.headers['if-none-match'], '"v1"');
        return httpResponse(null, statusCode: 304, headers: {'etag': '"v1"'});
      });
      final unchanged = await MapIndexRepository().refresh(cached: cached);
      expect(unchanged.version, 'v1');
      expect(calls, hasLength(2));
    },
  );

  test('keeps complete cache when server returns partial index', () async {
    AppHttp.client = MockClient(
      (_) async => httpResponse(payload(), headers: {'etag': '"v1"'}),
    );
    final repository = MapIndexRepository();
    await repository.refresh();

    AppHttp.client = MockClient(
      (_) async => httpResponse(
        payload(complete: false, name: 'Partial'),
        headers: {'etag': '"v2"'},
      ),
    );
    final result = await repository.refresh();
    expect(result.places.single.name, 'Local');
    expect((await repository.readCached())?.version, 'v1');
  });

  test(
    'drops corrupt storage and rejects duplicate canonical identities',
    () async {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(MapIndexRepository.storageKey, '{broken');
      expect(await MapIndexRepository().readCached(), isNull);
      expect(preferences.containsKey(MapIndexRepository.storageKey), isFalse);

      AppHttp.client = MockClient((_) async {
        final body = payload();
        body['count'] = 2;
        body['results'] = [
          ...(body['results'] as List),
          ...(body['results'] as List),
        ];
        return httpResponse(body, headers: {'etag': '"duplicate"'});
      });
      await expectLater(MapIndexRepository().refresh(), throwsFormatException);
    },
  );

  test('offline index expires and drops incompatible or oversized snapshots', () async {
    var clock = DateTime.utc(2026, 12, 29);
    AppHttp.client = MockClient((_) async => httpResponse(payload(), headers: {'etag': '"v1"'}));
    final repository = MapIndexRepository(clock: () => clock);
    await repository.refresh();
    final restored = await repository.readCached();
    expect(restored!.places.single.data['_saved_at'], isNotNull);
    clock = clock.add(MapIndexRepository.ttl);
    expect(await repository.readCached(), isNull);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(MapIndexRepository.storageKey, 'x' * (MapIndexRepository.maxBytes + 1));
    expect(await repository.readCached(), isNull);
  });
}

http.Response httpResponse(
  Object? body, {
  int statusCode = 200,
  Map<String, String> headers = const {},
}) => http.Response(
  body == null ? '' : jsonEncode(body),
  statusCode,
  headers: headers,
);
