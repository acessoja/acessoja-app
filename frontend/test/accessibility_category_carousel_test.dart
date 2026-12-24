  import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/app_theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_application_1/models/accessibility_catalog.dart';
import 'package:flutter_application_1/models/map_place.dart';
import 'package:flutter_application_1/screens/place_comparison_screen.dart';
import 'package:flutter_application_1/services/app_http.dart';
import 'package:flutter_application_1/services/comparison_controller.dart';
import 'package:flutter_application_1/widgets/accessibility_category_carousel.dart';
import 'package:flutter_application_1/widgets/accessibility_results_card.dart';
import 'package:flutter_application_1/widgets/resource_information_list.dart';
import 'package:flutter_application_1/widgets/quick_resource_report.dart';

import 'evo04_comparison_test.dart' as fixture;

Future<void> select(
  WidgetTester tester,
  String id, {
  String prefix = 'accessibility-category',
}) async {
  final button = find.byKey(ValueKey('$prefix-$id'));
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  setUp(AppHttp.clearSession);
  testWidgets(
    'real dimensions, textual semantics, touch selection and horizontal scrolling',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final c = ComparisonController();
      var selected = 'physical';
      await tester.pumpWidget(
        fixture.harness(
          c,
          Scaffold(
            body: StatefulBuilder(
              builder: (_, update) => AccessibilityCategoryCarousel(
                categories: AccessibilityCatalog.dimensions.keys.toList(),
                selected: selected,
                onSelected: (id) => update(() => selected = id),
              ),
            ),
          ),
        ),
      );
      for (final id in AccessibilityCatalog.dimensions.keys) {
        expect(
          find.byKey(ValueKey('accessibility-category-$id')),
          findsOneWidget,
        );
      }
      expect(
        tester
            .getSemantics(
              find.byKey(const ValueKey('accessibility-category-physical')),
            )
            .flagsCollection
            .isSelected,
        ui.Tristate.isTrue,
      );
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(-400, 0),
      );
      await tester.pumpAndSettle();
      expect(selected, 'physical');
      await select(tester, 'communication');
      expect(selected, 'communication');
      final rect = tester.getRect(
        find.byKey(const ValueKey('accessibility-category-communication')),
      );
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(tester.view.physicalSize.width));
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      semantics.dispose();
    },
  );

  testWidgets('keyboard Tab and Enter select without a horizontal gesture', (
    tester,
  ) async {
    final c = ComparisonController();
    var selected = 'physical';
    await tester.pumpWidget(
      fixture.harness(
        c,
        Scaffold(
          body: StatefulBuilder(
            builder: (_, update) => AccessibilityCategoryCarousel(
              categories: AccessibilityCatalog.dimensions.keys.toList(),
              selected: selected,
              onSelected: (id) => update(() => selected = id),
            ),
          ),
        ),
      ),
    );
    final button = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('accessibility-category-physical')),
    );
    expect(
      button.style!.side!.resolve({WidgetState.focused})!.width,
      AppGeometry.focusWidth,
    );
    // Previous arrow, first category, second category.
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(selected, 'visual');
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  for (final locale in ['pt', 'en']) {
    for (final dark in [false, true]) {
      testWidgets(
        '320px 200% locale=$locale dark=$dark has no clipped category text',
        (tester) async {
          tester.view.physicalSize = const Size(320, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final c = ComparisonController();
          await tester.pumpWidget(
            fixture.harness(
              c,
              const Scaffold(
                body: SingleChildScrollView(child: ResourceInformationList()),
              ),
              locale: locale,
              dark: dark,
              scale: 2,
            ),
          );
          await tester.pumpAndSettle();
          await select(tester, 'communication');
          expect(tester.takeException(), isNull);
          final text = tester.widget<Text>(
            find.text(locale == 'pt' ? 'Comunicação' : 'Communication'),
          );
          expect(text.maxLines, isNull);
          expect(text.overflow, isNull);
          await tester.pumpWidget(const SizedBox());
          c.dispose();
        },
      );
    }
  }

  for (final count in [2, 3]) {
    testWidgets(
      'comparison $count places filters by dimension and preserves essential jump and differences',
      (tester) async {
        final c = ComparisonController();
        for (var i = 1; i <= count; i++) {
          c.toggle(
            MapPlace.external({
              'external_id': 'osm:node:$i',
              'nome': 'Estabelecimento com nome longo $i sem truncamento',
              'categoria': 'outros',
              'accessibility': {
                'rampa_acesso': {'state': 'presence_reported'},
                'atendimento_libras': {
                  'state': i == 1 ? 'absence_reported' : 'unknown',
                },
              },
            }),
          );
        }
        c.setCriteria(['rampa_acesso', 'atendimento_libras']);
        c.setDifferences(true);
        await tester.pumpWidget(
          fixture.harness(c, PlaceComparisonScreen(controller: c)),
        );
        await tester.pumpAndSettle();
        final alert = find.byKey(
          const ValueKey('comparison-essential-atendimento_libras'),
        );
        await tester.ensureVisible(alert);
        await tester.pumpAndSettle();
        await tester.tap(alert);
        await tester.pumpAndSettle();
        expect(c.dimension, 'hearing');
        expect(find.byType(AccessibilityCategoryCarousel), findsOneWidget);
        await select(tester, 'physical', prefix: 'comparison-dimension');
        expect(
          find.textContaining('Sem diferenças nesta categoria'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('comparison-essential-atendimento_libras')),
          findsOneWidget,
        );
        expect(c.places.length, count);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        c.dispose();
      },
    );
  }

  testWidgets('dimension changes never reload selected place details', (
    tester,
  ) async {
    final service = fixture.Details();
    final c = ComparisonController(service: service);
    c.toggle(fixture.internal(1));
    c.toggle(fixture.internal(2));
    await tester.pumpWidget(
      fixture.harness(c, PlaceComparisonScreen(controller: c)),
    );
    await tester.pumpAndSettle();
    final calls = service.calls;
    for (final id in ['visual', 'hearing', 'physical']) {
      await select(tester, id, prefix: 'comparison-dimension');
    }
    expect(service.calls, calls);
    expect(c.dimension, 'physical');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      fixture.harness(c, PlaceComparisonScreen(controller: c)),
    );
    await tester.pumpAndSettle();
    expect(c.dimension, 'physical');
    expect(service.calls, calls);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets(
    'details reuse carousel, preserve quick-report return and do not fetch on category changes',
    (tester) async {
      AppHttp.token = 'category-test';
      final original = AppHttp.client;
      var requests = 0;
      AppHttp.client = MockClient((_) async {
        requests++;
        return http.Response('{}', 503);
      });
      final c = ComparisonController();
      await tester.pumpWidget(
        fixture.harness(
          c,
          const Scaffold(
            body: SingleChildScrollView(
              child: AccessibilityResultsCard(
                localId: 1,
                registeredData: {
                  'accessibility': {
                    'rampa_acesso': {'state': 'presence_reported'},
                    'piso_tatil': {'state': 'presence_reported'},
                  },
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final initial = requests;
      await select(tester, 'visual');
      expect(
        find.byKey(const ValueKey('resource-card-piso_tatil')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('resource-card-rampa_acesso')),
        findsNothing,
      );
      expect(requests, initial);
      final report = find.widgetWithText(OutlinedButton, 'Informar').first;
      await tester.ensureVisible(report);
      await tester.tap(report);
      await tester.pumpAndSettle();
      expect(find.byType(QuickResourceReport), findsOneWidget);
      Navigator.of(tester.element(find.byType(QuickResourceReport))).pop();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<AccessibilityCategoryCarousel>(
              find.byType(AccessibilityCategoryCarousel),
            )
            .selected,
        'visual',
      );
      final afterReport = requests;
      await select(tester, 'physical');
      expect(requests, afterReport);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      AppHttp.client = original;
      AppHttp.clearSession();
    },
  );

  testWidgets(
    'empty resource dimension stays explicit without dropping stored information',
    (tester) async {
      final c = ComparisonController();
      await tester.pumpWidget(
        fixture.harness(
          c,
          const Scaffold(
            body: ResourceInformationList(dimensionFilter: 'retired-dimension'),
          ),
        ),
      );
      expect(find.text('Sem recursos nesta categoria.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
  testWidgets('retired nonessential criteria remain visible outside catalog dimensions', (tester) async {
    final c = ComparisonController();
    c.toggle(fixture.external(1)); c.toggle(fixture.external(2));
    c.setVisitCriteria(['retired-feature'], const [], 'temporary');
    await tester.pumpWidget(fixture.harness(c, PlaceComparisonScreen(controller: c)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('retired-feature'), 400,
      scrollable: find.byWidgetPredicate((widget) => widget is Scrollable && widget.axisDirection == AxisDirection.down).first);
    await tester.pumpAndSettle();
    expect(find.text('retired-feature'), findsOneWidget);
    expect(find.text('Indisponível no catálogo'), findsWidgets);
    expect(c.criteria, {'retired-feature'});
    await tester.pumpWidget(const SizedBox()); c.dispose();
  });
}
