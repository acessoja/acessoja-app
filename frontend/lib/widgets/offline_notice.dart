import 'dart:async';
import 'package:flutter/material.dart';
import '../l10n/map_strings.dart';
import '../services/offline_status.dart';

class OfflineNotice extends StatefulWidget {
  const OfflineNotice({super.key});
  @override
  State<OfflineNotice> createState() => _OfflineNoticeState();
}

class _OfflineNoticeState extends State<OfflineNotice> {
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    OfflineStatus.instance.addListener(_changed);
    _schedule();
  }
  void _schedule() {
    _timer?.cancel();
    final until = OfflineStatus.instance.retryUntil;
    if (until != null && until.isAfter(DateTime.now())) {
      _timer = Timer(until.difference(DateTime.now()) + const Duration(milliseconds: 10), () {
        if (mounted) setState(() {});
      });
    }
  }
  void _changed() {
    _schedule();
    if (mounted) setState(() {});
  }
  @override
  void dispose() {
    _timer?.cancel();
    OfflineStatus.instance.removeListener(_changed);
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
      final status = OfflineStatus.instance;
      if (status.issue == ConnectionIssue.none) return const SizedBox.shrink();
      final text = switch (status.issue) {
        ConnectionIssue.network => status.confirmedOffline
          ? context.mapText('Sem conexão.', 'No connection.')
          : context.mapText('Não foi possível conectar. Verifique a rede.', 'Could not connect. Check the network.'),
        ConnectionIssue.timeout => context.mapText(
          'Tempo de espera esgotado.',
          'Request timed out.',
        ),
        _ => context.mapText(
          'API temporariamente indisponível.',
          'API temporarily unavailable.',
        ),
      };
      return Material(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: SafeArea(
          top: false,
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Semantics(
              liveRegion: true,
              child: Text(
                '$text ${status.saved ? context.mapText('Exibindo informações salvas.', 'Showing saved information.') : context.mapText('Nenhuma informação salva para esta consulta.', 'No saved information for this query.')}',
              ),
            ), Align(alignment: Alignment.centerLeft, child: TextButton.icon(
              onPressed: status.canRetry ? status.requestRetry : null,
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(status.canRetry ? context.mapText('Tentar novamente', 'Try again') : context.mapText('Aguarde para tentar novamente', 'Wait before retrying')),
            ))]),
          ),
        ),
      );
  }
}

class SavedInformation extends StatelessWidget {
  const SavedInformation(this.data, {super.key});
  final Map<String, dynamic> data;
  @override
  Widget build(BuildContext context) {
    if (data['_saved_at'] == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Semantics(
        liveRegion: true,
        child: Text(
          '${context.mapText('Informações salvas — podem estar desatualizadas', 'Saved information — may be outdated')}\n'
          '${data['source'] == 'openstreetmap' || data['external_id'] != null ? 'OpenStreetMap' : 'AcessoJá'} · ${data['_saved_at']}'
          '${data['source_snapshot_at'] == null && data['source_updated_at'] == null ? '' : '\n${context.mapText('Atualização da fonte', 'Source update')}: ${data['source_snapshot_at'] ?? data['source_updated_at']}'}',
        ),
      ),
    );
  }
}
