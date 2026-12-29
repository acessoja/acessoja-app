import 'map_place.dart';

/// Only namespaced public identity is serialized, never the source document.
class PublicPlaceLink {
  static final _identity = RegExp(
    r'^(local:[1-9][0-9]{0,18}|osm:(node|way|relation):[1-9][0-9]{0,18})$',
  );
  static bool valid(String value) => _identity.hasMatch(value);

  static String? identity(MapPlace place) {
    final external = place.externalId;
    if (external != null && valid(external)) return external;
    final id = place.internalId;
    return id == null ? null : 'local:$id';
  }

  static String? parseRoute(String route) {
    final uri = Uri.tryParse(route);
    if (uri == null ||
        uri.hasScheme ||
        uri.hasAuthority ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    final parts = uri.pathSegments;
    if (parts.length != 2 || parts.first != 'p') return null;
    return valid(parts[1]) ? parts[1] : null;
  }

  static Uri? build(MapPlace place, String origin) {
    // A transient provider result cannot be resolved without a persisted public
    // catalog identity or a canonical Local. Keep the existing external fallback.
    if (place.isExternal && place.catalogId == null && place.internalId == null) {
      return null;
    }
    final id = identity(place);
    final base = Uri.tryParse(origin);
    if (id == null ||
        base == null ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        base.path.isNotEmpty && base.path != '/' ||
        !(base.scheme == 'https' ||
            base.scheme == 'http' &&
                (base.host == 'localhost' || base.host == '127.0.0.1'))) {
      return null;
    }
    return base.replace(path: '/p/$id');
  }
}
