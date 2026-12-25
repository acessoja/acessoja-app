import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_application_1/l10n/generated/app_localizations.dart';
import 'package:flutter_application_1/services/app_http.dart';
import 'package:flutter_application_1/services/notifications_service.dart';
import 'package:flutter_application_1/screens/notifications_screen.dart';
import 'package:flutter_application_1/widgets/notification_bell.dart';
import 'package:flutter_application_1/app_theme.dart';
import 'package:flutter_application_1/config.dart';
import 'package:flutter_application_1/navigation.dart';
import 'package:flutter_application_1/screens/place_detail_screen.dart';
import 'helpers/favorite_fixture.dart';

http.Response jsonResponse(Object value, [int status = 200]) =>
    http.Response.bytes(
      utf8.encode(jsonEncode(value)),
      status,
      headers: {'content-type': 'application/json'},
    );

Widget host(
  Widget child, {
  bool english = false,
  bool dark = false,
  double scale = 1,
}) => MaterialApp(
  locale: Locale(english ? 'en' : 'pt'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: dark ? AppThemes.dark() : AppThemes.light(),
  builder: (context, widget) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: widget!,
  ),
  home: child,
);

void main() {
  late http.Client original;
  setUp(() {
    original = AppHttp.client;
    AppHttp.token = 'notifications-a';
  });
  tearDown(() async {
    AppHttp.client.close();
    AppHttp.client = original;
    await AppHttp.clearSession();
  });
  test('late responses from account A never enter account B', () async {
    final pending = Completer<http.Response>();
    AppHttp.client = MockClient((_) => pending.future);
    final response = NotificationsService().request('nao-lidas/');
    AppHttp.token = 'notifications-b';
    pending.complete(jsonResponse({'count': 9}));
    await expectLater(response, throwsStateError);
  });
  testWidgets(
    'real count survives failed refresh and session switch clears it',
    (tester) async {
      var fail = false;
      AppHttp.client = MockClient(
        (_) async => jsonResponse({'count': 17}, fail ? 503 : 200),
      );
      await tester.pumpWidget(host(const Scaffold(body: NotificationBell())));
      await tester.pumpAndSettle();
      expect(find.text('17'), findsOneWidget);
      fail = true;
      NotificationsService.changed.value++;
      await tester.pumpAndSettle();
      expect(find.text('!'), findsOneWidget);
      expect(
        find.byTooltip('Notificações: contagem indisponível'),
        findsOneWidget,
      );
      AppHttp.token = null;
      await tester.pumpAndSettle();
      expect(find.text('17'), findsNothing);
      expect(find.text('!'), findsNothing);
    },
  );
  testWidgets('guest makes no private request and can keep exploring', (
    tester,
  ) async {
    AppHttp.token = null;
    var calls = 0;
    AppHttp.client = MockClient((_) async {
      calls++;
      return jsonResponse({});
    });
    await tester.pumpWidget(host(const NotificationsScreen()));
    await tester.pumpAndSettle();
    expect(find.textContaining('Mapa e busca'), findsOneWidget);
    expect(calls, 0);
  });
  testWidgets(
    'filters read individually and all after server acknowledgement',
    (tester) async {
      final requests = <http.Request>[];
      var read = false;
      AppHttp.client = MockClient((request) async {
        requests.add(request);
        if (request.method == 'POST') {
          read = true;
          return jsonResponse({'count': 0});
        }
        return jsonResponse({
          'count': 1,
          'next': null,
          'results': [
            {
              'id': 'one',
              'kind': 'report',
              'resource': '',
              'created_at': '2026-12-24T12:00:00Z',
              'read_at': read ? '2026-12-24T13:00:00Z' : null,
            },
          ],
        });
      });
      await tester.pumpWidget(host(const NotificationsScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Marcar como lida'));
      await tester.pumpAndSettle();
      expect(
        requests.any(
          (r) => r.url.path.endsWith('/one/ler/') && r.method == 'POST',
        ),
        isTrue,
      );
      expect(find.text('Marcar como lida'), findsNothing);
      await tester.tap(find.text('Minhas contribuições'));
      await tester.pumpAndSettle();
      expect(requests.last.url.queryParameters['category'], 'contributions');
      await tester.tap(find.byTooltip('Marcar todas como lidas'));
      await tester.pumpAndSettle();
      expect(requests.any((r) => r.url.path.endsWith('/ler-todas/')), isTrue);
    },
  );
  testWidgets('failure is not an empty inbox and retry works', (tester) async {
    var fail = true;
    AppHttp.client = MockClient(
      (_) async => fail
          ? jsonResponse({}, 503)
          : jsonResponse({'results': [], 'next': null, 'count': 0}),
    );
    await tester.pumpWidget(host(const NotificationsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Falha de rede.'), findsOneWidget);
    expect(find.textContaining('Nenhuma notificação'), findsNothing);
    fail = false;
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nenhuma notificação'), findsOneWidget);
  });
  for (final english in [false, true]) {
    for (final width in [320.0, 1024.0]) {
      testWidgets('responsive $width 200 percent english=$english', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        AppHttp.client = MockClient(
          (_) async => jsonResponse({
            'results': [
              {
                'id': 'responsive',
                'kind': 'place',
                'resource': 'banheiro_acessivel',
                'local_name': 'Biblioteca comunitária de demonstração',
                'local_id': 1,
                'previous_state': 'presence_reported',
                'state': 'divergent',
                'created_at': '2026-12-24T12:00:00Z',
                'read_at': null,
              },
            ],
            'next': null,
            'count': 1,
          }),
        );
        await tester.pumpWidget(
          host(
            const NotificationsScreen(),
            english: english,
            dark: english,
            scale: 2,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
  testWidgets(
    'preference opt-in sends only explicit selection and clears on logout',
    (tester) async {
      var followed = false;
      final writes = <Map<String, dynamic>>[];
      AppHttp.client = MockClient((request) async {
        if (request.method == 'PATCH') {
          final data = Map<String, dynamic>.from(
            jsonDecode(request.body) as Map,
          );
          writes.add(data);
          followed = data['followed_places'] == true;
        }
        return jsonResponse({
          'followed_places': followed,
          'contributions': true,
          'resources': [],
          'muted_places': [],
        });
      });
      await tester.pumpWidget(host(const NotificationPreferencesScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(writes, [
        {'followed_places': true},
      ]);
      AppHttp.token = null;
      await tester.pumpAndSettle();
      expect(find.text('Entre para alterar preferências.'), findsOneWidget);
    },
  );
  testWidgets('pagination and authorized history preserve filter on return', (
    tester,
  ) async {
    final requests = <http.Request>[];
    AppHttp.client = MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/destino/')) {
        return jsonResponse({'kind': 'reports'});
      }
      if (request.url.path == '/api/denuncias/') {
        return jsonResponse({'results': [], 'next': null, 'count': 0});
      }
      final page = request.url.queryParameters['page'];
      return jsonResponse({
        'count': 2,
        'next': page == '2' ? null : 'untrusted-link-not-followed',
        'results': [
          {
            'id': page == '2' ? 'second' : 'first',
            'kind': 'report',
            'resource': '',
            'created_at': '2026-12-24T12:00:00Z',
            'read_at': null,
          },
        ],
      });
    });
    await tester.pumpWidget(host(const NotificationsScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Minhas contribuições'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Carregar mais'));
    await tester.pumpAndSettle();
    expect(requests.last.url.queryParameters['page'], '2');
    await tester.tap(find.text('Ver resultado').first);
    await tester.pumpAndSettle();
    expect(find.text('Denúncias e revisões'), findsOneWidget);
      await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    expect(find.text('Ver resultado'), findsNWidgets(2));
    final chip = tester.widget<FilterChip>(
      find.widgetWithText(FilterChip, 'Minhas contribuições'),
    );
    expect(chip.selected, isTrue);
    expect(requests.every((r) => r.url.origin == Uri.parse(Config.baseUrl).origin), isTrue);
  });
  testWidgets('preferences failure is explicit and can retry', (tester) async {
    var fail = true;
    AppHttp.client = MockClient(
      (_) async => fail
          ? jsonResponse({}, 503)
          : jsonResponse({
              'followed_places': false,
              'contributions': true,
              'resources': [],
              'muted_places': [],
            }),
    );
    await tester.pumpWidget(host(const NotificationPreferencesScreen()));
    await tester.pumpAndSettle();
    expect(find.textContaining('Preferências indisponíveis'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsNWidgets(2));
  });
  testWidgets('place destination never starts a route and preserves explicit route handler', (tester) async {
    var routes = 0;
    Future<void> onRoute(PlaceRouteRequest request) async { routes++; }
    AppHttp.client = MockClient((request) async {
      if (request.url.path.endsWith('/destino/')) return jsonResponse({'kind': 'place', 'local_id': 1});
      if (request.url.path == '/api/locais/1/') return jsonResponse(favoritePlace());
      if (request.url.path == '/api/notificacoes/') {
        return jsonResponse({'count': 1, 'next': null, 'results': [{
        'id': 'place', 'kind': 'place', 'local_name': 'Example', 'local_id': 1,
        'resource': 'rampa_acesso', 'previous_state': 'presence_reported', 'state': 'divergent',
        'created_at': '2026-12-24T12:00:00Z', 'read_at': null,
      }]});
      }
      return jsonResponse([]);
    });
    await tester.pumpWidget(host(NotificationsScreen(onRouteRequested: onRoute)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver informações'));
    await tester.pumpAndSettle();
    expect(routes, 0);
    final details = tester.widget<PlaceDetailScreen>(find.byType(PlaceDetailScreen));
    expect(details.onRouteRequested, same(onRoute));
    expect(tester.takeException(), isNull);
  });
}
