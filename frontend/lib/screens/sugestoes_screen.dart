import '../widgets/comparison_selection.dart';
import '../models/map_place.dart';
import '../widgets/favorite_button.dart';

import '../widgets/visit_compatibility_details.dart';
import '../models/accessibility_compatibility.dart';

import 'package:latlong2/latlong.dart';

import '../models/discovery_filters.dart';
import 'explorar_screen.dart';
import '../models/place_category.dart';
import '../models/place_distance.dart';
import '../l10n/map_strings.dart';
import '../services/current_position.dart';
import '../reading_presentation.dart';
import '../widgets/place_media.dart';
import '../widgets/load_error.dart';
import '../widgets/safe_state.dart';
import '../l10n/strings.dart';

import 'package:flutter/material.dart';

import '../services/app_http.dart';
import '../services/accessibility_preferences_service.dart';
import '../services/places_service.dart';
import '../services/recommendation_engine.dart';
import '../models/discovery_query.dart';

import '../app_theme.dart';

import 'place_detail_screen.dart';
import '../navigation.dart';
import '../services/card127_performance_probe.dart';

class SugestoesScreen extends StatefulWidget {
  final String userName;
  final String unidadeDistancia;
  final bool allowSuggestions;
  final RouteRequestHandler? onRouteRequested;
  final Future<void> Function(Map<String, dynamic>)? onMapRequested;
  final Future<void> Function()? onRefreshLocation;

  const SugestoesScreen({
    super.key,
    required this.userName,
    this.unidadeDistancia = 'KM',
    this.allowSuggestions = true,
    this.onRouteRequested,
    this.onMapRequested,
    this.onRefreshLocation,
  });

  @override
  State<SugestoesScreen> createState() => _SugestoesScreenState();
}

class _SugestoesScreenState extends SafeState<SugestoesScreen> {
  List<dynamic> _allLocales = [];
  Set<String> _preferences = {};
  bool _isLoading = true;
  bool _loadFailed = false;
  int _generation = 0;
  String? _category;
  Widget _categoryCarousel() {
    final colors = AppColors.of(context);
    final options = <String?>[null, ...placeCategoryVisuals.keys];
    final labelStyle = Theme.of(context).textTheme.labelLarge!
        .copyWith(height: context.readingHeight(1.2));
    String label(String? id) {
      final visual = placeCategoryVisuals[id];
      return visual == null
          ? context.mapText('Todos', 'All')
          : context.mapText(visual.portuguese, visual.english);
    }

    var labelHeight = 0.0;
    for (final id in options) {
      final painter = TextPainter(
        text: TextSpan(text: label(id), style: labelStyle),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: 118);
      if (painter.height > labelHeight) labelHeight = painter.height;
      painter.dispose();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.category_outlined, color: colors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                context.mapText('Explore por categoria', 'Explore by category'),
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            IconButton(
              onPressed: _changeRegion,
              tooltip: context.mapText('Alterar região', 'Change region'),
              icon: const Icon(Icons.location_on_outlined),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: labelHeight + 64,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: options.length,
            separatorBuilder: (_, index) => const SizedBox(width: 10),
            itemBuilder: (_, index) {
              final id = options[index],
                  visual = placeCategoryVisuals[options[index]];
              final selected = _category == id;
              return Semantics(
                selected: selected,
                button: true,
                child: SizedBox(
                  width: 150,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      backgroundColor: selected
                          ? colors.primarySoft
                          : colors.surface,
                      side: BorderSide(
                        color: selected ? colors.primary : colors.border,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                    onPressed: () => _selectCategory(id),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(visual?.icon ?? Icons.apps),
                        const SizedBox(height: 8),
                        Text(
                          label(id),
                          style: labelStyle,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  String _region = '';
  void _selectCategory(String? value) {
    setState(() {
      _category = value;
      _allLocales = [];
      _sectionPlaces.clear();
    });
    _loadData();
  }

  final Map<String, List<MapPlace>> _sectionPlaces = {};
  final Set<String> _sectionLoading = {}, _sectionErrors = {};
  final Set<String> _sectionStale = {};
  final Map<String, int> _sectionTickets = {};
  String? _positionIdentity;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final point = PositionScope.maybeOf(context)?.point;
    final identity = '${point?.latitude}:${point?.longitude}';
    final changed = _positionIdentity != null && identity != _positionIdentity;
    _positionIdentity = identity;
    if (changed) {
      _sectionPlaces.remove('proximity');
      _loadSection('proximity');
    }
  }

  Future<void> _loadSection(String ordering) async {
    final ticket = (_sectionTickets[ordering] ?? 0) + 1;
    _sectionTickets[ordering] = ticket;
    final account = AppHttp.sessionRevision.value;
    final query = _query(ordering: ordering);
    bool current() =>
        mounted &&
        account == AppHttp.sessionRevision.value &&
        _sectionTickets[ordering] == ticket &&
        query.identity == _query(ordering: ordering).identity;
    if (!widget.allowSuggestions ||
        (ordering == 'proximity' && query.origin == null)) {
      setState(() {
        _sectionPlaces[ordering] = [];
        _sectionLoading.remove(ordering);
        _sectionErrors.remove(ordering);
      });
      return;
    }
    setState(() {
      _sectionLoading.add(ordering);
      _sectionErrors.remove(ordering);
    });
    try {
      final page = await const PlacesService().fetchDiscoveryPage(query: query);
      if (!current()) return;
      setState(() {
        _sectionPlaces[ordering] = page.places;
        if (!page.available) {
          _sectionStale.add(ordering);
        } else {
          _sectionStale.remove(ordering);
        }
      });
    } catch (_) {
      if (current()) setState(() => _sectionErrors.add(ordering));
    } finally {
      if (current()) setState(() => _sectionLoading.remove(ordering));
    }
  }

  Widget _discoverySection(String ordering, String title, IconData icon) {
    final places = (_sectionPlaces[ordering] ?? [])
        .where((p) => ordering != 'rating' || p.hasCommunityReviews)
        .take(3)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSectionHeader(icon: icon, title: title),
        if (ordering != 'proximity')
          TextButton(
            onPressed: () => _explore(ordering: ordering),
            child: Text(context.mapText('Ver todos', 'View all')),
          ),
        if (_sectionLoading.contains(ordering)) const LinearProgressIndicator(),
        if (_sectionErrors.contains(ordering))
          LoadError(onRetry: () => _loadSection(ordering)),
        if (_sectionStale.contains(ordering))
          Text(
            context.mapText(
              'Serviço indisponível; tente atualizar esta seção.',
              'Service unavailable; try refreshing this section.',
            ),
          ),
        if (ordering == 'proximity' &&
            PositionScope.maybeOf(context)?.point == null)
          TextButton(
            onPressed: widget.onRefreshLocation,
            child: Text(
              context.mapText(
                'Localização indisponível • atualizar',
                'Location unavailable • refresh',
              ),
            ),
          )
        else if (places.isEmpty &&
            !_sectionLoading.contains(ordering) &&
            !_sectionErrors.contains(ordering))
          Text(
            context.mapText(
              'Nenhum resultado neste contexto.',
              'No results in this context.',
            ),
          ),
        for (final place in places) ...[
          if (ordering == 'proximity') Text(placeDistanceLabel(context, place)),
          _buildRecommendationCard(place.toMap()),
        ],
      ],
    );
  }

  bool _preferencesFailed = false;
  Widget _compactCompatibility(dynamic value) {
    final place = value['source'] == 'openstreetmap'
        ? MapPlace.external(Map<String, dynamic>.from(value))
        : MapPlace.internal(Map<String, dynamic>.from(value));
    final ids = _preferences.isEmpty
        ? place.accessibilityFeatures.map((f) => f.key)
        : _preferences;
    final result = AccessibilityCompatibility.forPlace(place, ids);
    return Column(
      children: [
        for (final item in result.items)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              accessibilityIcon(item.id),
              color: AppColors.of(context).primary,
            ),
            title: Text(context.featureLabel(item.id)),
            subtitle: Text(context.featureValue(place.accessibility(item.id))),
          ),
      ],
    );
  }

  DiscoveryQuery _query({String ordering = 'rating'}) => DiscoveryQuery(
    unified: true,
    ordering: ordering,
    search: _region,
    origin: PositionScope.read(context)?.point,
    filters: DiscoveryFilters(
      categories: _category == null ? [] : [_category!],
    ),
  );

  Future<void> _explore({String ordering = 'rating'}) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ExplorarScreen(
          userName: widget.userName,
          currentLocation:
              PositionScope.read(context)?.point ?? const LatLng(0, 0),
          hasCurrentLocation: PositionScope.read(context)?.point != null,
          initialQuery: _query(ordering: ordering),
          onRouteRequested: widget.onRouteRequested,
        ),
      ),
    );
    if (mounted && result != null) Navigator.pop(context, result);
  }

  Future<void> _changeRegion() async {
    final controller = TextEditingController(text: _region);
    final selected = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(context.mapText('Região ou endereço', 'Region or address')),
        content: TextField(
          controller: controller,
          autofocus: true,
          onSubmitted: (value) => Navigator.pop(dialog, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(context.l10n.back),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, controller.text),
            child: Text(context.mapText('Aplicar', 'Apply')),
          ),
        ],
      ),
    );
    if (!mounted || selected == null) return;
    setState(() {
      _region = selected.trim();
      _allLocales = [];
      _sectionPlaces.clear();
    });
    await _loadData();
  }

  void _sessionChanged() {
    _generation++;
    setState(() {
      _preferences = {};
      _allLocales = [];
      _sectionPlaces.clear();
      _sectionTickets.clear();
    });
    _loadData();
  }

  @override
  void dispose() {
    _generation++;
    AppHttp.sessionRevision.removeListener(_sessionChanged);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    AppHttp.sessionRevision.addListener(_sessionChanged);
    Card127PerformanceProbe.mark(
      'suggestions_screen_enter',
      fields: {'authenticated': AppHttp.authenticated},
    );
    _loadData();
  }

  Future<void> _loadData() async {
    final generation = ++_generation;
    final session = AppHttp.sessionRevision.value;
    bool current() =>
        mounted &&
        generation == _generation &&
        session == AppHttp.sessionRevision.value;
    Card127PerformanceProbe.mark('suggestions_load_start');
    _loadSection('proximity');
    setState(() {
      _isLoading = true;
      _loadFailed = false;
      _sectionLoading.add('rating');
      _sectionErrors.remove('rating');
    });
    final discovery = () async {
      try {
        final page = widget.allowSuggestions
            ? await const PlacesService().fetchDiscoveryPage(query: _query())
            : const DiscoveryPage([], null, 0);
        if (!current()) return;
        setState(() {
          _allLocales = page.places.map((p) => p.toMap()).toList();
          _sectionPlaces['rating'] = page.places;
          _isLoading = false;
        });
        Card127PerformanceProbe.mark(
          'suggestions_discovery_ready',
          fields: {'result_count': page.places.length},
        );
      } catch (_) {
        if (current()) {
          setState(() {
            _isLoading = false;
            _loadFailed = true;
            _sectionErrors.add('rating');
          });
        }
      } finally {
        if (current()) setState(() => _sectionLoading.remove('rating'));
      }
    }();
    final preferences = () async {
      if (!AppHttp.authenticated || !widget.allowSuggestions) return;
      try {
        final loaded = await const AccessibilityPreferencesService().load();
        if (current()) {
          setState(() {
            _preferences = loaded.resources;
            _preferencesFailed = false;
          });
        }
      } catch (_) {
        if (current()) {
          setState(() {
            _preferences = {};
            _preferencesFailed = true;
          });
        }
      }
    }();
    await Future.wait([discovery, preferences]);
    if (current()) {
      Card127PerformanceProbe.mark(
        'suggestions_data_ready',
        fields: {'local_count': _allLocales.length},
      );
    }
  }

  // Only explicit preferences influence ranking; visits never infer needs.
  List<dynamic> get recommendedPlaces {
    if (!widget.allowSuggestions || _allLocales.isEmpty) {
      Card127PerformanceProbe.mark(
        'ranking_empty',
        fields: {
          'candidate_count': _allLocales.length,
          'suggestions_allowed': widget.allowSuggestions,
          'outcome': _allLocales.isEmpty
              ? 'no_candidates'
              : 'suggestions_disabled',
        },
      );
      return [];
    }
    final rankingClock = Stopwatch()..start();
    Card127PerformanceProbe.mark(
      'ranking_start',
      fields: {
        'candidate_count': _allLocales.length,
        'preference_count': _preferences.length,
      },
    );
    final ranked = const RecommendationEngine().rank(
      _allLocales
          .map(
            (value) => value['source'] == 'openstreetmap'
                ? MapPlace.external(Map<String, dynamic>.from(value))
                : MapPlace.internal(Map<String, dynamic>.from(value)),
          )
          .where((place) => _category == null || place.category == _category),
      preferences: _preferences,
    );
    final recommendations = ranked
        .take(3)
        .map(
          (item) => {
            ...item.place.toMap(),
            '_recommendation_reasons': const RecommendationEngine().reasons(
              item,
              english: Localizations.localeOf(context).languageCode == 'en',
            ),
          },
        )
        .toList(growable: false);
    Card127PerformanceProbe.duration(
      'ranking_end',
      rankingClock,
      fields: {
        'recommendation_count': recommendations.length,
        'outcome': recommendations.isEmpty ? 'empty' : 'success',
      },
    );
    return recommendations;
  }

  String getLocalDisplayName(String name) {
    if (name == 'UniEVANGÉLICA') {
      return 'UniEVANGÉLICA - Universidade Evangélica de Goiás';
    } else if (name == 'Brasil Park Shopping') {
      return 'BRASIL PARK SHOPPING - Anápolis';
    } else if (name == 'Correios - Anápolis') {
      return 'CORREIOS - Anápolis';
    }

    return name;
  }

  Widget _buildBackButton() {
    final colors = AppColors.of(context);

    return Semantics(
      button: true,
      label: context.l10n.back,
      child: InkWell(
        onTap: () => Navigator.pop(context),
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: colors.primarySoft,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            Icons.arrow_back_rounded,
            color: colors.primaryDark,
            size: 21,
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader({
    required IconData icon,
    required String title,
    Color? iconColor,
  }) {
    final colors = AppColors.of(context);
    final resolvedIconColor = iconColor ?? colors.primaryDark;
    final isWarning = iconColor == Colors.amber;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: isWarning ? colors.warningSoft : colors.primarySoft,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: resolvedIconColor, size: 20),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color: colors.text,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openPlace(dynamic place) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => PlaceDetailScreen(
          place: place,
          userName: widget.userName,
          onRouteRequested: widget.onRouteRequested,
        ),
      ),
    );
    if (!mounted) return;

    if (result != null) {
      Navigator.pop(context, result);
    } else {
      _loadData();
    }
  }

  Widget _buildRecommendationAction({
    required IconData icon,
    required String label,
    required String semanticsLabel,
    required VoidCallback onPressed,
    bool primary = true,
    bool benchmarkFirstRouteAction = false,
  }) {
    final colors = AppColors.of(context);

    Widget action = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: ElevatedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 17),
        label: Text(
          label,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: primary ? colors.primary : colors.primarySoft,
          foregroundColor: primary ? colors.onPrimary : colors.primaryDark,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: primary ? BorderSide.none : BorderSide(color: colors.border),
          ),
        ),
      ),
    );
    if (benchmarkFirstRouteAction) {
      action = _Card127VisibleProbe(
        event: 'first_route_action_enabled',
        enabled: true,
        child: action,
      );
    }

    return Expanded(
      child: Semantics(button: true, label: semanticsLabel, child: action),
    );
  }

  Widget _buildRecommendationCard(
    dynamic place, {
    bool benchmarkFirst = false,
  }) {
    final colors = AppColors.of(context);

    final name = (place['nome'] ?? '').toString();
    final displayName = getLocalDisplayName(name);
    final address = (place['endereco'] ?? '').toString();

    final card = Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.border),
        boxShadow: [
          BoxShadow(
            color: colors.shadow,
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InformativePlaceImage(
                placeholderIcon:
                    placeCategoryVisuals[place['categoria']]?.icon ??
                    Icons.business_outlined,
                path: place['imagem'],
                name: displayName,
                width: 92,
                height: 92,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayName,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 14,
                        height: context.readingHeight(1.2),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      (place['categoria_label'] ?? place['categoria'] ?? '')
                          .toString(),
                    ),
                    if (address.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        address,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.muted,
                          fontSize: 11,
                          height: context.readingHeight(1.25),
                        ),
                      ),
                    ],
                    const SizedBox(height: 7),
                    if (place['_recommendation_reasons'] is List)
                      ...((place['_recommendation_reasons'] as List)
                          .whereType<String>()
                          .map(
                            (reason) => Padding(
                              padding: const EdgeInsets.only(top: 5),
                              child: Text(
                                reason,
                                style: TextStyle(
                                  color: colors.muted,
                                  fontSize: 11,
                                  height: context.readingHeight(1.25),
                                ),
                              ),
                            ),
                          )),
                    const SizedBox(height: 7),
                    ReportedPlaceRating(
                      rating: place['media_estrelas'],
                      count: place['quantidade_avaliacoes'],
                      starSize: 15,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          CompareButton(place: Map<String, dynamic>.from(place)),
          FavoriteButton(
            place: Map<String, dynamic>.from(place),
            refreshOnMount: false,
          ),
          TextButton.icon(
            icon: const Icon(Icons.map_outlined),
            label: Text(context.mapText('Ver no mapa', 'View on map')),
            onPressed:
                routePlace(place) == null || widget.onMapRequested == null
                ? null
                : () async {
                    final clock = Stopwatch()..start();
                    Card127PerformanceProbe.mark('suggestions_map_open');
                    await widget.onMapRequested?.call(
                      Map<String, dynamic>.from(place),
                    );
                    Card127PerformanceProbe.duration(
                      'suggestions_map_return',
                      clock,
                    );
                  },
          ),
          TextButton.icon(
            icon: const Icon(Icons.info_outline),
            label: Text(
              context.mapText('Por que esta sugestão?', 'Why this suggestion?'),
            ),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (sheet) => SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        displayName,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(
                        context.mapText(
                          'Por que esta sugestão?',
                          'Why this suggestion?',
                        ),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      _compactCompatibility(place),
                      ExpansionTile(
                        title: Text(
                          context.mapText('Ver fontes', 'View sources'),
                        ),
                        children: [
                          for (final reason
                              in (place['_recommendation_reasons'] as List? ??
                                  []))
                            Text(reason.toString()),
                          VisitCompatibilityDetails(
                            place: place['source'] == 'openstreetmap'
                                ? MapPlace.external(
                                    Map<String, dynamic>.from(place),
                                  )
                                : MapPlace.internal(
                                    Map<String, dynamic>.from(place),
                                  ),
                            result: AccessibilityCompatibility.forPlace(
                              place['source'] == 'openstreetmap'
                                  ? MapPlace.external(
                                      Map<String, dynamic>.from(place),
                                    )
                                  : MapPlace.internal(
                                      Map<String, dynamic>.from(place),
                                    ),
                              _preferences,
                            ),
                            source: null,
                          ),
                        ],
                      ),
                      Text(
                        context.mapText(
                          'Presença relatada não é certificação de acessibilidade. Confirme as condições na ficha.',
                          'Reported presence is not accessibility certification. Check conditions in the details.',
                        ),
                      ),
                      FilledButton(
                        onPressed: () {
                          Navigator.pop(sheet);
                          _openPlace(place);
                        },
                        child: Text(context.l10n.details),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              _buildRecommendationAction(
                icon: Icons.directions_rounded,
                label: context.l10n.route,
                semanticsLabel: context.l10n.routeTo(displayName),
                benchmarkFirstRouteAction: benchmarkFirst,
                onPressed: () {
                  if (widget.onRouteRequested == null) {
                    Navigator.pop(context, place);
                  } else if (routePlace(place) != null) {
                    dispatchRouteRequest(
                      context,
                      PlaceRouteRequest(place)
                          .through(RouteEntrySource.suggestions),
                      widget.onRouteRequested,
                    );
                  }
                },
              ),
              const SizedBox(width: 8),
              _buildRecommendationAction(
                icon: Icons.chat_bubble_outline_rounded,
                label: context.l10n.details,
                semanticsLabel: context.l10n.detailsOf(displayName),
                primary: false,
                onPressed: () async {
                  final result = await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => PlaceDetailScreen(
                        place: place,
                        userName: widget.userName,
                        onRouteRequested: widget.onRouteRequested,
                      ),
                    ),
                  );
                  if (!mounted) return;
                  if (result != null) {
                    Navigator.pop(context, result);
                  } else {
                    _loadData();
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
    return benchmarkFirst
        ? _Card127VisibleProbe(
            event: 'first_recommendation_card_visible',
            enabled: true,
            child: card,
          )
        : card;
  }

  Widget _buildRecommendationsSection(List<dynamic> recommended) {
    final colors = AppColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSectionHeader(
          icon: Icons.tips_and_updates_rounded,
          title: context.mapText('Para você', 'For you'),
          iconColor: Colors.amber,
        ),
        if (recommended.isEmpty)
          _Card127VisibleProbe(
            event: 'suggestions_empty_state_visible',
            enabled: !_isLoading && !_loadFailed,
            child: Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.lightbulb_outline_rounded,
                    color: colors.muted,
                    size: 30,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    widget.allowSuggestions
                        ? context.l10n.noRecommendations
                        : context.l10n.suggestionsDisabled,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: colors.muted,
                      fontSize: 13,
                      height: context.readingHeight(1.4),
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          ...recommended.asMap().entries.map(
            (entry) => _buildRecommendationCard(
              entry.value,
              benchmarkFirst: entry.key == 0,
            ),
          ),
      ],
    );
  }

  Widget _buildLoadingState() {
    final colors = AppColors.of(context);

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(
            valueColor: AlwaysStoppedAnimation<Color>(colors.primary),
          ),
          const SizedBox(height: 14),
          Text(
            context.l10n.loadingSuggestions,
            style: TextStyle(
              color: colors.muted,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    PositionScope.maybeOf(context);
    final colors = AppColors.of(context);

    final recommended = recommendedPlaces;

    return Scaffold(
      backgroundColor: colors.pageBackground,
      appBar: AppBar(
        backgroundColor: colors.pageBackground,
        elevation: 0,
        automaticallyImplyLeading: false,
        toolbarHeight:
            (MediaQuery.textScalerOf(context).scale(19) *
                        (Theme.of(context).appBarTheme.titleTextStyle?.height ??
                            1.2) +
                    16)
                .clamp(70.0, double.infinity),
        leadingWidth: 72,
        leading: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Center(child: _buildBackButton()),
        ),
        titleSpacing: 12,
        title: Text(
          context.l10n.suggestions,
          style: TextStyle(
            color: colors.text,
            fontSize: 19,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontalPadding = constraints.maxWidth < 360 ? 16.0 : 24.0;

            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    horizontalPadding,
                    8,
                    horizontalPadding,
                    24,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_loadFailed) LoadError(onRetry: _loadData),
                      if (_isLoading) _buildLoadingState(),
                      if (_preferencesFailed)
                        Text(
                          context.mapText(
                            'Preferências indisponíveis; sugestões gerais.',
                            'Preferences unavailable; general suggestions.',
                          ),
                        ),
                      _categoryCarousel(),
                      _buildRecommendationsSection(recommended),
                      const SizedBox(height: 28),
                      _discoverySection(
                        'proximity',
                        context.mapText('Perto de você', 'Near you'),
                        Icons.near_me_outlined,
                      ),
                      const SizedBox(height: 28),
                      _discoverySection(
                        'rating',
                        context.mapText(
                          'Mais avaliados pela comunidade',
                          'Community rated',
                        ),
                        Icons.star_outline,
                      ),
                      const SizedBox(height: 28),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Card127VisibleProbe extends StatefulWidget {
  const _Card127VisibleProbe({
    required this.event,
    required this.enabled,
    required this.child,
  });

  final String event;
  final bool enabled;
  final Widget child;

  @override
  State<_Card127VisibleProbe> createState() => _Card127VisibleProbeState();
}

class _Card127VisibleProbeState extends State<_Card127VisibleProbe> {
  bool _recorded = false;

  @override
  void initState() {
    super.initState();
    _scheduleVisibilityCheck();
  }

  void _scheduleVisibilityCheck() {
    if (!Card127PerformanceProbe.enabled || !widget.enabled || _recorded) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _recorded) return;
      final renderObject = context.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.hasSize) return;
      final origin = renderObject.localToGlobal(Offset.zero);
      final bounds = origin & renderObject.size;
      final viewport = Offset.zero & MediaQuery.sizeOf(context);
      if (!bounds.overlaps(viewport)) return;
      _recorded = true;
      Card127PerformanceProbe.mark(
        widget.event,
        fields: {
          'enabled': widget.enabled,
          'visible_width': bounds.intersect(viewport).width,
          'visible_height': bounds.intersect(viewport).height,
        },
      );
    });
  }

  @override
  void didUpdateWidget(covariant _Card127VisibleProbe oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) _scheduleVisibilityCheck();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
