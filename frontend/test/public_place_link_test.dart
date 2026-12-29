import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/map_place.dart';
import 'package:flutter_application_1/models/public_place_link.dart';
import 'package:flutter_application_1/services/place_share_service.dart';

void main() {
  test('transient OSM keeps operational external fallback', () {
    final place = MapPlace.external({'external_id': 'osm:way:456',
      'nome': 'Public', 'latitude': 1.0, 'longitude': 2.0});
    expect(PublicPlaceLink.build(place, 'https://example.test'), isNull);
    expect(const PlaceSharePayloadBuilder(publicOrigin: 'https://example.test')
      .build(place).text, contains('www.google.com'));
  });
  test('namespaces cannot collide and linked OSM identity survives association', () {
    expect(PublicPlaceLink.identity(MapPlace.internal({'id_local': 12})), 'local:12');
    expect(PublicPlaceLink.identity(MapPlace.external({'external_id': 'osm:node:12', 'internal_id': 9})), 'osm:node:12');
    expect(PublicPlaceLink.identity(MapPlace.external({'external_id': 'osm:node:12'})), 'osm:node:12');
  });
  test('reject malformed paths and arbitrary destinations', () {
    for (final route in ['/p/local:0', '/p/local:01', '/p/osm:bad:1', '/p/local:1?token=x', 'https://evil.test/p/local:1', '/p/local:1/extra']) {
      expect(PublicPlaceLink.parseRoute(route), isNull, reason: route);
    }
    expect(PublicPlaceLink.parseRoute('/p/osm:way:12'), 'osm:way:12');
  });
  test('configured sharing contains only identity; unconfigured retains Card 112 fallback', () {
    final place = MapPlace.internal({'id_local': 12, 'nome': 'Public', 'private_note': 'secret', 'latitude': 1.0, 'longitude': 2.0});
    final content = const PlaceSharePayloadBuilder(publicOrigin: 'https://example.test').build(place);
    expect(content.text, 'https://example.test/p/local:12');
    expect(content.text, isNot(contains('secret')));
    expect(const PlaceSharePayloadBuilder().build(place).text, contains('www.google.com'));
  });
}
