import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart' show LatLngBounds;
import 'package:latlong2/latlong.dart';

import 'map_place.dart';

/// Three lightweight marker styles selected from the current map zoom.
enum MapMarkerVisualLevel { overview, intermediate, detailed }

class MapMarkerVisualSpec {
  const MapMarkerVisualSpec({
    required this.level,
    required this.diameter,
    required this.iconSize,
    required this.minimumSpacing,
  });

  final MapMarkerVisualLevel level;
  final double diameter;
  final double iconSize;
  final double minimumSpacing;

  static const overview = MapMarkerVisualSpec(
    level: MapMarkerVisualLevel.overview,
    diameter: 16,
    iconSize: 0,
    minimumSpacing: 48,
  );
  static const intermediate = MapMarkerVisualSpec(
    level: MapMarkerVisualLevel.intermediate,
    diameter: 28,
    iconSize: 16,
    minimumSpacing: 52,
  );
  static const detailed = MapMarkerVisualSpec(
    level: MapMarkerVisualLevel.detailed,
    diameter: 36,
    iconSize: 20,
    minimumSpacing: 0,
  );

  /// Zooms 13 and 16 match the application's existing label-density bands.
  /// A half zoom level on either side provides a short, stable interpolation.
  static MapMarkerVisualSpec atZoom(double zoom) {
    if (zoom <= 12.5) return overview;
    if (zoom < 13.5) {
      final t = ((zoom - 12.5) / 1.0).clamp(0.0, 1.0);
      return MapMarkerVisualSpec(
        level: MapMarkerVisualLevel.intermediate,
        diameter: _lerp(overview.diameter, intermediate.diameter, t),
        iconSize: _lerp(0, intermediate.iconSize, t),
        minimumSpacing: _lerp(
          overview.minimumSpacing,
          intermediate.minimumSpacing,
          t,
        ),
      );
    }
    if (zoom <= 15.5) return intermediate;
    if (zoom < 16.5) {
      final t = ((zoom - 15.5) / 1.0).clamp(0.0, 1.0);
      return MapMarkerVisualSpec(
        level: MapMarkerVisualLevel.detailed,
        diameter: _lerp(intermediate.diameter, detailed.diameter, t),
        iconSize: _lerp(intermediate.iconSize, detailed.iconSize, t),
        minimumSpacing: _lerp(
          intermediate.minimumSpacing,
          detailed.minimumSpacing,
          t,
        ),
      );
    }
    return detailed;
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;
}

/// In-memory geographic index used only to select marker-layout candidates.
/// The backing catalog is retained in full; wide views fall back to all places.
class MapPlaceViewportIndex {
  MapPlaceViewportIndex(Iterable<MapPlace> places)
    : places = List.unmodifiable(
        {for (final place in places) place.id: place}.values,
      ) {
    for (final place in this.places) {
      if (!place.hasCoordinates) continue;
      final key = _cell(place.latitude!, place.longitude!);
      (_cells[key] ??= <MapPlace>[]).add(place);
    }
  }

  static const cellDegrees = .05;
  static const maxQueryCells = 4096;
  final List<MapPlace> places;
  final Map<(int, int), List<MapPlace>> _cells = {};

  static (int, int) _cell(double latitude, double longitude) =>
      ((latitude / cellDegrees).floor(), (longitude / cellDegrees).floor());

  List<MapPlace> query(
    LatLngBounds bounds, {
    required double zoom,
    double edgePaddingPixels = 80,
  }) {
    if (!zoom.isFinite || bounds.east - bounds.west > 180) return places;
    final scale = 256 * math.pow(2, zoom);
    final latitudePadding = edgePaddingPixels * 360 / scale;
    final cosLatitude = math.cos(bounds.center.latitude * math.pi / 180).abs();
    final longitudePadding = latitudePadding / math.max(.01, cosLatitude);
    final south = math.max(-90.0, bounds.south - latitudePadding);
    final north = math.min(90.0, bounds.north + latitudePadding);
    final west = math.max(-180.0, bounds.west - longitudePadding);
    final east = math.min(180.0, bounds.east + longitudePadding);
    final minLatCell = (south / cellDegrees).floor();
    final maxLatCell = (north / cellDegrees).floor();
    final minLonCell = (west / cellDegrees).floor();
    final maxLonCell = (east / cellDegrees).floor();
    final cellCount =
        (maxLatCell - minLatCell + 1) * (maxLonCell - minLonCell + 1);
    if (cellCount > maxQueryCells) return places;

    final matches = <String, MapPlace>{};
    for (var lat = minLatCell; lat <= maxLatCell; lat++) {
      for (var lon = minLonCell; lon <= maxLonCell; lon++) {
        for (final place in _cells[(lat, lon)] ?? const <MapPlace>[]) {
          matches[place.id] = place;
        }
      }
    }
    return matches.values.toList(growable: false);
  }
}

Offset projectMapPoint(LatLng point, double zoom) {
  final scale = 256 * math.pow(2, zoom);
  final sinLat = math.sin(
    point.latitude.clamp(-85.05112878, 85.05112878) * math.pi / 180,
  );
  return Offset(
    (point.longitude + 180) / 360 * scale,
    (0.5 - math.log((1 + sinLat) / (1 - sinLat)) / (4 * math.pi)) * scale,
  );
}

LatLng unprojectMapPoint(Offset point, double zoom) {
  final scale = 256 * math.pow(2, zoom);
  final n = math.pi - 2 * math.pi * point.dy / scale;
  return LatLng(
    180 / math.pi * math.atan((math.exp(n) - math.exp(-n)) / 2),
    point.dx / scale * 360 - 180,
  );
}

class PlaceMarkerLayout {
  final List<MapPlace> members;
  final LatLng point;
  final Offset screenPoint;

  /// Offset on screen relative to the true projected geographic anchor.
  final Offset visualOffset;
  final Offset anchorScreenPoint;
  final Rect? label;
  final Size markerSize;
  final MapMarkerVisualSpec visualSpec;
  final bool occluded;
  const PlaceMarkerLayout(
    this.members,
    this.point,
    this.screenPoint,
    this.label, {
    this.markerSize = const Size(48, 48),
    this.visualSpec = MapMarkerVisualSpec.detailed,
    this.occluded = false,
    this.visualOffset = Offset.zero,
    Offset? anchorScreenPoint,
  }) : anchorScreenPoint = anchorScreenPoint ?? screenPoint;
  bool get hasVisualOffset => (screenPoint - anchorScreenPoint).distance > 2;
  String get stableKey => 'map-place-${place.id}';
  MapPlace get place => members.first;
  bool containsSelection(String? id) =>
      id != null && members.any((place) => place.id == id);
  Rect get hitBounds => Rect.fromCenter(
    center: screenPoint,
    width: markerSize.width,
    height: markerSize.height,
  );
}

class _RectIndex {
  final Map<String, List<Rect>> _cells = {};
  Iterable<String> _keys(Rect rect) sync* {
    for (
      var x = (rect.left / 64).floor();
      x <= (rect.right / 64).floor();
      x++
    ) {
      for (
        var y = (rect.top / 64).floor();
        y <= (rect.bottom / 64).floor();
        y++
      ) {
        yield '$x:$y';
      }
    }
  }

  void add(Rect rect) {
    for (final key in _keys(rect)) {
      (_cells[key] ??= []).add(rect);
    }
  }

  bool overlaps(Rect rect) => _keys(
    rect,
  ).any((key) => (_cells[key] ?? []).any((other) => other.overlaps(rect)));
}

/// Every establishment keeps an individual marker, including coincident points.
/// Nearby establishments stay on their actual coordinates. Only records with
/// exactly coincident coordinates receive a deterministic small fan offset.
List<PlaceMarkerLayout> layoutPlaceMarkers({
  required List<MapPlace> places,
  required LatLng center,
  required double zoom,
  required Size size,
  required Size Function(String) measure,
  Offset Function(LatLng)? projectScreen,
  List<Rect> reserved = const [],
  String? selectedId,
  Set<String> personallySavedIds = const {},
}) {
  if (size.isEmpty || !zoom.isFinite) {
    return [];
  }
  final origin =
      projectMapPoint(center, zoom) - Offset(size.width / 2, size.height / 2);
  Offset screen(LatLng point) =>
      projectScreen?.call(point) ?? projectMapPoint(point, zoom) - origin;
  final viewport = Offset.zero & size;
  final allCandidates = <String, MapPlace>{
    for (final p in places)
      if (p.hasCoordinates) p.id: p,
  }.values.toList();
  final candidateScreens = <String, Offset>{};
  final candidates = <MapPlace>[];
  for (final place in allCandidates) {
    final projected = screen(LatLng(place.latitude!, place.longitude!));
    if (!viewport.inflate(80).contains(projected)) continue;
    candidateScreens[place.id] = projected;
    candidates.add(place);
  }
  // Keep priority stable when asynchronous pages arrive in a different order.
  candidates.sort((a, b) => a.id.compareTo(b.id));

  // Viewport-local screen grid for overview and intermediate zooms. The full
  // catalog stays in the spatial index; detailed zoom draws every candidate.
  final visualSpec = MapMarkerVisualSpec.atZoom(zoom);
  final visibleIds = <String>{};
  if (zoom >= 16.5) {
    visibleIds.addAll(candidates.map((place) => place.id));
  } else {
    int priority(MapPlace place) {
      if (place.id == selectedId) return 0;
      if (personallySavedIds.contains(place.id)) return 1;
      if (place.hasCommunityHighlight) return 2;
      if (place.hasCommunityReviews) return 3;
      return 4;
    }

    final cellSize = math.max(48.0, visualSpec.minimumSpacing);
    final cells = <(int, int), List<MapPlace>>{};
    for (final place in candidates) {
      // Anchor the grid to projected world pixels, not viewport pixels. A
      // small pan then moves points and grid together without changing which
      // representative wins each cell.
      final point = projectMapPoint(
        LatLng(place.latitude!, place.longitude!),
        zoom,
      );
      final key = (
        (point.dx / cellSize).floor(),
        (point.dy / cellSize).floor(),
      );
      (cells[key] ??= <MapPlace>[]).add(place);
    }
    final categories =
        candidates.map((place) => place.category).toSet().toList()..sort();
    final orderedCells = cells.keys.toList()
      ..sort(
        (a, b) => a.$2 != b.$2 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1),
      );
    for (final key in orderedCells) {
      final occupants = cells[key]!
        ..sort((a, b) {
          final rank = priority(a).compareTo(priority(b));
          if (rank != 0) return rank;
          final category = a.category.compareTo(b.category);
          return category != 0 ? category : a.id.compareTo(b.id);
        });
      MapPlace? winner;
      for (final place in occupants) {
        if (priority(place) <= 3) {
          winner = place;
          break;
        }
      }
      if (winner == null && categories.isNotEmpty) {
        final start = (key.$1.abs() + key.$2.abs()) % categories.length;
        for (var offset = 0; offset < categories.length; offset++) {
          final category = categories[(start + offset) % categories.length];
          final choices = occupants.where(
            (place) => place.category == category,
          );
          if (choices.isNotEmpty) {
            winner = choices.first;
            break;
          }
        }
      }
      if (winner != null) visibleIds.add(winner.id);
    }
    // Explicit selection and already loaded private favorites are essential.
    final selectedAndSaved =
        candidates
            .where(
              (place) =>
                  place.id == selectedId ||
                  personallySavedIds.contains(place.id),
            )
            .toList()
          ..sort((a, b) {
            final selectedOrder = (a.id == selectedId ? 0 : 1).compareTo(
              b.id == selectedId ? 0 : 1,
            );
            return selectedOrder != 0 ? selectedOrder : a.id.compareTo(b.id);
          });
    final visibleBounds = <Rect>[];
    final cellWinners =
        candidates.where((place) => visibleIds.contains(place.id)).toList()
          ..sort((a, b) {
            final rank = priority(a).compareTo(priority(b));
            if (rank != 0) return rank;
            final aPoint = candidateScreens[a.id]!;
            final bPoint = candidateScreens[b.id]!;
            final row = aPoint.dy.compareTo(bPoint.dy);
            if (row != 0) return row;
            final column = aPoint.dx.compareTo(bPoint.dx);
            if (column != 0) return column;
            final category = a.category.compareTo(b.category);
            return category != 0 ? category : a.id.compareTo(b.id);
          });
    visibleIds.clear();
    for (final place in cellWinners) {
      final hit = Rect.fromCenter(
        center: candidateScreens[place.id]!,
        width: 48,
        height: 48,
      );
      if (!visibleBounds.any((other) => other.overlaps(hit))) {
        visibleIds.add(place.id);
        visibleBounds.add(hit);
      }
    }
    for (final place in selectedAndSaved) {
      if (visibleIds.contains(place.id)) continue;
      final point = candidateScreens[place.id]!;
      final hit = Rect.fromCenter(center: point, width: 48, height: 48);
      if (place.id == selectedId ||
          !visibleBounds.any((other) => other.overlaps(hit))) {
        visibleIds.add(place.id);
        visibleBounds.add(hit);
      }
    }
  }

  PlaceMarkerLayout position(
    MapPlace place,
    Offset visualPoint,
    Offset anchor,
    Offset visualOffset,
  ) {
    final geographicPoint = LatLng(place.latitude!, place.longitude!);
    // Keep one predictable, accessible touch target at every zoom. Only the
    // painted contents adapt, so zoom cannot change geographic anchoring or
    // make nearby places capture each other's taps.
    const markerSize = Size(48, 48);
    return PlaceMarkerLayout(
      [place],
      geographicPoint,
      visualPoint,
      null,
      markerSize: markerSize,
      visualSpec: visualSpec,
      visualOffset: visualOffset,
      anchorScreenPoint: anchor,
    );
  }

  final occupied = _RectIndex();
  final layouts = <PlaceMarkerLayout>[];
  final coincidentSlots = <String, int>{};
  for (final place in candidates) {
    final anchor = candidateScreens[place.id]!;
    final coordinateKey = '${place.latitude}:${place.longitude}';
    final stackSlot = coincidentSlots.update(
      coordinateKey,
      (value) => value + 1,
      ifAbsent: () => 0,
    );
    final seed = place.id.codeUnits.fold<int>(0, (value, c) => value * 31 + c);
    final firstAngle = (seed.abs() % 360) * math.pi / 180;
    var fanOffset = Offset.zero;
    if (stackSlot > 0) {
      final ring = stackSlot ~/ 6;
      final slot = stackSlot % 6;
      final angle = firstAngle + slot * math.pi / 3;
      final radius = 30.0 + ring * 58;
      fanOffset = Offset(math.cos(angle), math.sin(angle)) * radius;
    }
    final item = position(place, anchor + fanOffset, anchor, fanOffset);
    occupied.add(item.hitBounds.inflate(2));
    if (visibleIds.contains(place.id)) layouts.add(item);
  }
  for (final rect in reserved) {
    occupied.add(rect);
  }
  final labelLimit = zoom <= 12
      ? 0
      : zoom < 14
      ? 6
      : zoom <= 16
      ? 20
      : 60;
  var count = 0;
  return layouts
      .map((item) {
        if (item.occluded) {
          return item;
        }
        final selected = item.containsSelection(selectedId);
        if (!selected && count >= labelLimit) {
          return item;
        }
        final measured = measure(item.place.name);
        final width = (measured.width + 16)
            .clamp(48.0, math.max(48.0, math.min(200.0, size.width - 16)))
            .toDouble();
        final height = math.max(48.0, measured.height + 12);
        final gap = item.markerSize.width / 2 + 6;
        Rect? chosen;
        for (final rect in [
          Rect.fromLTWH(
            item.screenPoint.dx + gap,
            item.screenPoint.dy - height / 2,
            width,
            height,
          ),
          Rect.fromLTWH(
            item.screenPoint.dx - gap - width,
            item.screenPoint.dy - height / 2,
            width,
            height,
          ),
        ]) {
          if (viewport.deflate(4).contains(rect.topLeft) &&
              viewport.deflate(4).contains(rect.bottomRight) &&
              !occupied.overlaps(rect.inflate(3))) {
            chosen = rect;
            occupied.add(rect.inflate(3));
            count++;
            break;
          }
        }
        return PlaceMarkerLayout(
          item.members,
          item.point,
          item.screenPoint,
          chosen,
          markerSize: item.markerSize,
          visualSpec: item.visualSpec,
          visualOffset: item.visualOffset,
          anchorScreenPoint: item.anchorScreenPoint,
        );
      })
      .toList(growable: false);
}
