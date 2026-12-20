import 'accessibility_catalog.dart';
import 'map_place.dart';

enum CompatibilityState {
  present,
  barrier,
  limited,
  divergent,
  unknown,
  notApplicable,
  unavailable,
}

class CompatibilityItem {
  const CompatibilityItem(
    this.id,
    this.essential,
    this.state,
    this.information,
  );
  final String id;
  final bool essential;
  final CompatibilityState state;
  final Map<String, dynamic> information;
}

class AccessibilityCompatibility {
  AccessibilityCompatibility._(this.items);
  final List<CompatibilityItem> items;
  int get reportedPresent =>
      items.where((e) => e.state == CompatibilityState.present).length;
  bool get essentialBarrier => items.any(
    (e) =>
        e.essential &&
        (e.state == CompatibilityState.barrier ||
            e.state == CompatibilityState.limited ||
            e.state == CompatibilityState.divergent),
  );
  bool get needsConfirmation => items.any(
    (e) =>
        e.state == CompatibilityState.unknown ||
        e.state == CompatibilityState.divergent ||
        e.state == CompatibilityState.limited,
  );
  factory AccessibilityCompatibility.forPlace(
    MapPlace place,
    Iterable<String> selected, {
    Iterable<String> essential = const [],
  }) {
    final ids = selected.toSet();
    final required = essential.toSet();
    return AccessibilityCompatibility._(
      ids
          .map((id) {
            final known = AccessibilityCatalog.ids.contains(id);
            final value = known
                ? place.accessibility(id)
                : AccessibilityValue.unknown;
            final state = !known
                ? CompatibilityState.unavailable
                : switch (value) {
                    AccessibilityValue.available => CompatibilityState.present,
                    AccessibilityValue.unavailable =>
                      CompatibilityState.barrier,
                    AccessibilityValue.limited => CompatibilityState.limited,
                    AccessibilityValue.divergent =>
                      CompatibilityState.divergent,
                    AccessibilityValue.notApplicable =>
                      CompatibilityState.notApplicable,
                    AccessibilityValue.unknown => CompatibilityState.unknown,
                  };
            return CompatibilityItem(
              id,
              required.contains(id),
              state,
              place.accessibilityInformation[id] is Map
                  ? Map<String, dynamic>.from(
                      place.accessibilityInformation[id] as Map,
                    )
                  : const {},
            );
          })
          .toList(growable: false),
    );
  }
}
