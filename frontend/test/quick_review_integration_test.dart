import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_application_1/l10n/generated/app_localizations.dart';
import 'package:flutter_application_1/widgets/quick_resource_report.dart';
import 'package:flutter_application_1/models/review_draft_controller.dart';
import 'package:flutter_application_1/services/contribution_service.dart';
import 'package:flutter_application_1/services/evidence_service.dart';

class OwnReviews extends ContributionService {
  const OwnReviews();
  @override
  Future<Map<String, dynamic>?> ownReview(int localId) async => {
    'questionnaire_version': 3,
    'answers': {'rampa_acesso': 'no'},
    'estrelas': 4,
  };
}

class OwnReports extends EvidenceService {
  const OwnReports(this.rows);
  final List<Map<String, dynamic>> rows;
  @override
  Future<List<Map<String, dynamic>>> ownObservations(int localId) async => rows;
}

class RecordingReports extends OwnReports {
  RecordingReports() : super(const []);
  final List<Map<String, dynamic>> writes = [];
  @override
  Future<Map<String, dynamic>> saveObservation(
    Map<String, dynamic> body,
  ) async {
    writes.add(body);
    return {};
  }
}

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      'quick sheet recovers review and selection stays private dark=$dark',
      (tester) async {
        final service = RecordingReports();
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('pt'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: dark ? ThemeData.dark() : ThemeData.light(),
            home: Scaffold(
              body: QuickResourceReport(
                localId: 7,
                resource: 'rampa_acesso',
                reviews: const OwnReviews(),
                evidence: service,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Sua resposta anterior'), findsOneWidget);
        await tester.tap(find.text('Sim'));
        await tester.pump();
        expect(service.writes, isEmpty);
        expect(tester.takeException(), isNull);
        final send = find.text('Enviar relato');
        await tester.ensureVisible(send);
        await tester.tap(send);
        await tester.pumpAndSettle();
        expect(service.writes, hasLength(1));
        expect(service.writes.single['value'], 'yes');
        expect(
          service.writes.single.containsKey('expected_review_revision'),
          isTrue,
        );
      },
    );
  }
  test(
    'own active reports prefill V3 with notes and scales without publishing',
    () async {
      final draft = ReviewDraftController(
        localId: 7,
        service: const OwnReviews(),
        evidence: const OwnReports([
          {
            'resource': 'rampa_acesso',
            'state': 'presence_reported',
            'note': 'Entrada lateral',
            'observed_on': '2026-10-01',
          },
          {
            'resource': 'ruido_ambiente',
            'observation': {'value': 'high', 'period': 'night'},
          },
        ]),
      );
      addTearDown(draft.dispose);
      await draft.load();
      expect(draft.loaded, isTrue);
      expect(draft.answers['rampa_acesso'], 'yes');
      expect(draft.details['rampa_acesso']?['note'], 'Entrada lateral');
      expect(draft.answers['ruido_ambiente'], 'high');
      expect(draft.recoveredAnswers, contains('rampa_acesso'));
      expect(draft.statements, isEmpty);
      expect(draft.mutation, isNull);
      draft.answers['rampa_acesso'] = 'unknown';
      expect(draft.statements, isEmpty);
    },
  );
  test(
    'withdrawn invalid superseded and incompatible reports are not recovered',
    () async {
      for (final flag in ['withdrawn', 'superseded', 'is_valid']) {
        final draft = ReviewDraftController(
          localId: 7,
          service: const OwnReviews(),
          evidence: OwnReports([
            {
              'resource': 'rampa_acesso',
              'state': 'presence_reported',
              flag: flag != 'is_valid',
            },
            {
              'resource': 'banheiro_acessivel',
              'observation': {'value': 'high'},
            },
          ]),
        );
        await draft.load();
        expect(draft.answers['rampa_acesso'], 'no');
        expect(draft.answers.containsKey('banheiro_acessivel'), isFalse);
        expect(draft.recoveredAnswers, isEmpty);
        draft.dispose();
      }
    },
  );
}
