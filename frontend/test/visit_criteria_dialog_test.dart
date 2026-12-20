import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/services/app_http.dart';
import 'package:flutter_application_1/widgets/visit_criteria_dialog.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets(
    'preferences load on action, retry failures and discard old accounts',
    (tester) async {
      final originalClient = AppHttp.client;
      final delayed = Completer<http.Response>();
      var requests = 0;
      const response =
          '{"catalog_version":3,"resources":["piso_tatil"],"unavailable_resources":[]}';
      AppHttp.token = 'test-account-a';
      AppHttp.client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/usuarios/me/accessibility-preferences/');
        requests++;
        if (requests == 1) return http.Response('', 503);
        if (requests == 2) return http.Response(response, 200);
        return delayed.future;
      });
      addTearDown(() {
        AppHttp.client.close();
        AppHttp.client = originalClient;
        AppHttp.token = null;
      });
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: VisitCriteriaDialog(initial: null, search: {})),
        ),
      );
      expect(requests, 0);
      final load = find.text('Use my preferences');
      await tester.tap(load);
      await tester.pumpAndSettle();
      expect(find.text('Could not load preferences.'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Apply'))
            .onPressed,
        isNull,
      );
      await tester.tap(load);
      await tester.pumpAndSettle();
      expect(find.text('Tactile paving'), findsOneWidget);
      await tester.tap(load);
      await tester.pump();
      expect(requests, 3);
      AppHttp.token = 'test-account-b';
      delayed.complete(http.Response(response, 200));
      await tester.pumpAndSettle();
      expect(find.text('The session changed.'), findsOneWidget);
      expect(find.text('Tactile paving'), findsNothing);
    },
  );

  testWidgets('guest applies temporary essential criteria or cancels edits', (
    tester,
  ) async {
    VisitCriteria? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final next = await showDialog<VisitCriteria>(
                  context: context,
                  builder: (_) =>
                      VisitCriteriaDialog(initial: result, search: const {}),
                );
                if (next != null) result = next;
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Use my preferences'), findsNothing);
    await tester.tap(find.text('Entrance ramp'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Essential: Entrance ramp'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(result?.$2, {'rampa_acesso'});
    expect(result?.$3, {'rampa_acesso'});
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result?.$3, {'rampa_acesso'});
  });

  testWidgets('session revision invalidates an open draft', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: VisitCriteriaDialog(initial: null, search: {'rampa_acesso'}),
        ),
      ),
    );
    await tester.tap(find.text('Use search criteria'));
    await tester.pumpAndSettle();
    expect(find.text('Entrance ramp'), findsOneWidget);
    AppHttp.sessionRevision.value++;
    await tester.pumpAndSettle();
    expect(find.text('The session changed.'), findsOneWidget);
    expect(find.text('Apply'), findsNothing);
    expect(find.text('Entrance ramp'), findsNothing);
  });
}
