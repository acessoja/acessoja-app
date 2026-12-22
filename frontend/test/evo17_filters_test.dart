import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/discovery_filters.dart';
import 'package:flutter_application_1/models/discovery_query.dart';
import 'package:flutter_application_1/models/map_place.dart';
import 'package:flutter_application_1/widgets/accessibility_filter_panel.dart';

void main() {
  test('Integrated discovery ignores legacy source restrictions', () {
    final query = DiscoveryQuery(
      unified: true,
      filters: DiscoveryFilters(sources: [PlaceSource.acessoja]),
    );
    expect(query.parameters.containsKey('origens'), isFalse);
  });
  testWidgets(
    'Groups collapse, clear is a draft and cancel preserves initial',
    (tester) async {
      final initial = DiscoveryFilters(categories: ['restaurante']);
      var cancelled = false;
      DiscoveryFilters? applied;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AccessibilityFilterPanel(
              initial: initial,
              onApply: (value, _) => applied = value,
              onCancel: () => cancelled = true,
            ),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey('category-picker-search')),
        findsNothing,
      );
      await tester.tap(find.text('Place category'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('category-picker-search')),
        findsOneWidget,
      );
      await tester.ensureVisible(find.byKey(const ValueKey('filter-clear')));
      await tester.tap(find.byKey(const ValueKey('filter-clear')));
      await tester.pumpAndSettle();
      expect(initial.categories, contains('restaurante'));
      await tester.ensureVisible(
        find.byKey(const ValueKey('map-cancel-filters')),
      );
      await tester.tap(find.byKey(const ValueKey('map-cancel-filters')));
      expect(cancelled, isTrue);
      expect(applied, isNull);
      await tester.tap(find.byKey(const ValueKey('map-apply-filters')));
      expect(applied!.categories, isEmpty);
    },
  );
  testWidgets('Narrow screen at 200 percent supports groups in both themes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: AccessibilityFilterPanel(
              initial: DiscoveryFilters(),
              onApply: (_, __) {},
              onCancel: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byType(ExpansionTile).last);
      await tester.tap(find.byType(ExpansionTile).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets(
    'Selecting a resource applies it and preserves personal snapshot',
    (tester) async {
      final personal = DiscoveryFilterState().applyPreferences([
        'rampa_acesso',
      ]);
      DiscoveryFilters? applied;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AccessibilityFilterPanel(
              initial: DiscoveryFilters(),
              personalState: personal,
              onApply: (value, _) => applied = value,
              onCancel: () {},
            ),
          ),
        ),
      );
      Future<void> open(String id) async {
        final group = find.byKey(ValueKey(id));
        await tester.ensureVisible(group);
        await tester.tap(
          find
              .descendant(of: group, matching: find.byType(ExpansionTile))
              .first,
        );
        await tester.pumpAndSettle();
      }

      await open('filter-group-accessibility');
      await open('filter-group-physical');
      final ramp = find.byKey(const ValueKey('filter-resource-rampa_acesso'));
      await tester.ensureVisible(ramp);
      await tester.tap(ramp);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(ramp).value, isTrue);
      expect(applied, isNull);
      final apply = find.byKey(const ValueKey('map-apply-filters'));
      await tester.ensureVisible(apply);
      await tester.tap(apply);
      expect(applied!.resources, contains('rampa_acesso'));
      expect(personal.appliedPreferences, contains('rampa_acesso'));
    },
  );
}
