import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_application_1/models/accessibility_catalog.dart';
import 'package:flutter_application_1/screens/notifications_screen.dart';
import 'package:flutter_application_1/services/app_http.dart';
import 'package:flutter_application_1/widgets/accessibility_category_carousel.dart';

import 'notifications_test.dart' show host, jsonResponse;

void main() {
  late http.Client original;
  late List<String> saved;
  late List<http.Request> requests;
  bool fail = false, followed = true;

  setUp(() {
    original = AppHttp.client;
    AppHttp.token = 'preferences-a';
    saved = ['piso_tatil'];
    requests = [];
    fail = false;
    followed = true;
    AppHttp.client = MockClient((request) async {
      requests.add(request);
      if (request.method == 'PATCH') {
        if (fail) return jsonResponse({}, 503);
        final data = jsonDecode(request.body) as Map;
        if (data.containsKey('resources')) {
          saved = List<String>.from(data['resources'] as List);
        }
        if (data.containsKey('followed_places')) {
          followed = data['followed_places'] == true;
        }
      }
      return jsonResponse({
        'resources': saved,
        'followed_places': followed,
        'contributions': true,
        'muted_places': [],
      });
    });
  });
  tearDown(() async {
    AppHttp.client.close();
    AppHttp.client = original;
    await AppHttp.clearSession();
  });

  Future<void> reveal(
    WidgetTester tester,
    Finder finder, {
    double step = 300,
  }) async {
    await tester.scrollUntilVisible(
      finder,
      step,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  Future<void> category(WidgetTester tester, String id) async {
    final carousel = find.byType(AccessibilityCategoryCarousel);
    await reveal(tester, carousel, step: -300);
    final button = find.byKey(ValueKey('notification-category-$id'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String id) async {
    final finder = find.byKey(ValueKey('notification-resource-$id'));
    await reveal(tester, finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    final button = find.byKey(const ValueKey('notification-resources-save'));
    await reveal(tester, button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'category switches are local, multi-category choices save and reopen',
    (tester) async {
      await tester.pumpWidget(host(const NotificationPreferencesScreen()));
      await tester.pumpAndSettle();
      expect(find.byType(AccessibilityCategoryCarousel), findsOneWidget);
      await choose(tester, 'rampa_acesso');
      await category(tester, 'visual');
      final tactile = find.byKey(
        const ValueKey('notification-resource-piso_tatil'),
      );
      await reveal(tester, tactile);
      expect(tester.widget<CheckboxListTile>(tactile).value, isTrue);
      expect(
        find.byKey(const ValueKey('notification-resource-rampa_acesso')),
        findsNothing,
      );
      await choose(tester, 'piso_tatil');
      await choose(tester, 'sinalizacao_visual');
      await category(tester, 'physical');
      final ramp = find.byKey(
        const ValueKey('notification-resource-rampa_acesso'),
      );
      await reveal(tester, ramp);
      expect(tester.widget<CheckboxListTile>(ramp).value, isTrue);
      expect(requests.length, 1);
      await save(tester);
      expect(saved.toSet(), {'rampa_acesso', 'sinalizacao_visual'});
      expect(requests.where((r) => r.method == 'PATCH').length, 1);
      expect(jsonDecode(requests.last.body), {
        'resources': ['rampa_acesso', 'sinalizacao_visual'],
      });
      await tester.pumpWidget(host(const SizedBox()));
      await tester.pumpWidget(host(const NotificationPreferencesScreen()));
      await tester.pumpAndSettle();
      await reveal(tester, ramp);
      expect(tester.widget<CheckboxListTile>(ramp).value, isTrue);
      expect(
        requests.every((r) => r.url.path == '/api/notificacoes/preferencias/'),
        isTrue,
      );
    },
  );

  testWidgets(
    'failed save retains the draft across categories and retries explicitly',
    (tester) async {
      await tester.pumpWidget(host(const NotificationPreferencesScreen()));
      await tester.pumpAndSettle();
      await choose(tester, 'rampa_acesso');
      fail = true;
      await save(tester);
      expect(saved, ['piso_tatil']);
      await reveal(
        tester,
        find.textContaining('Não foi possível salvar'),
        step: -300,
      );
      expect(
        find.textContaining('Suas escolhas foram mantidas'),
        findsOneWidget,
      );
      await category(tester, 'visual');
      await category(tester, 'physical');
      final ramp = find.byKey(
        const ValueKey('notification-resource-rampa_acesso'),
      );
      await reveal(tester, ramp);
      expect(tester.widget<CheckboxListTile>(ramp).value, isTrue);
      fail = false;
      await save(tester);
      expect(saved.toSet(), {'piso_tatil', 'rampa_acesso'});
    },
  );

  testWidgets(
    'turning notices off preserves saved choices and the unsaved draft',
    (tester) async {
      await tester.pumpWidget(host(const NotificationPreferencesScreen()));
      await tester.pumpAndSettle();
      await choose(tester, 'rampa_acesso');
      final toggle = find.byKey(const ValueKey('notification-followed-toggle'));
      await reveal(tester, toggle, step: -300);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(followed, isFalse);
      expect(saved, ['piso_tatil']);
      expect(jsonDecode(requests.last.body), {'followed_places': false});
      await save(tester);
      expect(saved.toSet(), {'piso_tatil', 'rampa_acesso'});
      expect(followed, isFalse);
    },
  );

  testWidgets('back does not silently discard an unsaved selection', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const NotificationPreferencesScreen(),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await choose(tester, 'rampa_acesso');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Alterações não salvas'), findsOneWidget);
    await tester.tap(find.text('Continuar editando'));
    await tester.pumpAndSettle();
    final ramp = find.byKey(
      const ValueKey('notification-resource-rampa_acesso'),
    );
    expect(tester.widget<CheckboxListTile>(ramp).value, isTrue);
    expect(requests.where((r) => r.method == 'PATCH'), isEmpty);
  });

  testWidgets('account switch clears draft and rejects an old delayed save', (
    tester,
  ) async {
    await tester.pumpWidget(host(const NotificationPreferencesScreen()));
    await tester.pumpAndSettle();
    await choose(tester, 'rampa_acesso');
    final pending = Completer<http.Response>();
    AppHttp.client = MockClient((request) async {
      if (request.method == 'PATCH') return pending.future;
      return jsonResponse({
        'resources': [],
        'followed_places': false,
        'contributions': true,
        'muted_places': [],
      });
    });
    final button = find.byKey(const ValueKey('notification-resources-save'));
    await reveal(tester, button);
    await tester.tap(button);
    await tester.pump();
    AppHttp.token = 'preferences-b';
    await tester.pump();
    pending.complete(
      jsonResponse({
        'resources': ['rampa_acesso'],
        'followed_places': true,
        'contributions': true,
        'muted_places': [],
      }),
    );
    await tester.pumpAndSettle();
    final ramp = find.byKey(
      const ValueKey('notification-resource-rampa_acesso'),
    );
    await reveal(tester, ramp, step: -300);
    expect(tester.widget<CheckboxListTile>(ramp).value, isFalse);
    expect(find.text('Preferências salvas.'), findsNothing);
  });

  for (final english in [false, true]) {
    for (final width in [320.0, 1024.0]) {
      testWidgets('categories at 200 percent, width=$width english=$english', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 1100);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          host(
            const NotificationPreferencesScreen(),
            english: english,
            dark: english,
            scale: 2,
          ),
        );
        await tester.pumpAndSettle();
        final carousel = find.byType(AccessibilityCategoryCarousel);
        await reveal(tester, carousel);
        expect(tester.takeException(), isNull);
        final button = find.byKey(
          const ValueKey('notification-category-physical'),
        );
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(AccessibilityCatalog.resources, isNotEmpty);
      });
    }
  }
}
