import 'package:flutter/material.dart';

import '../l10n/accessibility_strings.dart';
import '../l10n/strings.dart';
import '../models/accessibility_catalog.dart';
import '../models/discovery_filters.dart';
import '../models/map_place.dart';
import '../models/place_category.dart';
import '../models/place_subcategories.dart';

class AccessibilityFilterPanel extends StatefulWidget {
  final DiscoveryFilters initial;
  final void Function(DiscoveryFilters, Set<String>) onApply;
  final VoidCallback onCancel;
  final DiscoveryFilterState? personalState;
  const AccessibilityFilterPanel({
    super.key,
    required this.initial,
    required this.onApply,
    required this.onCancel,
    this.personalState,
  });
  @override
  State<AccessibilityFilterPanel> createState() =>
      _AccessibilityFilterPanelState();
}

class _AccessibilityFilterPanelState extends State<AccessibilityFilterPanel> {
  late DiscoveryFilters _draft;
  final _touched = <String>{};
  String _categorySearch = '';
  String? _feedback;
  @override
  void initState() {
    super.initState();
    _draft = widget.initial.copyWith(sources: const []);
  }

  String text(String pt, String en) => context.accessibilityText(pt, en);

  String resourceGroup(AccessibilityResource resource) {
    if (resource.id == 'banheiro_acessivel') return 'restroom';
    if (resource.id == 'vagas_reservadas') return 'parking';
    return resource.dimension;
  }

  String groupLabel(String group) => group == 'restroom'
      ? text('Banheiros', 'Restrooms')
      : group == 'parking'
      ? text('Estacionamento', 'Parking')
      : AccessibilityCatalog.dimensionLabel(context, group);

  bool _matchesCategory(MapEntry<String, PlaceCategoryVisual> entry) {
    if (_categorySearch.isEmpty ||
        normalizePlaceText('${entry.value.portuguese} ${entry.value.english}')
            .contains(_categorySearch)) {
      return true;
    }
    return placeSubcategories.values.any(
      (child) =>
          child['parent'] == entry.key &&
          normalizePlaceText('${child['pt']} ${child['en']}')
              .contains(_categorySearch),
    );
  }

  @override
  Widget build(BuildContext context) => FocusTraversalGroup(
    child: SingleChildScrollView(
      key: const ValueKey('accessibility-filter-scroll'),
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              context.l10n.filters,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            text(
              'Combine categoria, acessibilidade e ordenação.',
              'Combine category, accessibility and ordering.',
            ),
          ),
          const SizedBox(height: 16),
          _FilterGroup(
            title: text('Ordenação', 'Ordering'),
            summary: _draft.ordering == 'name'
                ? text('Nome', 'Name')
                : _draft.ordering == 'rating'
                ? text('Avaliações', 'Reviews')
                : text('Proximidade', 'Proximity'),
            children: [
              DropdownButtonFormField<String>(
                key: const ValueKey('filter-ordering'),
                initialValue: _draft.ordering,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: text(
                    'Desempate / ordenação',
                    'Tie-break / ordering',
                  ),
                ),
                items: [
                  DropdownMenuItem(
                    value: 'proximity',
                    child: Text(text('Proximidade', 'Proximity')),
                  ),
                  DropdownMenuItem(
                    value: 'name',
                    child: Text(text('Nome', 'Name')),
                  ),
                  DropdownMenuItem(
                    value: 'rating',
                    child: Text(text('Avaliações visíveis', 'Visible reviews')),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _draft = _draft.copyWith(ordering: value));
                  }
                },
              ),
              Text(
                text(
                  'Sem origem válida, proximidade usa nome. Na priorização, o número de correspondências vem primeiro.',
                  'Without a valid origin, proximity falls back to name. When prioritizing, match count comes first.',
                ),
              ),
            ],
          ),
          _FilterGroup(
            title: text('Categoria do estabelecimento', 'Place category'),
            summary: text(
              '${_draft.categories.length} selecionadas',
              '${_draft.categories.length} selected',
            ),
            children: [
              TextField(
                key: const ValueKey('category-picker-search'),
                decoration: InputDecoration(
                  labelText: text(
                    'Encontrar categoria ou subtipo',
                    'Find category or subtype',
                  ),
                ),
                onChanged: (value) =>
                    setState(() => _categorySearch = normalizePlaceText(value)),
              ),
              for (final entry in placeCategoryVisuals.entries)
                if (_matchesCategory(entry))
                  ExpansionTile(
                    key: PageStorageKey('filter-category-group-${entry.key}'),
                    title: CheckboxListTile(
                      key: ValueKey('filter-category-${entry.key}'),
                      title: Text(
                        text(entry.value.portuguese, entry.value.english),
                      ),
                      tristate: true,
                      subtitle: Text(
                        text(
                          'Categoria ampla inclui locais antigos sem subtipo.',
                          'Broad category includes legacy places without a subtype.',
                        ),
                      ),
                      value: !_draft.categories.contains(entry.key)
                          ? false
                          : _draft.subcategories.any(
                              (id) =>
                                  placeSubcategories[id]!['parent'] ==
                                  entry.key,
                            )
                          ? null
                          : true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      onChanged: (_) => setState(() {
                        final selected = {..._draft.categories};
                        final children = {..._draft.subcategories};
                        if (selected.contains(entry.key)) {
                          selected.remove(entry.key);
                          children.removeWhere(
                            (id) =>
                                placeSubcategories[id]!['parent'] == entry.key,
                          );
                        } else {
                          selected.add(entry.key);
                        }
                        _draft = _draft.copyWith(
                          categories: selected,
                          subcategories: children,
                        );
                      }),
                    ),
                    children: [
                      for (final child in placeSubcategories.entries.where(
                        (child) => child.value['parent'] == entry.key,
                      ))
                        if (_categorySearch.isEmpty ||
                            normalizePlaceText(
                              '${child.value['pt']} ${child.value['en']} ${entry.value.portuguese} ${entry.value.english}',
                            ).contains(_categorySearch))
                          CheckboxListTile(
                            key: ValueKey('filter-subcategory-${child.key}'),
                            title: Text(
                              text(child.value['pt']!, child.value['en']!),
                            ),
                            value: _draft.subcategories.contains(child.key),
                            controlAffinity: ListTileControlAffinity.leading,
                            onChanged: (value) => setState(() {
                              final parents = {..._draft.categories, entry.key};
                              final children = {..._draft.subcategories};
                              if (value == true) {
                                children.add(child.key);
                              } else {
                                children.remove(child.key);
                              }
                              _draft = _draft.copyWith(
                                categories: parents,
                                subcategories: children,
                              );
                              if (!children.any(
                                (id) =>
                                    placeSubcategories[id]!['parent'] ==
                                    entry.key,
                              )) {
                                _feedback = text(
                                  'Sem subtipo selecionado: a categoria voltou a ser ampla.',
                                  'No subtype selected: the category is broad again.',
                                );
                              }
                            }),
                          ),
                    ],
                  ),
              if (_categorySearch.isNotEmpty &&
                  !placeCategoryVisuals.entries.any(_matchesCategory))
                Semantics(
                  key: const ValueKey('category-search-empty'),
                  container: true,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(context.categorySearchEmpty),
                  ),
                ),
              if (_feedback != null)
                Semantics(liveRegion: true, child: Text(_feedback!)),
            ],
          ),
          _FilterGroup(
            title: context.l10n.accessibility,
            key: const ValueKey('filter-group-accessibility'),
            summary: text(
              '${_draft.resources.length} selecionados',
              '${_draft.resources.length} selected',
            ),
            children: [
              _FilterGroup(
                title: text('Modo de acessibilidade', 'Accessibility matching'),
                children: [
                  DropdownButtonFormField<ResourceMode>(
                    key: const ValueKey('filter-resource-mode'),
                    initialValue: _draft.resourceMode,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: text('Recursos manuais', 'Manual features'),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: ResourceMode.prioritize,
                        child: Text(text('Priorizar', 'Prioritize')),
                      ),
                      DropdownMenuItem(
                        value: ResourceMode.all,
                        child: Text(text('Todos', 'All')),
                      ),
                      DropdownMenuItem(
                        value: ResourceMode.any,
                        child: Text(text('Pelo menos um', 'At least one')),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setState(
                          () => _draft = _draft.copyWith(resourceMode: value),
                        );
                      }
                    },
                  ),
                  Text(
                    _draft.resourceMode == ResourceMode.prioritize
                        ? text(
                            'Ordena por presença relatada sem excluir locais. Desconhecidos não somam correspondências.',
                            'Orders by reported presence without excluding places. Unknown features add no matches.',
                          )
                        : _draft.resourceMode == ResourceMode.all
                        ? text(
                            'Exige todos os recursos manuais selecionados.',
                            'Requires all selected manual features.',
                          )
                        : text(
                            'Exige pelo menos um recurso manual selecionado.',
                            'Requires at least one selected manual feature.',
                          ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
              Semantics(
                header: true,
                child: Text(
                  context.l10n.accessibility,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              for (final group
                  in AccessibilityCatalog.resources.map(resourceGroup).toSet())
                _FilterGroup(
                  title: groupLabel(group),
                  key: ValueKey('filter-group-$group'),
                  summary: text(
                    '${_draft.resources.where((id) => resourceGroup(AccessibilityCatalog.find(id)!) == group).length} selecionados',
                    '${_draft.resources.where((id) => resourceGroup(AccessibilityCatalog.find(id)!) == group).length} selected',
                  ),
                  children: [
                    for (final resource in AccessibilityCatalog.resources.where(
                      (item) => resourceGroup(item) == group,
                    ))
                      CheckboxListTile(
                        key: ValueKey('filter-resource-${resource.id}'),
                        title: Text(resource.name(context)),
                        selected: _draft.resources.contains(resource.id),
                        selectedTileColor: Theme.of(context)
                            .colorScheme
                            .primaryContainer,
                        secondary: Tooltip(
                          message: resource.description(context),
                          triggerMode: TooltipTriggerMode.tap,
                          child: const Padding(
                            padding: EdgeInsets.all(8),
                            child: Icon(Icons.info_outline),
                          ),
                        ),
                        value: _draft.resources.contains(resource.id),
                        controlAffinity: ListTileControlAffinity.leading,
                        onChanged: (value) => setState(() {
                          final selected = {..._draft.resources};
                          _touched.add(resource.id);
                          if (value == true) {
                            selected.add(resource.id);
                          } else {
                            selected.remove(resource.id);
                          }
                          _draft = _draft.copyWith(resources: selected);
                        }),
                      ),
                  ],
                ),
              if (_draft.resourceMode != ResourceMode.prioritize)
                _FilterGroup(
                  title: text(
                    'Informações incompletas',
                    'Incomplete information',
                  ),
                  children: [
                    CheckboxListTile(
                      key: const ValueKey('filter-include-unknown'),
                      value: _draft.includeUnknown,
                      title: Text(
                        text(
                          'Incluir locais com informações incompletas',
                          'Include places with incomplete information',
                        ),
                      ),
                      subtitle: Text(
                        text(
                          'Permite unknown; ausência, divergência e acesso parcial não passam por esse opt-in.',
                          'Allows unknown; absence, conflicting reports and partial access do not pass this opt-in.',
                        ),
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                      onChanged: (value) => setState(
                        () => _draft = _draft.copyWith(
                          includeUnknown: value == true,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          if (widget.personalState?.personalized == true)
            _FilterGroup(
              title: text('Preferências pessoais', 'Personal preferences'),
              summary: text(
                '${widget.personalState!.appliedPreferences.length} selecionadas',
                '${widget.personalState!.appliedPreferences.length} selected',
              ),
              children: [
                for (final id in widget.personalState!.appliedPreferences)
                  ListTile(
                    leading: const Icon(Icons.check_circle_outline),
                    title: Text(AccessibilityCatalog.find(id)!.name(context)),
                  ),
                Text(
                  text(
                    'A seleção pessoal permanece independente dos filtros manuais.',
                    'Personal selection remains independent from manual filters.',
                  ),
                ),
              ],
            ),
          TextButton(
            key: const ValueKey('filter-clear'),
            child: Text(text('Limpar filtros', 'Clear filters')),
            onPressed: () => setState(() {
              _touched.addAll(_draft.resources);
              _draft = DiscoveryFilters();
            }),
          ),
          ElevatedButton(
            key: const ValueKey('map-apply-filters'),
            onPressed: () => widget.onApply(_draft, Set.unmodifiable(_touched)),
            child: Text(context.l10n.applyFilters),
          ),
          OutlinedButton(
            key: const ValueKey('map-cancel-filters'),
            onPressed: widget.onCancel,
            child: Text(text('Cancelar', 'Cancel')),
          ),
        ],
      ),
    ),
  );
}

class _FilterGroup extends StatelessWidget {
  const _FilterGroup({
    super.key,
    required this.title,
    required this.children,
    this.summary,
  });
  final String title;
  final String? summary;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      leading: Icon(
        title == context.l10n.accessibility
            ? Icons.accessible_forward
            : title.contains('ategor')
            ? Icons.storefront
            : title.contains('rden')
            ? Icons.swap_vert
            : Icons.tune,
        color: Theme.of(context).colorScheme.primary,
      ),
      title: Text(title),
      subtitle: summary == null ? null : Text(summary!),
      childrenPadding: const EdgeInsets.all(12),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}
