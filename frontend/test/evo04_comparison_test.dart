import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/app_theme.dart';
import 'package:flutter_application_1/l10n/generated/app_localizations.dart';
import 'package:flutter_application_1/models/map_place.dart';
import 'package:flutter_application_1/screens/place_comparison_screen.dart';
import 'package:flutter_application_1/services/app_http.dart';
import 'package:flutter_application_1/services/comparison_controller.dart';
import 'package:flutter_application_1/services/places_service.dart';
import 'package:flutter_application_1/services/review_changes.dart';
import 'package:flutter_application_1/widgets/comparison_selection.dart';
import 'package:flutter_application_1/widgets/local_card.dart';
import 'package:flutter_application_1/widgets/map_place_preview.dart';
import 'package:flutter_application_1/screens/map_place_details_screen.dart';
import 'package:flutter_application_1/screens/place_detail_screen.dart';
import 'package:flutter_application_1/screens/sugestoes_screen.dart';
import 'package:flutter_application_1/screens/explorar_screen.dart';
import 'package:latlong2/latlong.dart';

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'discovery_fixture.dart';

import 'package:flutter_application_1/screens/saved_places_screen.dart';
import 'package:flutter_application_1/services/favorites_controller.dart';

import 'favorites_controller_test.dart' show FakeFavorites;
import 'helpers/favorite_fixture.dart';

class Details extends PlacesService {
  int calls = 0;
  bool fail = false;
  Completer<Map<String, dynamic>>? pending;
  Map<String, dynamic>? catalog;
  @override
  Future<Map<String, dynamic>> fetchPlace(int id) async {
    calls++;
    if (pending != null) return pending!.future;
    if (fail && id == 2) throw Exception('network');
    return {
      'id_local': id,
      'nome': 'Place $id',
      'categoria': 'outros',
      'accessibility': {
        'rampa_acesso': {
          'state': id == 1 ? 'absence_reported' : 'presence_reported',
        },
      },
    };
  }

  @override
  Future<Map<String, dynamic>> fetchCatalogPlace(int id) async {
    calls++;
    return catalog ??
        {
          'catalog_id': id,
          'external_id': 'osm:node:$id',
          'nome': 'Catalog $id',
        };
  }
}

MapPlace internal(int id) =>
    MapPlace.internal({'id_local': id, 'nome': 'Place $id'});
MapPlace external(int id, {String? state, String category = 'outros'}) =>
    MapPlace.external({
      'external_id': 'osm:node:$id',
      'nome': 'Place $id',
      'categoria': category,
      'accessibility': {
        'rampa_acesso': {'state': state ?? 'unknown'},
      },
    });
Widget harness(
  ComparisonController c,
  Widget child, {
  bool dark = false,
  String locale = 'pt',
  double scale = 1,
  GlobalKey<NavigatorState>? navigator,
}) => ComparisonScope(
  controller: c,
  child: MaterialApp(
    navigatorKey: navigator,
    theme: dark ? AppThemes.dark() : AppThemes.light(),
    locale: Locale(locale),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: child,
  ),
);

void main() {
  setUp(AppHttp.clearSession);
  testWidgets('saved places shares comparison selection without saving again', (
    tester,
  ) async {
    final old = AppHttp.client;
    AppHttp.token = 'evo04-test';
    final methods = <String>[];
    AppHttp.client = MockClient((request) async {
      methods.add(request.method);
      return http.Response('[]', 200);
    });
    final favorites = FavoritesController(
      service: FakeFavorites()..records[1] = favorite(),
    );
    final c = ComparisonController(service: Details());
    await tester.pumpWidget(
      harness(c, SavedPlacesScreen(userName: '', controller: favorites)),
    );
    await tester.pumpAndSettle();
    final action = find.byType(CompareButton).first;
    await tester.ensureVisible(action);
    await tester.tap(
      find.descendant(of: action, matching: find.byType(TextButton)),
    );
    await tester.pumpAndSettle();
    expect(c.places.length, 1);
    expect(methods.every((v) => v == 'GET'), isTrue);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    favorites.dispose();
    AppHttp.client = old;
    AppHttp.clearSession();
  });
  test(
    'visitor selection 0..3, fourth candidate requires explicit replacement',
    () {
      final c = ComparisonController();
      addTearDown(c.dispose);
      expect(c.places, isEmpty);
      for (var i = 1; i <= 3; i++) {
        expect(c.toggle(external(i)), ComparisonSelection.added);
        expect(c.places.length, i);
      }
      expect(c.toggle(external(4)), ComparisonSelection.full);
      expect(c.places.map((e) => e.name), ['Place 1', 'Place 2', 'Place 3']);
      c.replace(1, external(4));
      expect(c.places.map((e) => e.name), ['Place 1', 'Place 4', 'Place 3']);
      expect(c.toggle(external(1)), ComparisonSelection.removed);
      c.clear();
      expect(c.places, isEmpty);
    },
  );
  test(
    'identity requires identifiers, never name, proximity or coordinates',
    () async {
      final service = Details();
      final c = ComparisonController(service: service);
      addTearDown(c.dispose);
      c.toggle(internal(1));
      await Future<void>.delayed(Duration.zero);
      expect(
        c.contains(
          MapPlace.external({'external_id': 'osm:node:1', 'internal_id': 1}),
        ),
        isTrue,
      );
      c.toggle(
        MapPlace.external({'external_id': 'osm:node:2', 'nome': 'Place 1'}),
      );
      expect(c.places.length, 2);
      expect(
        c.toggle(MapPlace.internal({'nome': 'Place 1'})),
        ComparisonSelection.invalid,
      );
      expect(c.places.every((e) => !e.hasCoordinates), isTrue);
    },
  );
  test(
    'catalog and external IDs deduplicate without internal registration',
    () {
      final c = ComparisonController(service: Details());
      addTearDown(c.dispose);
      c.toggle(external(1));
      expect(
        c.contains(
          MapPlace.external({'catalog_id': 12, 'external_id': 'osm:node:1'}),
        ),
        isTrue,
      );
      expect(c.places.length, 1);
    },
  );
  test(
    'partial failure retries only affected place and caches reads',
    () async {
      final service = Details()..fail = true;
      final c = ComparisonController(service: service);
      addTearDown(c.dispose);
      c.toggle(internal(1));
      c.toggle(internal(2));
      await Future<void>.delayed(Duration.zero);
      expect(service.calls, 2);
      expect(c.entries[0].failed, isFalse);
      expect(c.entries[1].failed, isTrue);
      service.fail = false;
      await c.entries[1].retry();
      expect(service.calls, 3);
      expect(c.entries[1].failed, isFalse);
      await c.entries[0].select(c.places[0]);
      expect(service.calls, 3);
      reviewChanges.value++;
      await Future<void>.delayed(Duration.zero);
      expect(service.calls, 5);
    },
  );
  test(
    'late responses cannot restore removed selection or account data',
    () async {
      final service = Details()..pending = Completer();
      final c = ComparisonController(service: service);
      addTearDown(c.dispose);
      c.toggle(internal(1));
      c.setCriteria(['rampa_acesso']);
      AppHttp.clearSession();
      service.pending!.complete({'id_local': 1, 'nome': 'Late private data'});
      await Future<void>.delayed(Duration.zero);
      expect(c.places, isEmpty);
      expect(c.essential, isEmpty);
    },
  );
  test('catalog association refresh collapses verified duplicates, preserving order', () async {
    final service = Details()
      ..catalog = {
        'catalog_id': 5,
        'external_id': 'osm:node:5',
        'internal_id': 1,
      };
    final c = ComparisonController(service: service);
    addTearDown(c.dispose);
    c.toggle(internal(1));
    c.toggle(MapPlace.external({'catalog_id': 5, 'external_id': 'osm:node:5'}));
    await Future<void>.delayed(Duration.zero);
    expect(c.places.length, 1);
    expect(c.places.single.internalId, 1);
    expect(c.notice, isNotNull);
  });
  test(
    'refresh replaces optimistic overrides with current authoritative data',
    () async {
      final c = ComparisonController(service: Details());
      addTearDown(c.dispose);
      c.toggle(
        MapPlace.internal({
          'id_local': 1,
          '_resource_overrides': {
            'rampa_acesso': {'state': 'presence_reported'},
          },
        }),
      );
      await Future<void>.delayed(Duration.zero);
      expect(
        c.places.single.accessibility('rampa_acesso'),
        AccessibilityValue.unavailable,
      );
    },
  );
  test('removed place is different from an unevaluated feature', () async {
    final old = AppHttp.client;
    AppHttp.client = MockClient((_) async => http.Response('{}', 404));
    addTearDown(() => AppHttp.client = old);
    final c = ComparisonController();
    addTearDown(c.dispose);
    c.toggle(internal(1));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(c.entries.single.failed, isTrue);
    expect(c.entries.single.unavailable, isTrue);
    expect(c.places.length, 1);
  });
  testWidgets(
    'map panel and standalone external details expose shared selection',
    (tester) async {
      final c = ComparisonController();
      for (final widget in <Widget>[
        Scaffold(
          body: MapPlacePreview(
            place: external(1).toMap(),
            distanceLabel: '',
            onDetailsPressed: () {},
            onRoutePressed: null,
          ),
        ),
        MapPlaceDetailsScreen(
          place: external(1).toMap(),
          distanceLabel: '',
          canReview: false,
        ),
      ]) {
        await tester.pumpWidget(harness(c, widget));
        await tester.pumpAndSettle();
        final action = find.byType(CompareButton);
        await tester.ensureVisible(action);
        await tester.tap(
          find.descendant(of: action, matching: find.byType(TextButton)),
        );
        await tester.pump();
        expect(c.places.length, 1);
        c.clear();
        await tester.pump();
      }
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
  testWidgets(
    'internal detail exposes comparison without requiring coordinates',
    (tester) async {
      final old = AppHttp.client;
      AppHttp.client = MockClient(
        (request) async => request.url.path.contains('modal-avaliacoes')
            ? http.Response('[]', 200)
            : emptyAccessibilityResultsResponse(),
      );
      final c = ComparisonController(service: Details());
      await tester.pumpWidget(
        harness(c, PlaceDetailScreen(place: internal(1).toMap(), userName: '')),
      );
      await tester.pumpAndSettle();
      final action = find.byType(CompareButton);
      await tester.ensureVisible(action);
      await tester.tap(
        find.descendant(of: action, matching: find.byType(TextButton)),
      );
      await tester.pumpAndSettle();
      expect(c.places.length, 1);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      AppHttp.client = old;
    },
  );
  for (final entry in ['explore', 'suggestions']) {
    testWidgets('$entry selection uses same session and no write requests', (
      tester,
    ) async {
      final old = AppHttp.client;
      final methods = <String>[];
      AppHttp.client = MockClient((request) async {
        methods.add(request.method);
        if (request.url.path.contains('categorias')) {
          return http.Response('[]', 200);
        }
        if (request.url.path.endsWith('/1/')) {
          return http.Response(
            jsonEncode({
              'id_local': 1,
              'nome': 'Place 1',
              'categoria': 'outros',
            }),
            200,
          );
        }
        return asDiscoveryResponse(
          request,
          http.Response(
            jsonEncode([
              {
                'id_local': 1,
                'nome': 'Place 1',
                'categoria': 'outros',
                'accessibility': {
                  'rampa_acesso': {'state': 'presence_reported'},
                },
              },
            ]),
            200,
          ),
        );
      });
      final c = ComparisonController();
      await tester.pumpWidget(
        harness(
          c,
          entry == 'explore'
              ? const ExplorarScreen(
                  userName: '',
                  currentLocation: LatLng(0, 0),
                )
              : const SugestoesScreen(userName: ''),
        ),
      );
      await tester.pumpAndSettle();
      final action = find.byType(CompareButton).first;
      await tester.ensureVisible(action);
      await tester.tap(
        find.descendant(of: action, matching: find.byType(TextButton)),
      );
      await tester.pumpAndSettle();
      expect(c.places.length, 1);
      expect(methods.every((v) => v == 'GET'), isTrue);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      AppHttp.client = old;
    });
  }
  testWidgets(
    'desktop matrix aligns names and keeps all eight contract presentations',
    (tester) async {
      tester.view.physicalSize = const Size(1300, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final c = ComparisonController();
      c.toggle(external(1, state: 'divergent'));
      c.toggle(external(2, state: 'not_applicable', category: 'hotel'));
      c.toggle(external(3, state: 'limited'));
      c.setCriteria([
        'rampa_acesso',
        'quarto_adaptado',
        'removed_catalog_feature',
      ]);
      await tester.pumpWidget(harness(c, PlaceComparisonScreen(controller: c)));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(find.text('Divergente'), findsWidgets);
      expect(find.text('Não aplicável'), findsWidgets);
      expect(find.text('Fora do contexto'), findsWidgets);
      expect(find.textContaining('Indisponível no catálogo'), findsWidgets);
      expect(
        find.byKey(
          const ValueKey('comparison-essential-removed_catalog_feature'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
  testWidgets('card selection toggles without creating favorite or review', (
    tester,
  ) async {
    final c = ComparisonController();
    await tester.pumpWidget(
      harness(
        c,
        Scaffold(
          body: LocalCard(
            place: external(1).toMap(),
            distanceLabel: '',
            displayNameBuilder: (v) => v,
            refreshFavoriteOnMount: false,
          ),
        ),
      ),
    );
    final action = find.widgetWithText(TextButton, 'Comparar');
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pump();
    expect(c.places.length, 1);
    expect(find.text('Selecionado'), findsOneWidget);
    await tester.tap(find.text('Selecionado'));
    await tester.pump();
    expect(c.places, isEmpty);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
  testWidgets('fourth place offers explicit replacement or cancellation', (
    tester,
  ) async {
    final c = ComparisonController();
    for (var i = 1; i < 4; i++) {
      c.toggle(external(i));
    }
    await tester.pumpWidget(
      harness(c, Scaffold(body: CompareButton(place: external(4).toMap()))),
    );
    await tester.tap(find.text('Comparar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(c.places.length, 3);
    await tester.tap(find.text('Comparar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Place 2'));
    await tester.pumpAndSettle();
    expect(c.places.map((e) => e.name), ['Place 1', 'Place 4', 'Place 3']);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
  for (final width in [320.0, 1024.0]) {
    for (final dark in [false, true]) {
      for (final locale in ['pt', 'en']) {
        testWidgets(
          'comparison width=$width dark=$dark locale=$locale text 200%',
          (tester) async {
            tester.view.physicalSize = Size(width, 900);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);
            final c = ComparisonController();
            c.toggle(external(1, state: 'absence_reported'));
            c.toggle(external(2, state: 'limited', category: 'hotel'));
            c.setCriteria(['rampa_acesso']);
            c.setDifferences(true);
            await tester.pumpWidget(
              harness(
                c,
                PlaceComparisonScreen(controller: c),
                dark: dark,
                locale: locale,
                scale: 2,
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(c.essential, contains('rampa_acesso'));
            await tester.drag(
              find.byType(ListView).first,
              const Offset(0, -650),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox());
            c.dispose();
          },
        );
      }
    }
  }
  testWidgets('differences preserves essential alerts even with equal states', (
    tester,
  ) async {
    final c = ComparisonController();
    c.toggle(external(1, state: 'absence_reported'));
    c.toggle(external(2, state: 'absence_reported'));
    c.setCriteria(['rampa_acesso']);
    c.setDifferences(true);
    await tester.pumpWidget(harness(c, PlaceComparisonScreen(controller: c)));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -550));
    await tester.pumpAndSettle();
    expect(find.text('Ausência relatada'), findsNWidgets(2));
    expect(
      find.byKey(const ValueKey('comparison-essential-rampa_acesso')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
  testWidgets(
    'keyboard activates selection and preserves textual selected state',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final c = ComparisonController();
      await tester.pumpWidget(
        harness(c, Scaffold(body: CompareButton(place: external(1).toMap()))),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(c.places.length, 1);
      expect(find.text('Selecionado'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(c.places, isEmpty);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      semantics.dispose();
    },
  );
  testWidgets(
    'details and official route callback retain selection and criteria',
    (tester) async {
      final c = ComparisonController();
      c.toggle(
        MapPlace.external({
          ...external(1).data,
          'latitude': -16.3,
          'longitude': -48.9,
        }),
      );
      c.toggle(external(2));
      c.setCriteria(['rampa_acesso']);
      c.setDifferences(true);
      final navigator = GlobalKey<NavigatorState>();
      var routeCalls = 0;
      c.routeHandler = (request) async {
        routeCalls++;
        expect(request.place['external_id'], 'osm:node:1');
        await navigator.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) =>
                const Scaffold(body: Text('Official route presentation')),
          ),
        );
      };
      await tester.pumpWidget(
        harness(c, PlaceComparisonScreen(controller: c), navigator: navigator),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver ficha').first);
      await tester.pumpAndSettle();
      expect(find.byType(MapPlaceDetailsScreen), findsOneWidget);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(c.places.length, 2);
      expect(c.differencesOnly, isTrue);
      await tester.tap(find.text('Rota').first);
      await tester.pumpAndSettle();
      expect(find.text('Official route presentation'), findsOneWidget);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(routeCalls, 1);
      expect(c.places.length, 2);
      expect(c.essential, {'rampa_acesso'});
      expect(c.differencesOnly, isTrue);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
  testWidgets(
    'comparison opens only at two selections and hides duplicate opener',
    (tester) async {
      final c = ComparisonController();
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        harness(
          c,
          Scaffold(
            body: ComparisonBar(controller: c, navigator: navigator),
          ),
          navigator: navigator,
        ),
      );
      expect(find.text('Comparar agora'), findsNothing);
      c.toggle(external(1));
      await tester.pump();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      c.toggle(external(2));
      await tester.pump();
      await tester.tap(find.text('Comparar agora'));
      await tester.pumpAndSettle();
      expect(find.byType(PlaceComparisonScreen), findsOneWidget);
      expect(c.opened, isTrue);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(c.places.length, 2);
      expect(c.opened, isFalse);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
}
