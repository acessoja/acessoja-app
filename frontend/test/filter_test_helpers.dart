import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/accessibility_catalog.dart';

/// Opens only the EVO-17 groups containing the requested control.
Future<void> openFilterControl(WidgetTester tester, Finder target) async {
  final description = target.toString();
  Future<void> expand(Finder tile) async {
    if (tile.evaluate().isEmpty) return;
    tile = tile.first;
    final state = tester.widget<Expansible>(find.descendant(of: tile, matching: find.byType(Expansible)).first).controller;
    if (!state.isExpanded) {
      await tester.ensureVisible(tile);
      await tester.tap(find.byWidget(tester.widget<ExpansionTile>(tile).title));
      await tester.pumpAndSettle();
    }
  }
  Finder group(String key) => find.descendant(
    of: find.byKey(ValueKey(key)), matching: find.byType(ExpansionTile));
  if (description.contains('filter-category-') || description.contains('category-picker-search')) {
    await expand(find.byWidgetPredicate((w) => w is ExpansionTile && w.title is Text &&
      ['Categoria do estabelecimento', 'Place category'].contains((w.title as Text).data)));
  }
  final match = RegExp(r'filter-resource-([a-z_]+)').firstMatch(description);
  if (match != null || description.contains('filter-include-unknown')) {
    await expand(group('filter-group-accessibility'));
    final resource = AccessibilityCatalog.find(match?.group(1) ?? '');
    if (resource != null) {
      final key = resource.id == 'banheiro_acessivel' ? 'restroom'
        : resource.id == 'vagas_reservadas' ? 'parking' : resource.dimension;
      await expand(group('filter-group-$key'));
    }
    if (match?.group(1) == 'mode') {
      await expand(find.byWidgetPredicate((w) => w is ExpansionTile && w.title is Text && (w.title as Text).data == 'Modo de acessibilidade'));
    }
  }
}
