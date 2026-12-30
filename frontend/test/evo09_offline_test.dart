import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application_1/services/offline_repository.dart';
import 'package:flutter_application_1/services/offline_contributions.dart';
import 'package:flutter_application_1/services/offline_status.dart';
import 'package:flutter_application_1/services/places_service.dart';
import 'package:flutter_application_1/services/app_http.dart';
import 'package:flutter_application_1/services/auth_session_controller.dart';
import 'package:flutter_application_1/services/contribution_service.dart';
import 'package:flutter_application_1/services/favorites_service.dart';
import 'package:flutter_application_1/models/discovery_query.dart';
import 'package:flutter_application_1/widgets/offline_notice.dart';
import 'package:flutter_application_1/l10n/generated/app_localizations.dart';
import 'package:flutter_application_1/models/review_draft_controller.dart';
import 'package:flutter_application_1/models/discovery_filters.dart';
import 'package:flutter_application_1/screens/offline_contributions_screen.dart';
import 'package:flutter_application_1/app_theme.dart';
import 'package:flutter_application_1/screens/main_screen.dart';
import 'package:flutter_application_1/screens/saved_places_screen.dart';
import 'route_cards_07_08_test.dart' as route_fixture;

class ReplayReviews extends ContributionService {
  final Map<String, Map<String, dynamic>> committed = {};
  int calls = 0;
  int? failStatus;
  @override
  Future<Map<String, dynamic>> saveReview(
    Map<String, dynamic> body, {
    int? id,
  }) async {
    calls++;
    if (failStatus != null) {
      throw ContributionException(
        failStatus!,
        'failure',
        retryAfter: failStatus == 429 ? 120 : null,
      );
    }
    final key = body['operation_id'] as String;
    if (!committed.containsKey(key)) {
      committed[key] = {
        'id': 42,
        'local': body['local'],
        'comentario': body['comentario'],
      };
      throw TimeoutException('response lost after commit');
    }
    return committed[key]!;
  }

  @override
  Future<Map<String, dynamic>?> ownReview(int localId) async => {
    'id': 42,
    'local': localId,
    'comentario': 'remote',
  };
}

class PausedPrivateRepository extends OfflineRepository {
  Completer<void>? gate;
  final entered = Completer<void>();
  @override
  Future<void> updatePrivate(
    int owner,
    void Function(Map<String, dynamic>) change,
  ) async {
    if (gate != null) {
      if (!entered.isCompleted) entered.complete();
      await gate!.future;
    }
    await super.updatePrivate(owner, change);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DateTime now;
  setUp(() async {
    now = DateTime.utc(2026, 12, 29);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    OfflineRepository.instance = OfflineRepository();
    PlacesService.resetOfflineRecovery();
    AppHttp.session.userId = 7;
    AppHttp.session.token = 'test-only';
    AppHttp.session.update(AuthStatus.authenticated, invalidate: true);
    AppHttp.client = MockClient(
      (_) async => http.Response('{"id_usuario":7}', 200),
    );
  });

  test(
    'persistent public projection survives repository restart, expires and rejects schema',
    () async {
      final repo = OfflineRepository.instance = OfflineRepository(
        clock: () => now,
      );
      await repo.put(
        'local:7',
        OfflineRepository.publicPlace({
          'id_local': 7,
          'nome': 'A',
          'token': 'secret',
          'own_review': {'text': 'private'},
        }),
        now,
      );
      final restarted = OfflineRepository(clock: () => now);
      final row = await restarted.read('local:7');
      expect(
        (row!['value'] as Map).keys,
        unorderedEquals(['id_local', 'nome']),
      );
      now = now.add(OfflineRepository.ttl);
      expect(await restarted.read('local:7'), isNull);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        OfflineRepository.publicKey,
        '{"version":999,"entries":{}}',
      );
      expect(await restarted.read('local:7'), isNull);
      await prefs.setString(OfflineRepository.publicKey, 'broken');
      expect(await restarted.read('local:7'), isNull);
    },
  );

  test(
    'entry budget, byte budget, and delayed response cannot replace newer cache',
    () async {
      final repo = OfflineRepository.instance = OfflineRepository(
        clock: () => now,
      );
      for (var i = 0; i <= OfflineRepository.maxEntries; i++) {
        await repo.put('$i', i, now);
      }
      expect(await repo.read('0'), isNull);
      await repo.put('new', {'nome': 'new'}, now);
      await repo.put('new', {
        'nome': 'old',
      }, now.subtract(const Duration(seconds: 1)));
      expect((await repo.read('new'))!['value']['nome'], 'new');
      await repo.put('huge', 'x' * (OfflineRepository.maxBytes + 1), now);
      expect(await repo.read('huge'), isNull);
    },
  );

  test(
    'private draft restart, owner isolation, switch and explicit logout cleanup',
    () async {
      final queue = OfflineContributions();
      await queue.save(local: 9, body: {'local': 9, 'comentario': 'private'});
      expect(
        (await OfflineContributions().rows()).single['body']['comentario'],
        'private',
      );
      expect(await OfflineRepository.instance.privateDocument(8), isEmpty);
      AppHttp.userId = 8;
      await OfflineRepository.instance.privateSerial(() async {});
      expect(await OfflineRepository.instance.privateDocument(7), isEmpty);
      await queue.save(local: 9, body: {'local': 9});
      await AppHttp.clearSession();
      expect(await OfflineRepository.instance.privateDocument(8), isEmpty);
      expect(await queue.rows(), isEmpty);
    },
  );

  test(
    'detail offline replay is namespaced; never-loaded and deleted place are not invented',
    () async {
      const service = PlacesService();
      AppHttp.client = MockClient(
        (_) async => http.Response('{"id_local":7,"nome":"Known"}', 200),
      );
      await service.fetchPlace(7);
      AppHttp.client = MockClient(
        (_) async => throw http.ClientException('offline'),
      );
      expect(
        (await const PlacesService().fetchPlace(7))['_saved_at'],
        isNotNull,
      );
      await expectLater(
        service.fetchPlace(8),
        throwsA(isA<http.ClientException>()),
      );
      await expectLater(
        service.resolvePublicPlace('osm:node:7'),
        throwsA(isA<http.ClientException>()),
      );
      AppHttp.client = MockClient((_) async => http.Response('{}', 404));
      await expectLater(service.fetchPlace(7), throwsA(isA<PlacesException>()));
    },
  );

  test(
    'query fallback preserves exact area, filters, source and does not claim completeness',
    () async {
      const service = PlacesService();
      final query = DiscoveryQuery(search: 'A', bounds: [1, 2, 3, 4]);
      AppHttp.client = MockClient(
        (_) async => http.Response(
          '{"results":[{"id_local":7,"nome":"A"}],"count":1,"next":null}',
          200,
        ),
      );
      await service.fetchDiscoveryPage(query: query);
      AppHttp.client = MockClient(
        (_) async => http.Response('{}', 503, headers: {'retry-after': '120'}),
      );
      final saved = await service.fetchDiscoveryPage(query: query);
      expect(saved.places.single.internalId, 7);
      expect(saved.complete, false);
      await expectLater(
        service.fetchDiscoveryPage(
          query: DiscoveryQuery(search: 'B', bounds: [5, 6, 7, 8]),
        ),
        throwsA(isA<PlacesException>()),
      );
      expect(OfflineStatus.instance.issue, ConnectionIssue.api);
    },
  );

  for (final status in [429, 503, 504]) {
    test(
      'HTTP $status fallback and cooldown avoid repeated provider calls',
      () async {
        const service = PlacesService();
        final query = DiscoveryQuery();
        AppHttp.client = MockClient(
          (_) async =>
              http.Response('{"results":[],"count":0,"next":null}', 200),
        );
        await service.fetchDiscoveryPage(query: query);
        var calls = 0;
        AppHttp.client = MockClient((_) async {
          calls++;
          return http.Response('{}', status, headers: {'retry-after': '120'});
        });
        await service.fetchDiscoveryPage(query: query);
        await service.fetchDiscoveryPage(query: query);
        expect(calls, 1);
      },
    );
  }

  test('timeout and true empty result remain distinct', () async {
    const service = PlacesService();
    AppHttp.client = MockClient((_) async => throw TimeoutException('timeout'));
    await expectLater(service.fetchPlace(11), throwsA(isA<TimeoutException>()));
    expect(OfflineStatus.instance.issue, ConnectionIssue.timeout);
    AppHttp.client = MockClient(
      (_) async => http.Response('{"results":[],"count":0,"next":null}', 200),
    );
    expect(
      (await service.fetchDiscoveryPage(query: DiscoveryQuery())).places,
      isEmpty,
    );
    expect(OfflineStatus.instance.issue, ConnectionIssue.none);
  });

  test(
    'timeout after server commit uses same operation after queue restart',
    () async {
      final service = ReplayReviews();
      final queue = OfflineContributions(service: service);
      final id = await queue.save(
        local: 9,
        body: {'local': 9, 'estrelas': 4, 'comentario': 'draft'},
        queue: true,
      );
      await queue.sync();
      var row = (await queue.rows()).single;
      expect(row['state'], 'retryable');
      await expectLater(
        queue.save(
          id: id,
          local: 9,
          body: {'local': 9, 'comentario': 'changed'},
        ),
        throwsStateError,
      );
      await OfflineRepository.instance.updatePrivate(7, (doc) {
        (doc['drafts'] as List).single.remove('retry_at');
      });
      final restarted = OfflineContributions(service: service);
      await restarted.sync();
      row = (await restarted.rows()).single;
      expect(row['state'], 'sent');
      expect(service.committed.length, 1);
      expect(service.calls, 2);
    },
  );

  for (final status in [403, 409, 429, 503]) {
    test(
      'queue classifies $status, retains body/revision and respects retry deadline',
      () async {
        final service = ReplayReviews()..failStatus = status;
        final queue = OfflineContributions(service: service);
        await queue.save(
          local: 9,
          body: {'local': 9, 'expected_revision': 'old', 'comentario': 'local'},
          queue: true,
        );
        await queue.sync();
        final row = (await queue.rows()).single;
        expect(
          row['state'],
          [403, 409].contains(status) ? 'review' : 'retryable',
        );
        expect(row['body']['expected_revision'], 'old');
        expect(row['body']['comentario'], 'local');
        if (status == 409) expect(row['remote']['comentario'], 'remote');
        await queue.sync();
        expect(service.calls, 1);
      },
    );
  }

  test(
    '401 suspends sync without deleting protected draft; no other-account dispatch',
    () async {
      final queue = OfflineContributions(service: ReplayReviews());
      await queue.save(local: 9, body: {'local': 9}, queue: true);
      AppHttp.client = MockClient((_) async => http.Response('{}', 401));
      await queue.sync();
      expect(AppHttp.session.status, AuthStatus.expired);
      expect((await queue.rows()).single['state'], 'waiting');
      AppHttp.session.userId = 8;
      AppHttp.session.update(AuthStatus.authenticated, invalidate: true);
      expect(await queue.rows(), isEmpty);
    },
  );

  test('favorites offline read does not cross account or query', () async {
    await OfflineRepository.instance.updatePrivate(7, (doc) {
      doc['favoritePages'] = {
        'a:first': {
          'at': DateTime.now().toUtc().toIso8601String(),
          'rows': [
            {
              'id': 3,
              'local': 9,
              'created': '2026-12-29T00:00:00Z',
              'place': {'id_local': 9, 'nome': 'A', 'endereco': 'B'},
            },
          ],
        },
      };
    });
    AppHttp.session.update(AuthStatus.offlineRetry);
    final revision = AppHttp.sessionRevision.value;
    final page = await const FavoritesService().page(
      session: revision,
      query: 'a',
    );
    expect(page.items.single.localId, 9);
    expect(page.items.single.place['_saved_at'], isNotNull);
    await expectLater(
      const FavoritesService().page(session: revision, query: 'other'),
      throwsA(isA<FavoriteException>()),
    );
  });

  test(
    'same-owner reauthentication retains drafts, explicit logout deletes them',
    () async {
      final queue = OfflineContributions();
      await queue.save(local: 9, body: {'local': 9, 'comentario': 'protected'});
      await AppHttp.clearSession(discardOffline: false);
      AppHttp.userId = 7;
      AppHttp.token = 'reauthenticated-test-only';
      await AppHttp.saveSession();
      expect((await queue.rows()).single['body']['comentario'], 'protected');
      await AppHttp.clearSession();
      expect(await OfflineRepository.instance.privateDocument(7), isEmpty);
    },
  );

  test(
    'editor round trip preserves V3 answers, expected revision and local-only state',
    () async {
      final first = ReviewDraftController(localId: 9);
      first.loaded = true;
      first.loading = false;
      first.stars = 4;
      first.comment = 'My private draft';
      first.answers['rampa_acesso'] = 'yes';
      first.review = {
        'id': 42,
        'local': 9,
        'content_revision': 'old',
        'answers': <String, dynamic>{},
      };
      await first.saveLocal();
      final row = (await OfflineContributions().rows()).single;
      final restarted = ReviewDraftController(localId: 9)..restoreLocal(row);
      expect(restarted.comment, 'My private draft');
      expect(restarted.answers['rampa_acesso'], 'yes');
      expect(restarted.review!['content_revision'], 'old');
      expect(restarted.complete, false);
      expect(restarted.localOnly, true);
      first.dispose();
      restarted.dispose();
    },
  );

  test(
    'local search applies area, text, resource filters and identity to saved venues',
    () async {
      final at = DateTime.now();
      await OfflineRepository.instance.put('internal:9', {
        'id_local': 9,
        'nome': 'Cafe',
        'latitude': 2.0,
        'longitude': 2.0,
        'accessibility': {
          'rampa_acesso': {'state': 'presence_reported'},
        },
      }, at);
      await OfflineRepository.instance.put('internal:10', {
        'id_local': 10,
        'nome': 'Cafe',
        'latitude': 40.0,
        'longitude': 40.0,
      }, at);
      AppHttp.client = MockClient(
        (_) async => throw http.ClientException('offline'),
      );
      final query = DiscoveryQuery(
        search: 'Cafe',
        bounds: [1, 1, 3, 3],
        filters: DiscoveryFilters(resources: ['rampa_acesso']),
      );
      final page = await const PlacesService().fetchDiscoveryPage(query: query);
      expect(page.places.single.internalId, 9);
      expect(page.complete, false);
    },
  );

  testWidgets(
    'pending contributions remain accessible at 320px and 200% PT/EN',
    (tester) async {
      tester.view.physicalSize = const Size(320, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await OfflineContributions().save(
        local: 9,
        body: {'local': 9, 'comentario': 'Private draft'},
      );
      for (final locale in ['pt', 'en']) {
        for (final dark in [false, true]) {
          await tester.pumpWidget(
            MaterialApp(
              locale: Locale(locale),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: dark ? AppThemes.dark() : AppThemes.light(),
              home: const MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(2)),
                child: OfflineContributionsScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Private draft'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'editing a waiting item pauses dispatch until the editor closes',
    () async {
      final service = ReplayReviews();
      final queue = OfflineContributions(service: service);
      final id = await queue.save(
        local: 9,
        body: {'local': 9, 'comentario': 'before'},
        queue: true,
      );
      await queue.beginEdit((await queue.rows()).single);
      await queue.sync();
      expect(service.calls, 0);
      await queue.save(
        id: id,
        local: 9,
        body: {'local': 9, 'comentario': 'after'},
        queue: true,
      );
      queue.endEdit();
      await queue.sync();
      expect(service.calls, 1);
      expect(service.committed.values.single['comentario'], 'after');
    },
  );

  test(
    'account change during durable staging prevents dispatch as the new user',
    () async {
      final repo = PausedPrivateRepository();
      OfflineRepository.instance = repo;
      final service = ReplayReviews();
      final queue = OfflineContributions(service: service);
      await queue.save(local: 9, body: {'local': 9}, queue: true);
      repo.gate = Completer<void>();
      final pending = queue.sync();
      await repo.entered.future;
      AppHttp.userId = 8;
      await repo.privateSerial(() async {});
      repo.gate!.complete();
      await pending;
      expect(service.calls, 0);
      expect(await repo.privateDocument(7), isEmpty);
    },
  );

  for (final destination in ['favorites', 'pending']) {
    testWidgets(
      'main navigation permits only the known offline owner: $destination',
      (tester) async {
        await OfflineRepository.instance.updatePrivate(7, (doc) {
          doc['favoritePages'] = {
            ':first': {
              'at': DateTime.now().toUtc().toIso8601String(),
              'rows': [
                {
                  'id': 3,
                  'local': 9,
                  'created': '2026-12-29T00:00:00Z',
                  'place': {
                    'id_local': 9,
                    'nome': 'Cached offline favorite',
                    'endereco': 'Saved address',
                  },
                },
              ],
            },
          };
        });
        await OfflineContributions().save(
          local: 9,
          body: {'local': 9, 'comentario': 'Private offline navigation draft'},
        );
        AppHttp.session.token = null;
        AppHttp.session.update(AuthStatus.offlineRetry);
        AppHttp.client = MockClient(
          (_) async => throw http.ClientException('offline'),
        );
        await tester.pumpWidget(
          route_fixture.harness(
            MainScreen(
              userName: '',
              trackLocation: false,
              tileProvider: route_fixture.OfflineTiles(),
              openSavedOnStart: destination == 'favorites',
              openContributionsOnStart: destination == 'pending',
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (destination == 'favorites') {
          expect(find.byType(SavedPlacesScreen), findsOneWidget);
          expect(find.text('Cached offline favorite'), findsOneWidget);
          expect(find.text('Entrar na minha conta'), findsNothing);
        } else {
          await tester.tap(find.byIcon(Icons.outbox_outlined));
          await tester.pumpAndSettle();
          expect(find.text('Private offline navigation draft'), findsOneWidget);
        }
        expect(AppHttp.authenticated, isFalse);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  test(
    'offline local-read permission is not authentication and is denied after logout',
    () async {
      AppHttp.session.token = null;
      AppHttp.session.update(AuthStatus.offlineRetry);
      expect(AppHttp.canReadDevicePrivateData, isTrue);
      expect(AppHttp.authenticated, isFalse);
      await AppHttp.clearSession();
      expect(AppHttp.canReadDevicePrivateData, isFalse);
      AppHttp.session.userId = 7;
      AppHttp.session.update(AuthStatus.expired);
      expect(AppHttp.canReadDevicePrivateData, isFalse);
    },
  );

  testWidgets('saved warning in PT/EN fits 320px at 200% in both themes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final locale in ['pt', 'en']) {
      for (final dark in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(locale),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: dark ? ThemeData.dark() : ThemeData.light(),
            home: const MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(2)),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: SavedInformation({
                    '_saved_at': '2026-12-29T00:00:00Z',
                    'source': 'openstreetmap',
                  }),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.textContaining('OpenStreetMap'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
  });
}
