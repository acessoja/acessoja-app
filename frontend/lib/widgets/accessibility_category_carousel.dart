import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../l10n/map_strings.dart';
import '../models/accessibility_catalog.dart';

/// Presentation only: dimension IDs and the active filter belong to the caller.
class AccessibilityCategoryCarousel extends StatefulWidget {
  const AccessibilityCategoryCarousel({
    super.key,
    required this.categories,
    required this.selected,
    required this.onSelected,
    this.keyPrefix = 'accessibility-category',
  });
  final List<String> categories;
  final String? selected;
  final ValueChanged<String> onSelected;
  final String keyPrefix;

  static IconData icon(String id) => switch (id) {
    'physical' => Icons.accessible_forward_outlined,
    'visual' => Icons.visibility_outlined,
    'hearing' => Icons.hearing_outlined,
    'sensory' => Icons.spa_outlined,
    'cognitive' => Icons.psychology_outlined,
    'communication' => Icons.chat_bubble_outline,
    _ => Icons.accessibility_new_outlined,
  };

  static String label(BuildContext context, String id) => switch (id) {
    'physical' => context.mapText('Mobilidade', 'Mobility'),
    'visual' => context.mapText('Visual', 'Visual'),
    'hearing' => context.mapText('Auditiva', 'Hearing'),
    'sensory' => context.mapText('Sensorial', 'Sensory'),
    'cognitive' => context.mapText('Orientação', 'Orientation'),
    'communication' => context.mapText('Comunicação', 'Communication'),
    _ => AccessibilityCatalog.dimensionLabel(context, id),
  };

  @override
  State<AccessibilityCategoryCarousel> createState() => _CarouselState();
}

class _CarouselState extends State<AccessibilityCategoryCarousel> {
  final _scroll = ScrollController();
  final _anchors = <String, GlobalKey>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _reveal(widget.selected),
    );
  }

  @override
  void didUpdateWidget(covariant AccessibilityCategoryCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _reveal(widget.selected),
      );
    }
  }

  void _reveal(String? id) {
    if (!mounted || !_scroll.hasClients) return;
    final target = _anchors[id]?.currentContext?.findRenderObject();
    if (target != null && target.attached) {
      _scroll.position.ensureVisible(
        target,
        alignment: .5,
        duration: const Duration(milliseconds: 180),
      );
    }
  }

  void _move(double direction) {
    if (!_scroll.hasClients) return;
    final offset =
        (_scroll.offset + direction * _scroll.position.viewportDimension * .8)
            .clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.animateTo(
      offset,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final categories = widget.categories
        .where(AccessibilityCatalog.dimensions.containsKey)
        .toSet()
        .toList();
    final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
    return Row(
      children: [
        IconButton(
          tooltip: context.mapText(
            'Categorias anteriores',
            'Previous categories',
          ),
          onPressed: () => _move(-1),
          icon: const Icon(Icons.chevron_left, size: 22),
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final id in categories)
                    Padding(
                      key: _anchors.putIfAbsent(id, GlobalKey.new),
                      padding: const EdgeInsetsDirectional.only(
                        end: AppSpacing.sm,
                      ),
                      child: SizedBox(
                        width: 88 * scale.clamp(1.0, 1.5),
                        child: Focus(
                          canRequestFocus: false,
                          onFocusChange: (focused) {
                            if (focused) _reveal(id);
                          },
                          child: MergeSemantics(
                            child: Semantics(
                              selected: widget.selected == id,
                              label: AccessibilityCatalog.dimensionLabel(
                                context,
                                id,
                              ),
                              child: OutlinedButton(
                                key: ValueKey('${widget.keyPrefix}-$id'),
                                onPressed: () => widget.onSelected(id),
                                style:
                                    OutlinedButton.styleFrom(
                                      minimumSize: const Size(48, 72),
                                      padding: const EdgeInsets.all(8),
                                      backgroundColor: widget.selected == id
                                          ? colors.primarySoft
                                          : colors.surface,
                                      foregroundColor: widget.selected == id
                                          ? colors.primary
                                          : colors.text,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(
                                          AppGeometry.controlRadius,
                                        ),
                                      ),
                                    ).copyWith(
                                      side: WidgetStateProperty.resolveWith(
                                        (states) => BorderSide(
                                          color:
                                              states.contains(
                                                    WidgetState.focused,
                                                  ) ||
                                                  widget.selected == id
                                              ? colors.primary
                                              : colors.border,
                                          width:
                                              states.contains(
                                                WidgetState.focused,
                                              )
                                              ? AppGeometry.focusWidth
                                              : widget.selected == id
                                              ? 2
                                              : 1,
                                        ),
                                      ),
                                    ),
                                child: ExcludeSemantics(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        AccessibilityCategoryCarousel.icon(id),
                                        size: 22,
                                      ),
                                      const SizedBox(height: AppSpacing.xs),
                                      Text(
                                        AccessibilityCategoryCarousel.label(
                                          context,
                                          id,
                                        ),
                                        textAlign: TextAlign.center,
                                        softWrap: true,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: context.mapText('Próximas categorias', 'Next categories'),
          onPressed: () => _move(1),
          icon: const Icon(Icons.chevron_right, size: 22),
        ),
      ],
    );
  }
}
