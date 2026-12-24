import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../l10n/map_strings.dart';
import '../models/map_place.dart';
import '../services/comparison_controller.dart';
import '../services/app_http.dart';
import '../screens/place_comparison_screen.dart';

class ComparisonScope extends InheritedNotifier<ComparisonController> {
  const ComparisonScope({
    super.key,
    required ComparisonController controller,
    required super.child,
  }) : super(notifier: controller);
  static ComparisonController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ComparisonScope>()?.notifier;
}

MapPlace comparisonPlace(Map<String, dynamic> data) =>
    data['source'] == 'openstreetmap'
    ? MapPlace.external(data)
    : MapPlace.internal(data);

class CompareButton extends StatelessWidget {
  const CompareButton({super.key, required this.place, this.searchCriteria = const {}});
  final Map<String, dynamic> place;
  final Set<String> searchCriteria;
  @override
  Widget build(BuildContext context) {
    final controller = ComparisonScope.maybeOf(context);
    final model = comparisonPlace(place);
    if (controller == null || !ComparisonController.valid(model)) {
      return const SizedBox.shrink();
    }
    final selected = controller.contains(model);
    return Semantics(
      selected: selected,
      child: TextButton.icon(
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        icon: Icon(
          selected ? Icons.check_circle_outline : Icons.compare_arrows_outlined,
          size: 22,
        ),
        label: Text(
          selected
              ? context.mapText('Selecionado', 'Selected')
              : context.mapText('Comparar', 'Compare'),
        ),
        onPressed: () async {
          if (searchCriteria.isNotEmpty) {
            controller.searchResources..clear()..addAll(searchCriteria);
          }
          final result = controller.toggle(model);
          if (result != ComparisonSelection.full) return;
          final candidates = controller.places;
        final session = AppHttp.sessionRevision.value;
          final replace = await showDialog<int>(
            context: context,
            builder: (dialog) => SimpleDialog(
              title: Text(
                context.mapText(
                  'Substituir qual local?',
                  'Which place should be replaced?',
                ),
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    context.mapText(
                      'Você já selecionou três locais.',
                      'You have already selected three places.',
                    ),
                  ),
                ),
                for (var i = 0; i < candidates.length; i++)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(dialog, i),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Text(candidates[i].name),
                    ),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: Text(context.mapText('Cancelar', 'Cancel')),
                ),
              ],
            ),
          );
        if (session == AppHttp.sessionRevision.value && replace != null &&
              context.mounted &&
              candidates.length == controller.places.length &&
              List.generate(
                candidates.length,
                (i) => ComparisonController.same(
                  candidates[i],
                  controller.places[i],
                ),
              ).every((e) => e)) {
            controller.replace(replace, model);
          }
        },
      ),
    );
  }
}

class ComparisonBar extends StatelessWidget {
  const ComparisonBar({
    super.key,
    required this.controller,
    required this.navigator,
  });
  final ComparisonController controller;
  final GlobalKey<NavigatorState> navigator;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final count = controller.entries.length;
      if (count == 0 || controller.opened) return const SizedBox.shrink();
      return Material(
        color: AppColors.of(context).surface,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text(
                    context.mapText(
                      '$count de 3 locais selecionados',
                      '$count of 3 places selected',
                    ),
                  ),
                ),
                TextButton(
                  onPressed: controller.clear,
                  child: Text(
                    context.mapText('Limpar seleção', 'Clear selection'),
                  ),
                ),
                FilledButton(
                  onPressed: count < 2
                      ? null
                      : () async {
                          controller.opened = true;
                          controller.setDifferences(controller.differencesOnly);
                          try {
                            await navigator.currentState?.push(
                              MaterialPageRoute<void>(builder: (_) => PlaceComparisonScreen(controller: controller)),
                            );
                          } finally {
                            controller.opened = false;
                            controller.setDifferences(controller.differencesOnly);
                          }
                        },
                  child: Text(context.mapText('Comparar agora', 'Compare now')),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
