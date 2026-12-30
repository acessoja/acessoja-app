import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

import 'package:flutter_application_1/navigation.dart';
import 'package:flutter_application_1/screens/explorar_screen.dart';
import 'package:flutter_application_1/services/app_http.dart';
import 'package:flutter_application_1/services/places_service.dart';
import 'package:flutter_application_1/widgets/local_card.dart';
import 'map_sprint2_test.dart' as fixture;

http.Response jsonResponse(Object value, [int status = 200]) =>
    http.Response(jsonEncode(value), status,
        headers: {'content-type': 'application/json'});

Map<String, dynamic> place(int id) => {
  'id_local': id,
  'canonical_id': 'acessoja:$id',
  'nome': 'Local $id',
  'endereco': 'Rua $id',
  'latitude': -16.3,
  'longitude': -48.9,
  'categoria': 'cafeteria',
};

void main() {
  setUp(() async => AppHttp.clearSession());
  tearDown(() async => AppHttp.clearSession());

  testWidgets('Explorar deduplica, encaminha rota e recupera paginação',
      (tester) async {
    var recoveryTime = DateTime.now();
    PlacesService.resetOfflineRecovery(clock: () => recoveryTime);
    var attempts = 0;
    PlaceRouteRequest? route;
    AppHttp.client = MockClient((request) async {
      if (request.url.path != '/api/locais/descoberta/') {
        return jsonResponse({'detail': 'unexpected request'}, 503);
      }
      if (request.url.queryParameters.containsKey('cursor')) {
        attempts++;
        if (attempts == 1) return jsonResponse({'detail': 'temporary'}, 503);
        return jsonResponse({
          'results': [place(1), place(2)],
          'count': 2, 'next': null, 'version': 'v1',
          'scope': {'coverage_complete': true},
        });
      }
      final next = request.url.replace(queryParameters: {
        ...request.url.queryParameters, 'cursor': 'next',
      }).toString();
      return jsonResponse({
        'results': [place(1), place(1)],
        'count': 2, 'next': next, 'version': 'v1',
        'scope': {'coverage_complete': true},
      });
    });
    await tester.pumpWidget(fixture.harness(ExplorarScreen(
      userName: '',
      currentLocation: const LatLng(0, 0),
      onRouteRequested: (request) async { route = request; },
    )));
    await tester.pumpAndSettle();
    expect(find.byType(LocalCard), findsOneWidget);
    final card = tester.widget<LocalCard>(find.byType(LocalCard));
    expect(card.onDetailsPressed, isNotNull);
    expect(card.onRoutePressed, isNotNull);
    card.onRoutePressed!();
    await tester.pump();
    expect(route?.place['id'], 'acessoja:1');
    expect(route?.returnContext.path, contains(RouteEntrySource.explore));

    Future<void> pressButton(String label) async {
      final button = find.widgetWithText(OutlinedButton, label);
      await tester.scrollUntilVisible(button, 250,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    await pressButton('Carregar mais');
    expect(find.byType(LocalCard), findsOneWidget);
    recoveryTime = recoveryTime.add(const Duration(seconds: 16));
    await pressButton('Tentar novamente');
    expect(attempts, 2);
    await tester.scrollUntilVisible(find.text('Local 2'), 250,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Local 2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
