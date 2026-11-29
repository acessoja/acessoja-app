import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../app_theme.dart';
import '../l10n/map_strings.dart';
import '../models/map_place.dart';
import '../models/map_marker_layout.dart';
import '../models/place_category.dart';
import '../models/personal_list.dart';
import 'personal_list_presentation.dart';
import '../services/app_http.dart';
import '../services/card127_performance_probe.dart';
import '../services/personal_lists_service.dart';

class AdaptivePlaceLayer extends StatefulWidget {
  final List<MapPlace> places;
  final String? selectedId;
  final ValueChanged<MapPlace> onSelect;
  final EdgeInsets reservedInsets;
  final List<Rect> reservedRects;
  final ValueChanged<FocusNode>? onReturnFocusTarget;
  const AdaptivePlaceLayer({
    super.key,
    required this.places,
    this.selectedId,
    required this.onSelect,
    this.reservedInsets = EdgeInsets.zero,
    this.reservedRects = const [],
    this.onReturnFocusTarget,
  });
  @override
  State<AdaptivePlaceLayer> createState() => _AdaptivePlaceLayerState();
}

class _AdaptivePlaceLayerState extends State<AdaptivePlaceLayer> {
  final _focusNodes = <String, FocusNode>{};
  late MapPlaceViewportIndex _viewportIndex;
  Timer? _personalLoadTimer;
  List<MapPlace> _pendingPersonalPlaces = const [];
  int _listLoadGeneration = 0;
  int _layerLoadGeneration = 0;
  @override
  void initState() {
    super.initState();
    _viewportIndex = MapPlaceViewportIndex(widget.places);
    personalListsRevision.addListener(_personalChanged);
    _loadPersonalLists();
  }

  @override
  void didUpdateWidget(covariant AdaptivePlaceLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.places, widget.places)) {
      _viewportIndex = MapPlaceViewportIndex(widget.places);
    }
  }

  void _personalChanged() {
    if (mounted) {
      _listLoadGeneration++;
      _layerLoadGeneration++;
      final session = AppHttp.sessionRevision.value;
      if (_knownPersonalSession != null && _knownPersonalSession != session) {
        _personal = {};
      }
      _knownPersonalSession = session;
      _personalAttemptedIds.clear();
      _personalKey = '';
      if (!AppHttp.authenticated) {
        _lists = const [];
        _personalListId = null;
      }
      setState(() {});
      _loadPersonalLists();
    }
  }

  Future<void> _loadPersonalLists() async {
    final session = AppHttp.sessionRevision.value;
    final generation = ++_listLoadGeneration;
    if (!AppHttp.authenticated) {
      if (mounted) setState(() => _lists = const []);
      return;
    }
    try {
      final lists = await _personalService.lists(session: session);
      if (mounted &&
          generation == _listLoadGeneration &&
          session == AppHttp.sessionRevision.value) {
        setState(() => _lists = lists);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    personalListsRevision.removeListener(_personalChanged);
    _personalLoadTimer?.cancel();
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _select(PlaceMarkerLayout item) {
    final focus = _focusNodes[item.stableKey];
    if (focus != null) {
      widget.onReturnFocusTarget?.call(focus);
    }
    widget.onSelect(item.place);
  }

  final _measurements =
      <(String, TextStyle, TextScaler, TextDirection), Size>{};
  final _personalService = const PersonalListsService();
  Map<int, PersonalMarker> _personal = {};
  final _personalAttemptedIds = <int>{};
  List<PersonalList> _lists = const [];
  int? _personalListId;
  bool _personalVisible = true, _onlyPersonal = false;
  String _personalKey = '';
  int? _knownPersonalSession;

  Future<void> _loadPersonalLayer(List<MapPlace> places) async {
    if (!_personalVisible) {
      return;
    }
    if (!AppHttp.authenticated) {
      if (_personal.isNotEmpty || _personalKey.isNotEmpty) {
        _personal = {};
        _personalAttemptedIds.clear();
        _personalKey = '';
        if (mounted) setState(() {});
      }
      return;
    }
    final ids =
        places
            .where((place) => !place.isExternal && place.internalId != null)
            .map((place) => place.internalId!)
            .toSet()
            .toList()
          ..sort();
    final session = AppHttp.sessionRevision.value;
    final key = '$session:${personalListsRevision.value}:$_personalListId';
    if (key != _personalKey) {
      _personalKey = key;
      _personalAttemptedIds.clear();
    }
    final missing = ids
        .where((id) => !_personalAttemptedIds.contains(id))
        .toList(growable: false);
    if (missing.isEmpty) return;
    _personalAttemptedIds.addAll(missing);
    final generation = _layerLoadGeneration;
    final requestClock = Stopwatch()..start();
    try {
      final value = <int, PersonalMarker>{};
      for (var offset = 0; offset < missing.length; offset += 100) {
        final batch = missing.skip(offset).take(100);
        value.addAll(
          await _personalService.markerLayer(
            batch,
            session: session,
            listId: _personalListId,
          ),
        );
      }
      if (mounted &&
          generation == _layerLoadGeneration &&
          key == _personalKey &&
          session == AppHttp.sessionRevision.value) {
        setState(() {
          for (final id in missing) {
            _personal.remove(id);
          }
          _personal.addAll(value);
        });
        Card127PerformanceProbe.duration(
          'personal_marker_layer',
          requestClock,
          fields: {
            'requested_id_count': missing.length,
            'resolved_id_count': value.length,
            'batch_count': (missing.length / 100).ceil(),
          },
        );
      }
    } catch (_) {
      // Keep the last known private indicators; a later revision retries.
      Card127PerformanceProbe.duration(
        'personal_marker_layer',
        requestClock,
        fields: {'requested_id_count': missing.length, 'outcome': 'failed'},
      );
    }
  }

  void _schedulePersonalLayer(List<MapPlace> places) {
    if (!_personalVisible) {
      _personalLoadTimer?.cancel();
      _personalLoadTimer = null;
      return;
    }
    _pendingPersonalPlaces = places;
    _personalLoadTimer?.cancel();
    _personalLoadTimer = Timer(const Duration(milliseconds: 180), () {
      _personalLoadTimer = null;
      unawaited(_loadPersonalLayer(_pendingPersonalPlaces));
    });
  }

  Size _measure(String text, TextStyle style, BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final effective = DefaultTextStyle.of(context).style.merge(style);
    final key = (text, effective, scaler, direction);
    if (_measurements.length > 1024) {
      _measurements.clear();
    }
    return _measurements.putIfAbsent(key, () {
      final painter = TextPainter(
        text: TextSpan(text: text, style: effective),
        textDirection: direction,
        maxLines: 1,
        textScaler: scaler,
      );
      painter.layout(maxWidth: 200);
      final result = painter.size;
      painter.dispose();
      return result;
    });
  }

  @override
  Widget build(BuildContext context) {
    // The inherited camera updates this layer immediately during map gestures.
    final layoutClock = Stopwatch()..start();
    final camera = MapCamera.of(context);
    final colors = AppColors.of(context);
    final visiblePlaces = _viewportIndex.query(
      camera.visibleBounds,
      zoom: camera.zoom,
    );
    final places = _onlyPersonal
        ? visiblePlaces
              .where((place) => _personal.containsKey(place.internalId))
              .toList()
        : visiblePlaces;
    _schedulePersonalLayer(visiblePlaces);
    final style = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: colors.text,
    );
    final layouts = LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final insets = widget.reservedInsets;
        final controlOffset = _personalControlOffset(size, insets);
        final layouts = layoutPlaceMarkers(
          places: places,
          center: camera.center,
          zoom: camera.zoom,
          size: size,
          selectedId: widget.selectedId,
          personallySavedIds: _personalVisible
              ? places
                    .where((place) => _personal.containsKey(place.internalId))
                    .map((place) => place.id)
                    .toSet()
              : const <String>{},
          projectScreen: (point) {
            final projected = camera.latLngToScreenPoint(point);
            return Offset(projected.x, projected.y);
          },
          reserved: [
            ...widget.reservedRects,
            Rect.fromLTWH(controlOffset.dx, controlOffset.dy, 56, 56),
            if (insets.left > 0) Rect.fromLTWH(0, 0, insets.left, size.height),
            if (insets.top > 0) Rect.fromLTWH(0, 0, size.width, insets.top),
            if (insets.bottom > 0)
              Rect.fromLTWH(
                0,
                size.height - insets.bottom,
                size.width,
                insets.bottom,
              ),
            if (insets.right > 0)
              Rect.fromLTWH(
                size.width - insets.right,
                0,
                insets.right,
                size.height,
              ),
          ],
          measure: (name) => _measure(
            name.isEmpty ? context.mapText('Sem nome', 'Unnamed') : name,
            style,
            context,
          ),
        );
        Card127PerformanceProbe.duration(
          'map_marker_layout',
          layoutClock,
          fields: {
            'catalog_count': _viewportIndex.places.length,
            'viewport_candidate_count': visiblePlaces.length,
            'visual_candidate_count': places.length,
            'rendered_marker_count': layouts.length,
            'zoom': camera.zoom,
          },
        );
        final markers = Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _MarkerAnchorPainter(
                    layouts
                        .where((item) => item.hasVisualOffset)
                        .map(
                          (item) => (item.anchorScreenPoint, item.screenPoint),
                        )
                        .toList(growable: false),
                    colors.border,
                  ),
                ),
              ),
            ),
            Positioned(
              top: controlOffset.dy,
              left: controlOffset.dx,
              child: _personalControls(context),
            ),
            for (final item in layouts.where((item) => !item.occluded))
              Positioned(
                key: ValueKey('symbol-${item.stableKey}'),
                left:
                    item.anchorScreenPoint.dx +
                    item.visualOffset.dx -
                    item.markerSize.width / 2,
                top:
                    item.anchorScreenPoint.dy +
                    item.visualOffset.dy -
                    item.markerSize.height / 2,
                width: item.markerSize.width,
                height: item.markerSize.height,
                child: _button(context, item),
              ),
            for (final item in layouts)
              if (item.label != null)
                Positioned.fromRect(
                  key: ValueKey('label-${item.stableKey}'),
                  rect: item.label!.shift(
                    item.anchorScreenPoint - item.screenPoint,
                  ),
                  child: ExcludeSemantics(
                    child: ExcludeFocus(
                      child: Tooltip(
                        message: context.placeName(item.place),
                        excludeFromSemantics: true,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _select(item),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.surface,
                              border: Border.all(color: colors.primaryDark),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Center(
                              child: Text(
                                context.placeName(item.place),
                                style: style,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
          ],
        );
        // Coordinates come from this inherited camera for every camera tick;
        // never cache the resulting screen positions across builds.
        return markers;
      },
    );
    return layouts;
  }

  Offset _personalControlOffset(Size size, EdgeInsets insets) {
    const extent = 56.0, step = 64.0, edge = 12.0;
    final top =
        math.max(MediaQuery.paddingOf(context).top, insets.top).toDouble() +
        edge;
    for (
      var y = top;
      y + extent <= size.height - insets.bottom - edge;
      y += step
    ) {
      for (
        var x = math.max(edge, insets.left + edge).toDouble();
        x + extent <= size.width - insets.right - edge;
        x += step
      ) {
        final bounds = Rect.fromLTWH(x, y, extent, extent);
        if (!widget.reservedRects.any(
          (reserved) => reserved.overlaps(bounds),
        )) {
          return Offset(x, y);
        }
      }
    }
    return Offset(edge, top);
  }

  Widget _personalControls(BuildContext context) => Card(
    key: const ValueKey('map-personal-layers'),
    margin: EdgeInsets.zero,
    child: PopupMenuButton<String>(
      tooltip: 'Camada Meus lugares',
      icon: Icon(_personalVisible ? Icons.layers : Icons.layers_clear),
      onSelected: (value) {
        if (value == 'visibility') {
          setState(() {
            _personalVisible = !_personalVisible;
          });
        }
        if (value == 'only') setState(() => _onlyPersonal = !_onlyPersonal);
        if (value.startsWith('list:')) {
          setState(() {
            _personalListId = int.tryParse(value.substring(5));
            _personalKey = '';
          });
        }
        if (value == 'all') {
          setState(() {
            _personalListId = null;
            _personalKey = '';
          });
        }
        if (value == 'legend') _showLegend(context);
      },
      itemBuilder: (_) => [
        CheckedPopupMenuItem(
          value: 'visibility',
          checked: _personalVisible,
          child: const Text('Mostrar meus lugares'),
        ),
        CheckedPopupMenuItem(
          value: 'only',
          checked: _onlyPersonal,
          child: const Text('Somente meus lugares'),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'all', child: Text('Todas as listas')),
        ..._lists.map(
          (list) =>
              PopupMenuItem(value: 'list:${list.id}', child: Text(list.name)),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'legend', child: Text('Legenda da camada')),
      ],
    ),
  );

  void _showLegend(BuildContext context) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Legenda — Meus lugares'),
      content: const Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: Icon(Icons.flag),
            title: Text('Quero visitar'),
            contentPadding: EdgeInsets.zero,
          ),
          ListTile(
            leading: Icon(Icons.check_circle),
            title: Text('Já visitei'),
            contentPadding: EdgeInsets.zero,
          ),
          Text('A presença no mapa é pessoal e não comprova acessibilidade.'),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fechar'),
        ),
      ],
    ),
  );

  Widget _button(BuildContext context, PlaceMarkerLayout item) {
    final colors = AppColors.of(context);
    final selected = item.containsSelection(widget.selectedId);
    final personal = _personalVisible ? _personal[item.place.internalId] : null;
    final recognized = item.place.hasCommunityRecognition;
    final highlight = item.place.hasCommunityHighlight;
    final visual = categoryVisual(item.place.category);
    final personalIcon = personalMarkerIcon(personal?.icon);
    final personalColor = personalMarkerColor(
      personal?.color,
      fallback: colors.primary,
    );
    final visualSpec = item.visualSpec;
    final overview = visualSpec.level == MapMarkerVisualLevel.overview;
    final diameter = visualSpec.diameter;
    final visitLabel = personal?.status == PersonalVisitStatus.want
        ? 'Quero visitar'
        : personal?.status == PersonalVisitStatus.visited
        ? 'Já visitei'
        : null;
    final hasPersonalState =
        personal?.lists.isNotEmpty == true || visitLabel != null;
    final label =
        '${context.placeName(item.place)}. ${context.placeCategory(item.place)}. ${item.place.sourceLabel}. '
        '${recognized ? context.mapText('Reconhecimento comunitário de acessibilidade. ', 'Community accessibility recognition. ') : ''}'
        '${highlight ? context.mapText('Destaque superior da comunidade. ', 'Community highlight. ') : ''}'
        '${personal?.lists.isNotEmpty == true ? 'Listas: ${personal!.lists.join(', ')}. ' : ''}'
        '${visitLabel == null ? '' : '$visitLabel. '}'
        '${selected ? context.mapText('Selecionado. O realce azul não altera a classificação de acessibilidade. ', 'Selected. The blue highlight does not change the accessibility classification. ') : ''}'
        '${context.mapText('Abrir local', 'Open place')}';
    return MergeSemantics(
      child: Semantics(
        label: label,
        selected: selected,
        child: Tooltip(
          message: label,
          excludeFromSemantics: true,
          child: TextButton(
            key: ValueKey(item.stableKey),
            focusNode: _focusNodes.putIfAbsent(
              item.stableKey,
              () => FocusNode(),
            ),
            onPressed: () => _select(item),
            style: ButtonStyle(
              padding: const WidgetStatePropertyAll(EdgeInsets.zero),
              minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
              backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
              foregroundColor: WidgetStatePropertyAll(colors.primaryDark),
              shape: const WidgetStatePropertyAll(CircleBorder()),
              side: const WidgetStatePropertyAll(BorderSide.none),
            ),
            child: ExcludeSemantics(
              child: SizedBox.expand(
                child: Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    if (!overview && highlight)
                      Container(
                        width: diameter + 8,
                        height: diameter + 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0xFFD4A017),
                            width: 2,
                          ),
                        ),
                      ),
                    if (!overview && selected)
                      Container(
                        width: diameter + 8,
                        height: diameter + 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.primarySoft.withValues(alpha: .45),
                          border: Border.all(color: colors.primary, width: 2.5),
                          boxShadow: [
                            BoxShadow(
                              color: colors.primary.withValues(alpha: .22),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                      ),
                    if (overview)
                      Container(
                        key: ValueKey('marker-symbol-${item.stableKey}'),
                        width: diameter,
                        height: diameter,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: selected
                              ? colors.primary
                              : hasPersonalState
                              ? personalColor
                              : visual.color,
                          border: Border.all(color: colors.surface, width: .75),
                        ),
                      ),
                    if (!overview &&
                        visualSpec.level == MapMarkerVisualLevel.intermediate)
                      Container(
                        key: ValueKey('marker-symbol-${item.stableKey}'),
                        width: diameter,
                        height: diameter,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: selected ? colors.primary : colors.surface,
                          border: Border.all(
                            color: highlight
                                ? const Color(0xFFD4A017)
                                : visual.color,
                            width: highlight ? 1.5 : 1,
                          ),
                        ),
                        child: Icon(
                          visual.icon,
                          color: selected ? colors.onPrimary : visual.color,
                          size: visualSpec.iconSize,
                        ),
                      ),
                    if (visualSpec.level == MapMarkerVisualLevel.detailed)
                      Container(
                        key: ValueKey('marker-symbol-${item.stableKey}'),
                        width: diameter,
                        height: diameter,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: selected ? colors.primary : colors.surface,
                          boxShadow: selected || highlight
                              ? null
                              : [
                                  BoxShadow(
                                    color: colors.shadow.withValues(alpha: .35),
                                    blurRadius: 3,
                                    offset: const Offset(0, 1),
                                  ),
                                ],
                          border: highlight
                              ? Border.all(
                                  color: const Color(0xFFD4A017),
                                  width: 1.5,
                                )
                              : null,
                        ),
                        child: Icon(
                          visual.icon,
                          color: selected ? colors.onPrimary : visual.color,
                          size: visualSpec.iconSize,
                        ),
                      ),
                    if (recognized && !overview)
                      Positioned(
                        right: 0,
                        top: 0,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.success,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: colors.surface,
                              width: 1.5,
                            ),
                          ),
                          child: Icon(
                            Icons.accessible_forward,
                            size: 14,
                            color: colors.onPrimary,
                          ),
                        ),
                      ),
                    if (visitLabel != null && !overview)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Icon(
                          personal!.status == PersonalVisitStatus.visited
                              ? Icons.check_circle
                              : Icons.flag,
                          size: 13,
                          color: colors.text,
                        ),
                      ),
                    if (personal?.lists.isNotEmpty == true && !overview)
                      if (visualSpec.level == MapMarkerVisualLevel.intermediate)
                        Center(
                          child: Icon(
                            personalIcon,
                            size: 8,
                            color: personalColor,
                          ),
                        )
                      else
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.surface,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: colors.surface,
                                width: 1,
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(1),
                              child: Icon(
                                personalIcon,
                                size: 13,
                                color: personalColor,
                              ),
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MarkerAnchorPainter extends CustomPainter {
  const _MarkerAnchorPainter(this.lines, this.color);

  final List<(Offset, Offset)> lines;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = color.withValues(alpha: .72)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    final anchorPaint = Paint()
      ..color = color.withValues(alpha: .72)
      ..style = PaintingStyle.fill;
    for (final (anchor, marker) in lines) {
      canvas.drawLine(anchor, marker, linePaint);
      canvas.drawCircle(anchor, 2.5, anchorPaint);
    }
  }

  @override
  bool shouldRepaint(_MarkerAnchorPainter oldDelegate) =>
      oldDelegate.lines != lines || oldDelegate.color != color;
}
