import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/accessibility_compatibility.dart';
import 'package:flutter_application_1/models/map_place.dart';

void main() {
  test('canonical states survive internal, OSM, and linked projections', () {
    const information = {
      'rampa_acesso': {'state': 'presence_reported'},
      'piso_tatil': {'state': 'limited'},
      'atendimento_libras': {'state': 'divergent'},
      'banheiro_acessivel': {'state': 'not_applicable'},
    };
    for (final place in [
      MapPlace.internal({'accessibility': information}),
      MapPlace.external({'external_accessibility': information}),
      MapPlace.external({
        'internal_id': 7,
        'linked_local': {'id_local': 7, 'accessibility': information},
      }),
    ]) {
      final result = AccessibilityCompatibility.forPlace(
        place,
        [...information.keys, 'rampa_acesso', 'retired'],
        essential: ['piso_tatil'],
      );
      expect(result.items.map((item) => item.state), [
        CompatibilityState.present,
        CompatibilityState.limited,
        CompatibilityState.divergent,
        CompatibilityState.notApplicable,
        CompatibilityState.unavailable,
      ]);
      expect(result.reportedPresent, 1);
      expect(result.essentialBarrier, isTrue);
    }
  });

  test('unknown and unavailable criteria never count as presence', () {
    final result = AccessibilityCompatibility.forPlace(
      MapPlace.internal({}),
      ['rampa_acesso', 'rampa_acesso', 'old-id'],
      essential: ['rampa_acesso'],
    );
    expect(result.items.length, 2);
    expect(result.reportedPresent, 0);
    expect(result.needsConfirmation, isTrue);
    expect(result.essentialBarrier, isFalse);
  });
  test('reported essential absence is a barrier', () {
    final result = AccessibilityCompatibility.forPlace(
      MapPlace.internal({
        'accessibility': {
          'rampa_acesso': {'state': 'absence_reported'},
        },
      }),
      ['rampa_acesso'],
      essential: ['rampa_acesso'],
    );
    expect(result.essentialBarrier, isTrue);
    expect(result.reportedPresent, 0);
  });
}
