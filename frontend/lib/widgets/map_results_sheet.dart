import 'package:flutter/material.dart';
import '../app_theme.dart';
import '../l10n/map_strings.dart';
import '../models/map_place.dart';
import '../models/place_category.dart';

class MapResultsSheet extends StatelessWidget {
  final List<MapPlace> places;
  final String? selectedId;
  const MapResultsSheet({
    super.key,
    required this.places,
    this.selectedId,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      context.mapText(
                        '${places.length} locais nos resultados',
                        '${places.length} places in results',
                      ),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: context.mapText('Fechar lista', 'Close list'),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              key: const ValueKey('map-results-list'),
              itemCount: places.length,
              itemBuilder: (context, index) {
                final place = places[index];
                final visual = categoryVisual(place.category);
                return ListTile(
                  key: ValueKey('map-result-${place.id}'),
                  minVerticalPadding: 16,
                  selected: place.id == selectedId,
                  leading: Icon(visual.icon, color: visual.color),
                  title: Text(context.placeName(place)),
                  subtitle: Text(
                    '${context.placeCategory(place)} · ${place.sourceLabel}\n${context.placeAddress(place)}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (place.hasCommunityRecognition)
                        Icon(Icons.accessible_forward, color: colors.success),
                      if (place.hasCommunityHighlight)
                        Icon(Icons.star, color: colors.warning),
                      if (place.id == selectedId)
                        Icon(Icons.check_circle, color: colors.primary),
                    ],
                  ),
                  onTap: () => Navigator.pop(context, place),
                );
              },
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('A posição dos locais permanece ancorada em suas coordenadas reais.'),
          ),
        ],
      ),
    );
  }
}
