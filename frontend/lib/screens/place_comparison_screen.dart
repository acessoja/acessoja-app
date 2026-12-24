import '../widgets/accessibility_category_carousel.dart';

import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../l10n/map_strings.dart';
import '../models/accessibility_catalog.dart';
import '../models/accessibility_compatibility.dart';
import '../models/map_place.dart';
import '../services/app_http.dart';
import '../services/comparison_controller.dart';
import '../widgets/visit_criteria_dialog.dart';
import '../services/current_position.dart';
import '../navigation.dart';
import '../widgets/favorite_button.dart';
import '../widgets/feature_provenance.dart';
import 'place_detail_screen.dart';
import 'map_place_details_screen.dart';
import 'place_reviews_screen.dart';
import 'review_editor_screen.dart';
import '../widgets/external_place_registration.dart';

/// A resource-centered layout on narrow screens; aligned matrix on larger ones.
class PlaceComparisonScreen extends StatefulWidget {
  const PlaceComparisonScreen({super.key, required this.controller});
  final ComparisonController controller;
  @override
  State<PlaceComparisonScreen> createState() => _ComparisonState();
}

class _ComparisonState extends State<PlaceComparisonScreen> {
  ComparisonController get c => widget.controller;
  final _scroll = ScrollController();
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _details(MapPlace p) async {
    final navigator = Navigator.of(context);
    final focus = FocusManager.instance.primaryFocus;
    final session = AppHttp.sessionRevision.value;
    final entry = c.entries.where((e) => identical(e.place, p)).firstOrNull;
    final result = await navigator.push(
      MaterialPageRoute<Object?>(
        builder: (_) => p.isExternal
            ? MapPlaceDetailsScreen(
                place: p.toMap(),
                distanceLabel: '',
                canReview: AppHttp.authenticated,
                onRouteRequested: c.routeHandler,
              )
            : PlaceDetailScreen(
                place: p.toMap(),
                userName: AppHttp.session.userName ?? '',
                onRouteRequested: c.routeHandler,
              ),
      ),
    );
    if (mounted &&
        session == AppHttp.sessionRevision.value &&
        entry != null &&
        c.entries.contains(entry)) {
      var target = entry.reviewTarget;
      if (result == 'evaluate' && target == null && p.isExternal) {
        final local = await showDialog<Map<String, dynamic>>(
          context: context,
          barrierDismissible: false,
          builder: (_) => ExternalPlaceRegistration(
            place: p.toMap(),
            userName: AppHttp.session.userName ?? '',
          ),
        );
        if (!mounted ||
            session != AppHttp.sessionRevision.value ||
            !c.entries.contains(entry)) {
          return;
        }
        if (local != null) {
          final ticket = entry.capture();
          if (ticket != null) {
            await entry.reconcile(MapPlace.internal(local), ticket);
          }
          target = local;
        }
      }
      if (mounted &&
          session == AppHttp.sessionRevision.value &&
          target != null) {
        final value = target;
        if (result == 'evaluate') {
          await navigator.push(
            MaterialPageRoute<bool>(
              builder: (_) => ReviewEditorScreen(place: value),
            ),
          );
        } else if (result == 'reviews') {
          await navigator.push(
            MaterialPageRoute<void>(
              builder: (_) => PlaceReviewsScreen(place: value),
            ),
          );
        }
      }
    }
    if (mounted &&
        session == AppHttp.sessionRevision.value &&
        entry != null &&
        c.entries.contains(entry)) {
      await entry.select(entry.place ?? p);
    }
    if (mounted && focus?.context != null && focus!.canRequestFocus) {
      focus.requestFocus();
    }
  }

  Future<void> _criteria() async {
    final session = AppHttp.sessionRevision.value;
    final result = await showDialog<VisitCriteria>(
      context: context,
      builder: (_) => VisitCriteriaDialog(
        forComparison: true,
        initial: (
          VisitSource.values.firstWhere(
            (v) => v.name == c.criteriaSource,
            orElse: () => VisitSource.temporary,
          ),
          Set.of(c.criteria),
          Set.of(c.essential),
        ),
        search: Set.of(c.searchResources),
      ),
    );
    if (result != null && mounted && session == AppHttp.sessionRevision.value) {
      c.setVisitCriteria(result.$2, result.$3, result.$1.name);
    }
  }

  String _state(MapPlace p, String id) {
    if (c.entries.any((e) => identical(e.place, p) && e.unavailable)) {
      return 'load_error';
    }
    final resource = AccessibilityCatalog.find(id);
    if (resource == null) return 'unavailable';
    final categories = resource.data['categories'];
    if (categories is List &&
        categories.isNotEmpty &&
        p.category.isNotEmpty &&
        !categories.contains(p.category) &&
        !categories.contains(p.subcategory)) {
      return 'out_of_context';
    }
    return AccessibilityCompatibility.forPlace(p, [
      id,
    ], essential: c.essential).items.single.state.name;
  }

  String _label(BuildContext context, String state) => switch (state) {
    'load_error' => context.mapText(
      'Dados indisponíveis: falha ao carregar',
      'Data unavailable: loading failed',
    ),
    'present' => context.mapText('Presença relatada', 'Reported presence'),
    'barrier' => context.mapText('Ausência relatada', 'Reported absence'),
    'limited' => context.mapText('Limitado', 'Limited'),
    'divergent' => context.mapText('Divergente', 'Conflicting reports'),
    'notApplicable' => context.mapText('Não aplicável', 'Not applicable'),
    'out_of_context' => context.mapText(
      'Fora do contexto',
      'Outside category context',
    ),
    'unavailable' => context.mapText(
      'Indisponível no catálogo',
      'Unavailable in catalog',
    ),
    _ => context.mapText('A confirmar', 'To confirm'),
  };
  Widget _result(MapPlace p, String id, {required bool named}) {
    final state = _state(p, id);
    final colors = AppColors.of(context);
    final warning = ['barrier', 'limited', 'divergent'].contains(state);
    return Semantics(
      container: true,
      label: p.name,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (named)
                    Text(
                      p.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        state == 'present'
                            ? Icons.check_circle_outline
                            : warning
                            ? Icons.warning_amber_outlined
                            : Icons.help_outline,
                        size: 20,
                        color: state == 'present'
                            ? colors.success
                            : warning
                            ? colors.warning
                            : colors.muted,
                      ),
                      const SizedBox(width: 6),
                      Expanded(child: Text(_label(context, state))),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: context.mapText('Ver fontes', 'View sources'),
              icon: const Icon(Icons.info_outline, size: 20),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (dialog) => AlertDialog(
                  title: Text(
                    '${AccessibilityCatalog.find(id)?.name(context) ?? id} · ${p.name}',
                  ),
                  content: SingleChildScrollView(
                    child: FeatureProvenance(
                      information: p.accessibilityInformation[id] is Map
                          ? Map<String, dynamic>.from(
                              p.accessibilityInformation[id] as Map,
                            )
                          : const {},
                      compact: false,
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialog),
                      child: Text(context.mapText('Fechar', 'Close')),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(int index, MapPlace p) {
    final entry = c.entries[index];
    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              p.name.isEmpty
                  ? context.mapText('Local indisponível', 'Place unavailable')
                  : p.name,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (p.category.isNotEmpty) Text(p.categoryLabel),
            Text(
              p.origins
                  .map(
                    (source) => source == PlaceSource.acessoja
                        ? 'AcessoJá'
                        : 'OpenStreetMap',
                  )
                  .join(' · '),
            ),
            if (c.criteria.isNotEmpty)
              Text(
                context.mapText(
                  '${c.criteria.where((id) => _state(p, id) == 'present').length} de ${c.criteria.length} recursos escolhidos com presença relatada',
                  '${c.criteria.where((id) => _state(p, id) == 'present').length} of ${c.criteria.length} selected features with reported presence',
                ),
              ),
            if (p.address.isNotEmpty) Text(p.address),
            if (entry.loading) const LinearProgressIndicator(),
            if (entry.failed) ...[
              Text(
                entry.unavailable
                    ? context.mapText(
                        'Local removido ou associação indisponível. Remova ou tente atualizar.',
                        'Place removed or association unavailable. Remove or refresh it.',
                      )
                    : context.mapText(
                        'Falha ao atualizar. Dados anteriores podem estar desatualizados.',
                        'Refresh failed. Previous data may be outdated.',
                      ),
              ),
              TextButton(
                onPressed: entry.retry,
                child: Text(context.mapText('Tentar novamente', 'Try again')),
              ),
            ],
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: entry.unavailable ? null : () => _details(p),
                  child: Text(context.mapText('Ver ficha', 'View details')),
                ),
                if (!entry.unavailable)
                  FavoriteButton(
                    place: p.toMap(),
                    refreshOnMount: false,
                    onResolved: (local) async {
                      final ticket = entry.capture();
                      if (ticket != null) {
                        await entry.reconcile(MapPlace.internal(local), ticket);
                      }
                    },
                  ),
                TextButton.icon(
                  onPressed:
                      !entry.unavailable &&
                          p.hasCoordinates &&
                          c.routeHandler != null
                      ? () => dispatchRouteRequest(
                          context,
                          PlaceRouteRequest(p.toMap())
                              .through(RouteEntrySource.details),
                          c.routeHandler,
                        )
                      : null,
                  icon: const Icon(Icons.directions_outlined, size: 22),
                  label: Text(context.mapText('Rota', 'Route')),
                ),
                TextButton.icon(
                  onPressed: () => c.removeAt(index),
                  icon: const Icon(Icons.close, size: 22),
                  label: Text(context.mapText('Remover', 'Remove')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _practical(MapPlace p, dynamic origin) {
    final extra = p.data['additional_data'];
    final contact =
        p.data['telefone'] ??
        (extra is Map
            ? extra['phone'] ??
                  extra['contact:phone'] ??
                  extra['website'] ??
                  extra['contact:website'] ??
                  extra['email']
            : null);
    final distance = origin == null
        ? null
        : p.distanceMetersFrom(origin.latitude, origin.longitude);
    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(p.name, style: Theme.of(context).textTheme.titleMedium),
            if (p.category.isNotEmpty) Text(p.categoryLabel),
            if (p.address.isNotEmpty) Text(p.address),
            if (p.rating != null)
              Text(
                context.mapText(
                  'Nota: ${p.rating} · ${p.reviewCount} avaliações',
                  'Rating: ${p.rating} · ${p.reviewCount} reviews',
                ),
              ),
            if (p.reportedHours != null) Text(p.reportedHours!),
            if (contact != null && contact.toString().isNotEmpty)
              Text(contact.toString()),
            if (distance != null)
              Text(
                context.mapText(
                  '${distance.round()} m em linha reta',
                  '${distance.round()} m straight-line distance',
                ),
              ),
            if (p.category.isEmpty &&
                p.address.isEmpty &&
                p.rating == null &&
                p.reportedHours == null &&
                contact == null &&
                distance == null)
              Text(
                context.mapText(
                  'Informações não disponíveis.',
                  'Information unavailable.',
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final places = c.places;
      final origin = PositionScope.maybeOf(context)?.point;
      final ids = {
        ...c.essential,
        ...c.criteria,
        ...AccessibilityCatalog.ids,
      }.toList();
      final categories = AccessibilityCatalog.dimensions.keys.toList();
      final initial = c.essential
          .map(AccessibilityCatalog.find)
          .whereType<AccessibilityResource>()
          .firstOrNull
          ?.dimension;
      final dimension = categories.contains(c.dimension)
          ? c.dimension!
          : initial ?? categories.first;
      c.dimension = dimension;
      final activeResources = ids
          .where((id) => AccessibilityCatalog.find(id)?.dimension == dimension)
          .toList();
      final uncatalogued = ids
          .where((id) => AccessibilityCatalog.find(id) == null)
          .toList();
      final alerts = c.essential
          .where((id) => places.any((p) => _state(p, id) != 'present'))
          .toList();
      final hasDifferences = activeResources.any(
        (id) => places.map((p) => _state(p, id)).toSet().length > 1,
      );
      return Scaffold(
        appBar: AppBar(
          title: Text(
            context.mapText('Comparar estabelecimentos', 'Compare places'),
          ),
        ),
        body: LayoutBuilder(
          builder: (context, bounds) {
            final matrix =
                bounds.maxWidth >= 760 &&
                MediaQuery.textScalerOf(context).scale(14) <= 21;
            Widget columns(List<Widget> children) => matrix
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final child in children) Expanded(child: child),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  );
            Widget section(String title, List<String> resources) {
              final shown = resources
                  .where(
                    (id) =>
                        !c.differencesOnly ||
                        c.essential.contains(id) ||
                        places.map((p) => _state(p, id)).toSet().length > 1,
                  )
                  .toList();
              if (shown.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (matrix && places.isNotEmpty)
                    Row(
                      children: [
                        const Expanded(child: SizedBox()),
                        for (final p in places)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(
                                p.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  for (final id in shown)
                    if (!c.differencesOnly ||
                        c.essential.contains(id) ||
                        places.map((p) => _state(p, id)).toSet().length > 1)
                      Card(
                        elevation: 0,
                        child: matrix
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Icon(
                                            AccessibilityCategoryCarousel.icon(
                                              AccessibilityCatalog.find(id)
                                                      ?.dimension ??
                                                  '',
                                            ),
                                            size: 20,
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              AccessibilityCatalog.find(id)
                                                      ?.name(context) ??
                                                  id,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  for (final p in places)
                                    Expanded(
                                      child: _result(p, id, named: false),
                                    ),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.all(8),
                                    child: Row(
                                      children: [
                                        const Icon(
                                          Icons.accessibility_new_outlined,
                                          size: 22,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            AccessibilityCatalog.find(id)
                                                    ?.name(context) ??
                                                id,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  for (final p in places)
                                    _result(p, id, named: true),
                                ],
                              ),
                      ),
                ],
              );
            }

            return ListView(
              controller: _scroll,
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  context.mapText(
                    'Veja os recursos disponíveis em cada local.',
                    'See the features available at each place.',
                  ),
                ),
                if (c.notice != null)
                  Text(
                    context.mapText(
                      'Associação atualizada: registros comprovadamente associados ocupam uma única vaga.',
                      'Association updated: verified linked records use a single slot.',
                    ),
                  ),
                columns([
                  for (var i = 0; i < places.length; i++) _header(i, places[i]),
                ]),
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton.icon(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.add, size: 22),
                      label: Text(
                        context.mapText(
                          'Adicionar ou substituir local',
                          'Add or replace place',
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        c.clear();
                        Navigator.pop(context);
                      },
                      child: Text(
                        context.mapText(
                          'Encerrar comparação',
                          'End comparison',
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  context.mapText(
                    '${c.essential.length} recursos essenciais nesta comparação',
                    '${c.essential.length} essential features in this comparison',
                  ),
                ),
                if (c.essential.isNotEmpty)
                  Text(
                    c.essential
                        .map(
                          (id) =>
                              AccessibilityCatalog.find(id)?.name(context) ??
                              id,
                        )
                        .join(' · '),
                  ),
                TextButton(
                  onPressed: _criteria,
                  child: Text(
                    context.mapText('Escolher critérios', 'Choose criteria'),
                  ),
                ),
                if (c.criteria.isNotEmpty)
                  Text(
                    c.criteriaSource == 'search'
                        ? context.mapText(
                            'Critérios copiados da busca para esta comparação.',
                            'Criteria copied from search to this comparison.',
                          )
                        : c.criteriaSource == 'preferences'
                        ? context.mapText(
                            'Critérios: preferências do perfil, aplicadas nesta comparação.',
                            'Criteria: profile preferences applied to this comparison.',
                          )
                        : context.mapText(
                            'Critérios temporários: apenas nesta comparação.',
                            'Temporary criteria: only for this comparison.',
                          ),
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text(
                        context.mapText('Todos os recursos', 'All features'),
                      ),
                      selected: !c.differencesOnly,
                      onSelected: (_) => c.setDifferences(false),
                    ),
                    ChoiceChip(
                      label: Text(
                        context.mapText(
                          'Somente diferenças',
                          'Differences only',
                        ),
                      ),
                      selected: c.differencesOnly,
                      onSelected: (_) => c.setDifferences(true),
                    ),
                  ],
                ),
                if (places.length < 2)
                  Text(
                    context.mapText(
                      'Selecione pelo menos dois locais para comparar.',
                      'Select at least two places to compare.',
                    ),
                  ),
                if (places.length >= 2) ...[
                  if (alerts.isNotEmpty)
                    Semantics(
                      liveRegion: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            context.mapText(
                              'Atenção aos recursos essenciais',
                              'Check essential features',
                            ),
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          for (final id in alerts)
                            TextButton.icon(
                              key: ValueKey('comparison-essential-$id'),
                              style: TextButton.styleFrom(
                                alignment: AlignmentDirectional.centerStart,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                              ),
                              icon: const Icon(
                                Icons.warning_amber_outlined,
                                size: 20,
                              ),
                              onPressed: AccessibilityCatalog.find(id) == null
                                  ? null
                                  : () => c.selectDimension(
                                      AccessibilityCatalog.find(id)!.dimension,
                                    ),
                              label: Text(
                                '${AccessibilityCatalog.find(id)?.name(context) ?? id} · ${places.map((p) => _label(context, _state(p, id))).toSet().join(' / ')}',
                              ),
                            ),
                        ],
                      ),
                    ),
                  AccessibilityCategoryCarousel(
                    categories: categories,
                    selected: dimension,
                    keyPrefix: 'comparison-dimension',
                    onSelected: c.selectDimension,
                  ),
                  if (c.differencesOnly && !hasDifferences)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        context.mapText(
                          'Sem diferenças nesta categoria. Os alertas essenciais permanecem visíveis.',
                          'No differences in this category. Essential alerts remain visible.',
                        ),
                      ),
                    ),
                  if (activeResources.isEmpty)
                    Text(
                      context.mapText(
                        'Sem recursos nesta categoria.',
                        'No features in this category.',
                      ),
                    ),
                  section(
                    AccessibilityCatalog.dimensionLabel(context, dimension),
                    activeResources,
                  ),
                  if (uncatalogued.isNotEmpty)
                    section(
                      context.mapText(
                        'Indisponível no catálogo',
                        'Unavailable in catalog',
                      ),
                      uncatalogued,
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      context.mapText(
                        'Informações práticas',
                        'Practical information',
                      ),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  columns([for (final p in places) _practical(p, origin)]),
                ],
              ],
            );
          },
        ),
      );
    },
  );
}
