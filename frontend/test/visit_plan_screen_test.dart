import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/map_place.dart';
import 'package:flutter_application_1/screens/visit_plan_screen.dart';
import 'package:flutter_application_1/services/app_http.dart';

void main() {
  testWidgets('guest preparation fits narrow scaled layout and survives account change safely', (tester) async {
    AppHttp.clearSession();
    tester.view.physicalSize = const Size(320, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)), child: child!), home: VisitPlanScreen(place: MapPlace.external({'nome': 'Teatro', 'endereco': 'Rua 1'}))));
    await tester.pumpAndSettle();
    expect(find.text('Plan a visit'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('Add suggestions'), 400);
    await tester.tap(find.text('Add suggestions'));
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsWidgets);
    expect(tester.takeException(), isNull);
    AppHttp.token = 'account-b';
    await tester.pumpAndSettle();
    expect(find.text('Session changed. Reopen the plan.'), findsOneWidget);
    AppHttp.clearSession();
  });
}
