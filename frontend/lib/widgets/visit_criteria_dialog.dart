import 'package:flutter/material.dart';

import '../l10n/map_strings.dart';
import '../models/accessibility_catalog.dart';
import '../services/accessibility_preferences_service.dart';
import '../services/app_http.dart';
import 'accessibility_category_carousel.dart';

enum VisitSource { search, preferences, temporary }

typedef VisitCriteria = (VisitSource, Set<String>, Set<String>);

class VisitCriteriaDialog extends StatefulWidget {
  const VisitCriteriaDialog({
    super.key,
    required this.initial,
    required this.search,
    this.forComparison = false,
    this.categorized = false,
  });

  final VisitCriteria? initial;
  final Set<String> search;
  final bool forComparison;
  final bool categorized;

  @override
  State<VisitCriteriaDialog> createState() => _VisitCriteriaDialogState();
}

class _VisitCriteriaDialogState extends State<VisitCriteriaDialog> {
  final _session = AppHttp.sessionRevision.value;
  late VisitSource _source = widget.initial?.$1 ?? VisitSource.temporary;
  late Set<String> _resources = {...?widget.initial?.$2};
  late final Set<String> _essential = {...?widget.initial?.$3};
  bool _loading = false;
  bool _failed = false;
  String _category = 'physical';

  Future<void> _choose(VisitSource source) async {
    setState(() {
      _source = source;
      _resources = source == VisitSource.search ? {...widget.search} : {};
      _essential.clear();
      _loading = source == VisitSource.preferences;
      _failed = false;
    });
    if (!_loading) return;
    if (!AppHttp.authenticated) {
      setState(() {
        _loading = false;
        _failed = true;
      });
      return;
    }
    try {
      final preferences = await const AccessibilityPreferencesService().load();
      if (!mounted || _session != AppHttp.sessionRevision.value) return;
      setState(() {
        _resources = {...preferences.resources, ...preferences.unavailable};
        _loading = false;
      });
    } catch (_) {
      if (!mounted || _session != AppHttp.sessionRevision.value) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: AppHttp.sessionRevision,
    builder: (context, revision, _) {
      final valid = revision == _session;
      return AlertDialog(
        scrollable: true,
        title: Text(
          widget.forComparison
              ? context.mapText(
                  'Critérios da comparação',
                  'Comparison criteria',
                )
              : context.mapText('Critérios da visita', 'Visit criteria'),
        ),
        content: !valid
            ? Text(context.mapText('A sessão mudou.', 'The session changed.'))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.forComparison)
                    Text(
                      context.mapText(
                        'Seu perfil e os filtros da busca não serão alterados.',
                        'Your profile and search filters stay unchanged.',
                      ),
                    ),
                  for (final (source, pt, en) in [
                    if (!widget.forComparison || widget.search.isNotEmpty)
                      (
                        VisitSource.search,
                        'Usar critérios da busca',
                        'Use search criteria',
                      ),
                    if (AppHttp.authenticated)
                      (
                        VisitSource.preferences,
                        'Usar minhas preferências',
                        'Use my preferences',
                      ),
                    (
                      VisitSource.temporary,
                      widget.forComparison
                          ? 'Escolher para esta comparação'
                          : 'Escolher para esta visita',
                      widget.forComparison
                          ? 'Choose for this comparison'
                          : 'Choose for this visit',
                    ),
                  ])
                    TextButton(
                      onPressed: _loading ? null : () => _choose(source),
                      child: Text(context.mapText(pt, en)),
                    ),
                  if (_loading) const LinearProgressIndicator(),
                  if (_failed)
                    Text(
                      context.mapText(
                        'Não foi possível carregar as preferências.',
                        'Could not load preferences.',
                      ),
                    ),
                  if (!_loading && !_failed && widget.categorized)
                    AccessibilityCategoryCarousel(
                      categories: AccessibilityCatalog.dimensions.keys.toList(),
                      selected: _category,
                      onSelected: (value) => setState(() => _category = value),
                    ),
                  if (!_loading && !_failed)
                    for (final resource in AccessibilityCatalog.resources)
                      if ((!widget.categorized || resource.dimension == _category) &&
                          (_source == VisitSource.temporary ||
                              _resources.contains(resource.id))) ...[
                        if (_source == VisitSource.temporary)
                          CheckboxListTile(
                            title: Text(resource.name(context)),
                            value: _resources.contains(resource.id),
                            onChanged: (checked) => setState(() {
                              if (checked == true) {
                                _resources.add(resource.id);
                              } else {
                                _resources.remove(resource.id);
                                _essential.remove(resource.id);
                              }
                            }),
                          )
                        else
                          Text(resource.name(context)),
                        if (_resources.contains(resource.id))
                          CheckboxListTile(
                            title: Text(
                              context.mapText(
                                'Essencial: ${resource.name(context)}',
                                'Essential: ${resource.name(context)}',
                              ),
                            ),
                            value: _essential.contains(resource.id),
                            onChanged: (checked) => setState(() {
                              if (checked == true) {
                                _essential.add(resource.id);
                              } else {
                                _essential.remove(resource.id);
                              }
                            }),
                          ),
                      ],
                ],
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.mapText('Cancelar', 'Cancel')),
          ),
          if (valid) ...[
            TextButton(
              onPressed: _loading ? null : () => _choose(VisitSource.temporary),
              child: Text(context.mapText('Limpar', 'Clear')),
            ),
            FilledButton(
              onPressed: _loading || _failed
                  ? null
                  : () {
                      Navigator.of(context).pop((
                        _source,
                        Set<String>.unmodifiable(_resources),
                        Set<String>.unmodifiable(_essential),
                      ));
                    },
              child: Text(context.mapText('Aplicar', 'Apply')),
            ),
          ],
        ],
      );
    },
  );
}
