import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/map_place.dart';
import '../navigation.dart';
import 'app_http.dart';
import 'place_preview_controller.dart';
import 'places_service.dart';
import 'review_changes.dart';

enum ComparisonSelection { added, removed, full, invalid }

/// Session-only selection. Only explicit identifiers establish equivalence.
class ComparisonController extends ChangeNotifier {
  ComparisonController({this.service = const PlacesService()}) {
    AppHttp.sessionRevision.addListener(clear);
    reviewChanges.addListener(refresh);
  }
  final PlacesService service;
  final List<PlacePreviewController> _entries = [];
  final Map<PlacePreviewController, int?> _associations = {};
  bool _disposed = false;
  final Set<String> essential = {};
  final Set<String> criteria = {};
  final Set<String> searchResources = {};
  String criteriaSource = 'temporary';
  bool differencesOnly = false;
  String? dimension;
  bool opened = false;
  bool criteriaInitialized = false;
  String? notice;
  RouteRequestHandler? routeHandler;
  List<PlacePreviewController> get entries => List.unmodifiable(_entries);
  List<MapPlace> get places => [
    for (final e in _entries)
      if (e.place != null) e.place!,
  ];
  static bool valid(MapPlace p) =>
      p.internalId != null || p.externalId != null || p.catalogId != null;
  static bool same(MapPlace a, MapPlace b) =>
      a.internalId != null && a.internalId == b.internalId ||
      a.externalId != null && a.externalId == b.externalId ||
      a.catalogId != null && a.catalogId == b.catalogId;
  bool contains(MapPlace p) => places.any((e) => same(e, p));
  ComparisonSelection toggle(MapPlace p) {
    if (!valid(p)) return ComparisonSelection.invalid;
    final index = places.indexWhere((e) => same(e, p));
    if (index >= 0) {
      removeAt(index);
      return ComparisonSelection.removed;
    }
    if (_entries.length == 3) return ComparisonSelection.full;
    final entry = PlacePreviewController(service: service, preferCatalog: true);
    _entries.add(entry);
    entry.addListener(_changed);
    entry.select(p);
    notifyListeners();
    return ComparisonSelection.added;
  }

  void _changed() {
    for (final entry in _entries) {
      if (entry.place == null) continue;
      if (_associations.containsKey(entry) &&
          _associations[entry] != entry.place!.internalId) {
        notice = 'association_changed';
      }
      _associations[entry] = entry.place!.internalId;
    }
    // A catalog association can change after refresh; collapse proven duplicates.
    for (var i = _entries.length - 1; i > 0; i--) {
      final p = _entries[i].place;
      if (p != null &&
          _entries.take(i).any((e) => e.place != null && same(e.place!, p))) {
        final removed = _entries.removeAt(i);
        _associations.remove(removed);
        removed.removeListener(_changed);
        scheduleMicrotask(removed.dispose);
        notice = 'association_changed';
      }
    }
    notifyListeners();
  }

  void removeAt(int index) {
    if (index < 0 || index >= _entries.length) return;
    final entry = _entries.removeAt(index);
    _associations.remove(entry);
    entry.removeListener(_changed);
    entry.dispose();
    notifyListeners();
  }

  void replace(int index, MapPlace candidate) {
    if (!valid(candidate) ||
        contains(candidate) ||
        index < 0 ||
        index >= _entries.length) {
      return;
    }
    final old = _entries[index];
    _associations.remove(old);
    old.removeListener(_changed);
    old.dispose();
    final entry = PlacePreviewController(service: service, preferCatalog: true);
    _entries[index] = entry;
    entry.addListener(_changed);
    entry.select(candidate);
    notifyListeners();
  }

  void setCriteria(Iterable<String> ids) {
    criteriaInitialized = true;
    essential
      ..clear()
      ..addAll(ids);
    criteria
      ..clear()
      ..addAll(essential);
    notifyListeners();
  }

  void setVisitCriteria(
    Iterable<String> selected,
    Iterable<String> required,
    String source,
  ) {
    criteriaInitialized = true;
    criteriaSource = source;
    criteria
      ..clear()
      ..addAll(selected);
    essential
      ..clear()
      ..addAll(required);
    notifyListeners();
  }

  void setDifferences(bool value) {
    if (_disposed) return;
    differencesOnly = value;
    notifyListeners();
  }

  void selectDimension(String value) {
    if (_disposed || dimension == value) return;
    dimension = value;
    notifyListeners();
  }

  void refresh() {
    for (final entry in List.of(_entries)) {
      if (entry.place != null) entry.select(entry.place!, force: true);
    }
  }

  void clear() {
    for (final entry in _entries) {
      entry.removeListener(_changed);
      entry.dispose();
    }
    _entries.clear();
    _associations.clear();
    essential.clear();
    criteria.clear();
    searchResources.clear();
    criteriaSource = 'temporary';
    differencesOnly = false;
    dimension = null;
    criteriaInitialized = false;
    notice = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    AppHttp.sessionRevision.removeListener(clear);
    reviewChanges.removeListener(refresh);
    for (final entry in _entries) {
      entry.removeListener(_changed);
      entry.dispose();
    }
    super.dispose();
  }
}
