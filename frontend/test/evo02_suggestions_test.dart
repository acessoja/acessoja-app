import 'dart:convert';

import 'package:latlong2/latlong.dart';
import 'package:flutter_application_1/services/current_position.dart';
import 'package:flutter_application_1/services/navigation_controller.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_application_1/screens/sugestoes_screen.dart';
import 'package:flutter_application_1/services/app_http.dart';
import 'package:flutter_application_1/screens/map_point_picker.dart';
import 'package:flutter_map/flutter_map.dart';

import 'map_sprint2_test.dart' as fixture;

void main() {
  setUp(() => AppHttp.clearSession());
  tearDown(() => AppHttp.clearSession());
  testWidgets('stale origin offers official refresh and reloads proximity', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 12, 22);
    final position = CurrentPosition(clock: () => now);
    var refreshed = 0;
    final orders = <String?>[];
    AppHttp.client = MockClient((request) async {
      orders.add(request.url.queryParameters['ordering']);
      return http.Response(
        jsonEncode({
          'results': [],
          'count': 0,
          'next': null,
          'version': 'v1',
          'scope': {'coverage_complete': true},
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    position.accept(NavigationFix(const LatLng(-16.3, -48.9), 5, now));
    await tester.pumpWidget(
      fixture.harness(
        PositionScope(
          controller: position,
          child: SugestoesScreen(
            userName: '',
            onRefreshLocation: () async {
              refreshed++;
              position.accept(
                NavigationFix(const LatLng(-16.3, -48.9), 5, now),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(orders, contains('proximity'));
    now = now.add(const Duration(seconds: 31));
    position.clear();
    await tester.pumpAndSettle();
    final refresh = find.text('Localização indisponível • atualizar');
    await tester.ensureVisible(refresh);
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    expect(refreshed, 1);
    expect(orders.where((v) => v == 'proximity').length, 2);
    await tester.pumpWidget(const SizedBox());
    position.dispose();
  });
  testWidgets(
    'internal map round trip retains suggestions and selected place',
    (tester) async {
      var requests = 0;
      AppHttp.client = MockClient((request) async {
        requests++;
        return http.Response(
          jsonEncode({
            'results': [
              {
                'id_local': 42,
                'canonical_id': 'acessoja:42',
                'nome': 'Cafe de teste',
                'categoria': 'cafeteria',
                'latitude': -16.3,
                'longitude': -48.9,
                'accessibility': {
                  'rampa_acesso': {'state': 'presence_reported'},
                },
              },
            ],
            'count': 1,
            'next': null,
            'version': 'v1',
            'scope': {'coverage_complete': true},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      await tester.pumpWidget(
        fixture.harness(
          SugestoesScreen(
            userName: '',
            onMapRequested: (place) async {
              await Navigator.push<void>(
                tester.element(find.byType(SugestoesScreen)),
                MaterialPageRoute(
                  builder: (_) => MapPointPicker(
                    initial: const LatLng(-16.3, -48.9),
                    selectedPlaceName: place['nome'].toString(),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final screen = tester.state(find.byType(SugestoesScreen));
      expect(find.text('Cafe de teste'), findsWidgets);
      final action = find.text('Ver no mapa').first;
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      final map = tester.widget<MapPointPicker>(find.byType(MapPointPicker));
      expect(map.selectedPlaceName, 'Cafe de teste');
      expect(map.initial!.latitude, -16.3);
      expect(map.initial!.longitude, -48.9);
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.byKey(const ValueKey('confirm-map-point')), findsNothing);
      Navigator.of(tester.element(find.byType(MapPointPicker))).pop();
      await tester.pumpAndSettle();
      expect(
        identical(tester.state(find.byType(SugestoesScreen)), screen),
        isTrue,
      );
      expect(requests, 1);
      expect(find.text('Cafe de teste'), findsWidgets);
      final why = find.text('Por que esta sugestão?').first;
      await tester.ensureVisible(why);
      await tester.tap(why);
      await tester.pumpAndSettle();
      expect(find.text('Ver fontes'), findsOneWidget);
      expect(find.byType(ExpansionTile), findsOneWidget);
      await tester.tap(find.text('Ver fontes'));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(ExpansionTile))).pop();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('visitor discovers without private requests at 200 percent', (
    tester,
  ) async {
    final paths = <String>[];
    final categories = <String?>[];
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    AppHttp.client = MockClient((request) async {
      paths.add(request.url.path);
      categories.add(request.url.queryParameters['categorias']);
      return http.Response(
        jsonEncode({
          'results': [],
          'count': 0,
          'next': null,
          'version': 'v1',
          'scope': {'coverage_complete': true},
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    await tester.pumpWidget(
      fixture.harness(
        const MediaQuery(
          data: MediaQueryData(
            size: Size(320, 700),
            textScaler: TextScaler.linear(2),
          ),
          child: SugestoesScreen(userName: ''),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(paths, ['/api/locais/descoberta/']);
    expect(find.text('Explore por categoria'), findsOneWidget);
    expect(find.text('Ver todos em Explorar'), findsNothing);
    expect(find.text('Mais resultados disponíveis em Explorar'), findsNothing);
    expect(find.text('Locais visitados recentemente'), findsNothing);
    expect(
      tester.widget<ListView>(find.byType(ListView).first).scrollDirection,
      Axis.horizontal,
    );
    await tester.drag(find.byType(ListView).first, const Offset(-140, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restaurante').first);
    await tester.pumpAndSettle();
    expect(categories, contains('restaurante'));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('opt out makes no discovery or preference request', (
    tester,
  ) async {
    var requests = 0;
    AppHttp.client = MockClient((request) async {
      requests++;
      return http.Response('{}', 503);
    });
    await tester.pumpWidget(
      fixture.harness(
        const SugestoesScreen(userName: '', allowSuggestions: false),
      ),
    );
    await tester.pumpAndSettle();
    expect(requests, 0);
    expect(find.text('Ver todos em Explorar'), findsNothing);
    expect(find.text('Locais visitados recentemente'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
