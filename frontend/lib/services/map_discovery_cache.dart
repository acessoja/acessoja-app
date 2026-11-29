import '../models/map_place.dart';

class MapDiscoverySnapshot {
  const MapDiscoverySnapshot({
    required this.places,
    required this.count,
    required this.version,
    required this.scope,
    required this.session,
    required this.storedAt,
  });

  final List<MapPlace> places;
  final int count;
  final String version;
  final Map<String, dynamic> scope;
  final int session;
  final DateTime storedAt;
}

/// Small, process-local cache for complete compact map projections.
/// It is neither persistent nor shared across account-session revisions.
class MapDiscoveryCache {
  MapDiscoveryCache({
    this.maxEntries = 6,
    this.maxPlaces = 3000,
    this.maxAge = const Duration(minutes: 5),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final int maxEntries;
  final int maxPlaces;
  final Duration maxAge;
  final DateTime Function() _clock;
  final _entries = <String, MapDiscoverySnapshot>{};

  MapDiscoverySnapshot? get(String identity, {required int session}) {
    final entry = _entries.remove(identity);
    if (entry == null) return null;
    if (entry.session != session ||
        _clock().difference(entry.storedAt) >= maxAge) {
      return null;
    }
    _entries[identity] = entry;
    return entry;
  }

  void put(String identity, MapDiscoverySnapshot snapshot) {
    if (snapshot.places.length > maxPlaces) return;
    _entries.remove(identity);
    _entries[identity] = snapshot;
    while (_entries.length > maxEntries || _placeCount > maxPlaces) {
      _entries.remove(_entries.keys.first);
    }
  }

  int get _placeCount =>
      _entries.values.fold(0, (total, entry) => total + entry.places.length);

  void clear() => _entries.clear();
}
