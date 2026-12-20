import 'package:flutter/material.dart';
import 'package:flutter_application_1/l10n/generated/app_localizations.dart';
import 'package:flutter_application_1/widgets/map_place_preview.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('refresh updates counts; switching places discards criteria', (
    tester,
  ) async {
    const initial = {
      'id_local': 1,
      'nome': 'Internal',
      'accessibility': {
        'rampa_acesso': {'state': 'unknown'},
      },
    };
    Future<void> render(Map<String, dynamic> data) => tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MapPlacePreview(
            place: data,
            distanceLabel: '',
            onDetailsPressed: () {},
            onRoutePressed: () {},
            matchResources: const {'rampa_acesso'},
          ),
        ),
      ),
    );
    Future<void> searchCriteria() async {
      final edit = find.byKey(const ValueKey('visit-edit-criteria'));
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use search criteria'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
    }

    await render(initial);
    await searchCriteria();
    expect(find.text('0 of 1 features with reported presence'), findsOneWidget);
    await render({
      ...initial,
      '_resource_overrides': {
        'rampa_acesso': {'state': 'presence_reported'},
      },
    });
    expect(find.text('1 of 1 features with reported presence'), findsOneWidget);

    await render(const {
      'source': 'openstreetmap',
      'external_id': 'node:1',
      'nome': 'OSM',
    });
    expect(find.byKey(const ValueKey('personal-resource-match')), findsNothing);
    await searchCriteria();
    expect(
      find.byKey(const ValueKey('personal-resource-match')),
      findsOneWidget,
    );
    await render(const {
      'source': 'openstreetmap',
      'external_id': 'node:2',
      'internal_id': 2,
      'linked_local': {'id_local': 2, 'nome': 'Linked'},
    });
    expect(find.byKey(const ValueKey('personal-resource-match')), findsNothing);
  });

  testWidgets('PT-BR selector remains operable at 320 px with 200% text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('pt', 'BR'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData.dark(),
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: 2,
          maxScaleFactor: 2,
          child: child!,
        ),
        home: Scaffold(
          body: MapPlacePreview(
            place: const {'nome': 'Local de teste'},
            distanceLabel: '',
            onDetailsPressed: () {},
            onRoutePressed: () {},
          ),
        ),
      ),
    );
    expect(find.text('Para minha visita'), findsOneWidget);
    final edit = find.byKey(const ValueKey('visit-edit-criteria'));
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Aplicar'), findsOneWidget);
    expect(find.bySemanticsLabel('Cancelar'), findsOneWidget);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('visit details follow applied selection within the same panel', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MapPlacePreview(
            place: const {
              'nome': 'Test place',
              'accessibility': {
                'rampa_acesso': {'state': 'absence_reported'},
                'banheiro_acessivel': {'state': 'presence_reported'},
                'piso_tatil': {'state': 'not_applicable'},
              },
            },
            detailsFailed: true,
            distanceLabel: '',
            onDetailsPressed: () {},
            onRoutePressed: () {},
            matchResources: const {
              'rampa_acesso',
              'banheiro_acessivel',
              'piso_tatil',
              'atendimento_libras',
            },
          ),
        ),
      ),
    );
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    const edit = ValueKey('visit-edit-criteria');
    expect(find.text('Choose criteria to review this visit.'), findsOneWidget);
    await tap(find.byKey(edit));
    await tap(find.text('Use search criteria'));
    await tap(find.text('Essential: Entrance ramp'));
    await tap(find.text('Apply'));
    await tap(find.byKey(const ValueKey('visit-compatibility-details')));
    expect(find.text('Reported presence'), findsOneWidget);
    expect(find.text('Barriers and limitations'), findsOneWidget);
    expect(find.text('Needs confirmation'), findsOneWidget);
    expect(find.text('Not applicable or unavailable'), findsOneWidget);
    expect(find.text('Essential · Absence reported'), findsOneWidget);
    expect(find.text('Unknown information'), findsWidgets);
    expect(find.textContaining('may be out of date'), findsOneWidget);
    expect(find.byKey(const ValueKey('preview-route')), findsOneWidget);

    await tap(find.byKey(edit));
    await tap(find.text('Clear'));
    await tap(find.text('Apply'));
    expect(find.text('Barriers and limitations'), findsNothing);
    expect(find.text('Choose criteria to review this visit.'), findsOneWidget);
  });
}
