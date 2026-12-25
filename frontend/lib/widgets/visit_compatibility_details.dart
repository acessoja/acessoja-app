import 'package:flutter/material.dart';

import '../l10n/map_strings.dart';
import '../models/accessibility_catalog.dart';
import '../models/accessibility_compatibility.dart';
import '../models/evidence.dart';
import '../models/map_place.dart';
import '../screens/evidence_details_screen.dart';
import 'feature_provenance.dart';
import 'visit_criteria_dialog.dart';

class VisitCompatibilityDetails extends StatelessWidget {
  const VisitCompatibilityDetails({
    super.key,
    required this.place,
    required this.result,
    required this.source,
    this.onProjection,
    this.onChanged,
    this.essentialFirst = false,
  });

  final MapPlace place;
  final AccessibilityCompatibility result;
  final VisitSource? source;
  final void Function(String, Map<String, dynamic>)? onProjection;
  final VoidCallback? onChanged;
  final bool essentialFirst;

  @override
  Widget build(BuildContext context) {
    if (result.items.isEmpty) return const SizedBox.shrink();
    final groups = [
      ('Presença relatada', 'Reported presence', {CompatibilityState.present}),
      (
        'Barreiras e limitações',
        'Barriers and limitations',
        {CompatibilityState.barrier, CompatibilityState.limited},
      ),
      (
        'A confirmar',
        'Needs confirmation',
        {CompatibilityState.divergent, CompatibilityState.unknown},
      ),
      (
        'Não aplicáveis ou indisponíveis',
        'Not applicable or unavailable',
        {CompatibilityState.notApplicable, CompatibilityState.unavailable},
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(switch (source) {
          VisitSource.search => context.mapText(
            'Critérios da busca',
            'Search criteria',
          ),
          VisitSource.preferences => context.mapText(
            'Minhas preferências',
            'My preferences',
          ),
          _ => context.mapText(
            'Escolhidos para esta visita',
            'Chosen for this visit',
          ),
        }),
        for (final essential in essentialFirst ? [true, false] : [null])
          for (final (pt, en, states) in groups)
            if (result.items.any(
              (item) =>
                  states.contains(item.state) &&
                  (essential == null || item.essential == essential),
            )) ...[
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Semantics(
                  header: true,
                  child: Text(
                    context.mapText(pt, en),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
              ),
              for (final item in result.items.where(
                (item) =>
                    states.contains(item.state) &&
                    (essential == null || item.essential == essential),
              ))
                _row(context, item),
            ],
      ],
    );
  }

  Widget _row(BuildContext context, CompatibilityItem item) {
    final resource = AccessibilityCatalog.find(item.id);
    final state = resource == null
        ? context.mapText(
            'Indisponível no catálogo',
            'Unavailable in the catalog',
          )
        : evidenceValue(
            context,
            item.information['state']?.toString() ?? 'unknown',
          );
    final alert =
        item.essential &&
        const {
          CompatibilityState.barrier,
          CompatibilityState.limited,
          CompatibilityState.divergent,
          CompatibilityState.unknown,
        }.contains(item.state);
    final title = Text(resource?.name(context) ?? item.id);
    final subtitle = Text(
      item.essential
          ? '${context.mapText('Essencial', 'Essential')} · $state'
          : state,
    );
    return resource == null
        ? ListTile(title: title, subtitle: subtitle)
        : ExpansionTile(
            key: ValueKey('visit-resource-${place.id}-${item.id}'),
            leading: alert
                ? Icon(
                    Icons.warning_amber,
                    color: Theme.of(context).colorScheme.error,
                  )
                : null,
            title: title,
            subtitle: subtitle,
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            childrenPadding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              FeatureProvenance(information: item.information, compact: false),
              if (place.internalId != null || place.externalId != null)
                TextButton(
                  onPressed: () => Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                      builder: (_) => EvidenceDetailsScreen(
                        localId: place.internalId,
                        externalId: place.externalId,
                        resource: item.id,
                        onSummary: (value) =>
                            onProjection?.call(item.id, value),
                        onChanged: onChanged,
                      ),
                    ),
                  ),
                  child: Text(context.mapText('Ver fontes', 'View sources')),
                ),
            ],
          );
  }
}
