import 'package:flutter/material.dart';
import '../app_theme.dart';
import '../l10n/account_strings.dart';
import '../media/media_models.dart';
import '../models/accessibility_survey_v3.dart';
import '../services/app_http.dart';
import '../services/contribution_service.dart';
import '../services/evidence_service.dart';
import '../services/review_changes.dart';

class QuickResourceReport extends StatefulWidget {
  const QuickResourceReport({
    super.key,
    required this.localId,
    required this.resource,
    this.reviews = const ContributionService(),
    this.evidence = const EvidenceService(),
  });
  final int localId;
  final String resource;
  final ContributionService reviews;
  final EvidenceService evidence;
  @override
  State<QuickResourceReport> createState() => _QuickResourceReportState();
}

class _QuickResourceReportState extends State<QuickResourceReport> {
  final _note = TextEditingController();
  final _session = AppHttp.sessionRevision.value;
  Map<String, dynamic>? _previous, _review;
  Map<String, dynamic> _details = {};
  String? _value, _error;
  bool _loading = true, _busy = false;
  bool _recovered = false;
  late String _operation;
  Map<String, dynamic>? _body;
  @override
  void initState() {
    super.initState();
    _operation = imageOperationId();
    AppHttp.sessionRevision.addListener(_accountChanged);
    _load();
  }

  void _accountChanged() {
    _note.clear();
    _previous = null;
    _review = null;
    _body = null;
    _details.clear();
    if (mounted) {
      setState(() {
        _value = null;
        _recovered = false;
      });
    }
  }

  Future<void> _load() async {
    try {
      final review = await widget.reviews.ownReview(widget.localId);
      final rows = await widget.evidence.ownObservations(widget.localId);
      if (!mounted || _session != AppHttp.sessionRevision.value) return;
      _review = review;
      _previous = rows
          .where((r) => r['resource'] == widget.resource)
          .firstOrNull;
      final row = _previous;
      if (row != null &&
          row['withdrawn'] != true &&
          row['superseded'] != true &&
          row['is_valid'] != false) {
        final observation = row['observation'];
        _value = observation is Map ? observation['value'] as String? : null;
        _value ??= const {
          'presence_reported': 'yes',
          'absence_reported': 'no',
          'unknown': 'unknown',
          'not_applicable': 'not_applicable',
        }[row['state']];
        _note.text = (row['note'] ?? '').toString();
        _details = {
          'observed_on': row['observed_on'],
          if (observation is Map) ...Map<String, dynamic>.from(observation),
        };
      } else if (review?['questionnaire_version'] == 3 &&
          review?['is_valid'] != false) {
        _value = (review?['answers'] as Map?)?[widget.resource] as String?;
        final details = (review?['answer_details'] as Map?)?[widget.resource];
        if (details is Map) {
          _details = Map<String, dynamic>.from(details);
          _note.text = (_details['note'] ?? '').toString();
        }
      }
      _recovered = _value != null;
    } catch (_) {
      _error =
          'Não foi possível carregar suas respostas. Feche e tente novamente.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_session != AppHttp.sessionRevision.value || _value == null) return;
    setState(() => _busy = true);
    _body ??= {
      'operation_id': _operation,
      'local_id': widget.localId,
      'resource': widget.resource,
      'value': _value,
      'note': _note.text.trim(),
      for (final key in ['observed_on', 'period', 'not_applicable_reason'])
        if (_details[key] != null) key: _details[key],
      'expected_review_revision': _review?['content_revision'],
      if (_previous != null) 'expected_revision': _previous!['revision'],
    };
    try {
      await widget.evidence.saveObservation(_body!);
      if (mounted && _session == AppHttp.sessionRevision.value) {
        reviewChanges.value++;
        Navigator.pop(context, true);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Envio não confirmado. Feche e reabra para revisar possíveis alterações antes de tentar novamente.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    AppHttp.sessionRevision.removeListener(_accountChanged);
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = SurveyV3Contract.questions.firstWhere(
      (q) => q.id == widget.resource,
    );
    final colors = Theme.of(context).extension<AppColors>();
    final enabled =
        !_loading &&
        !_busy &&
        _error == null &&
        _session == AppHttp.sessionRevision.value;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          8,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              accountText(
                context,
                'Informar acessibilidade',
                'Report accessibility',
              ),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              color: colors?.primarySoft,
              child: Text(q.name(context)),
            ),
            Text(q.text(context)),
            if (_loading) const LinearProgressIndicator(),
            if (_recovered)
              Text(
                accountText(
                  context,
                  'Sua resposta anterior foi recuperada. Revise antes de enviar.',
                  'Your previous answer was recovered. Review before sending.',
                ),
              ),
            for (final code in q.answers)
              Semantics(
                selected: _value == code,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    backgroundColor: _value == code
                        ? colors?.primarySoft
                        : null,
                  ),
                  onPressed: enabled
                      ? () => setState(() => _value = code)
                      : null,
                  child: Text(SurveyV3Contract.answer(context, code)),
                ),
              ),
            TextField(
              controller: _note,
              enabled: enabled,
              maxLength: 1000,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: accountText(
                  context,
                  'Observação (opcional)',
                  'Note (optional)',
                ),
              ),
            ),
            if (_error != null)
              Semantics(liveRegion: true, child: Text(_error!)),
            TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: Text(accountText(context, 'Cancelar', 'Cancel')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: enabled && _value != null ? _save : null,
              child: Text(accountText(context, 'Enviar relato', 'Send report')),
            ),
          ],
        ),
      ),
    );
  }
}
