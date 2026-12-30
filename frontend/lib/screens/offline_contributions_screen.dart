import 'dart:convert';
import 'package:flutter/material.dart';
import '../l10n/map_strings.dart';
import '../media/media_models.dart';
import '../services/app_http.dart';
import '../services/evidence_service.dart';
import '../services/offline_contributions.dart';
import 'review_editor_screen.dart';

class OfflineContributionsButton extends StatelessWidget {
  const OfflineContributionsButton({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: OfflineContributions.instance,
    builder: (context, _) => FutureBuilder<List<Map<String, dynamic>>>(
      future: OfflineContributions.instance.rows(),
      builder: (context, snapshot) {
        final count = snapshot.data?.where((r) => r['state'] != 'sent').length ?? 0;
        return IconButton(
          tooltip: context.mapText('Rascunhos e pendências ($count)', 'Drafts and pending contributions ($count)'),
          onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const OfflineContributionsScreen())),
          icon: Badge(isLabelVisible: count > 0, label: Text('$count'), child: const Icon(Icons.outbox_outlined, size: 20)),
        );
      },
    ),
  );
}

class OfflineContributionsScreen extends StatefulWidget {
  const OfflineContributionsScreen({super.key});
  @override
  State<OfflineContributionsScreen> createState() =>
      _OfflineContributionsScreenState();
}

class _OfflineContributionsScreenState
    extends State<OfflineContributionsScreen> {
  final queue = OfflineContributions.instance;
  List<Map<String, dynamic>> rows = [];
  String? error;
  bool actionBusy = false;
  @override
  void initState() {
    super.initState();
    queue.addListener(_load);
    _load();
  }

  Future<void> _load() async {
    try {
      final result = await queue.rows();
      if (mounted) {
        setState(() {
          rows = result;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = context.mapText(
            'Armazenamento indisponível.',
            'Storage unavailable.',
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    queue.removeListener(_load);
    super.dispose();
  }

  String label(String state) => switch (state) {
    'waiting' => context.mapText(
      'Aguardando conexão',
      'Waiting for connection',
    ),
    'sending' => context.mapText('Enviando', 'Sending'),
    'sent' => context.mapText('Enviado', 'Sent'),
    'retryable' => context.mapText('Falha recuperável', 'Recoverable failure'),
    'review' => context.mapText('Precisa de revisão', 'Needs review'),
    _ => context.mapText('Rascunho', 'Draft'),
  };

  Future<void> _run(Future<void> Function() work) async {
    setState(() => actionBusy = true);
    try {
      await work();
    } catch (_) {
      if (mounted) {
        setState(
          () => error = context.mapText(
            'Não foi possível concluir. Tente novamente.',
            'Could not complete. Try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => actionBusy = false);
    }
  }

  Future<void> _edit(Map<String, dynamic> row, {bool conflict = false}) async {
    var editable = Map<String, dynamic>.from(row);
    if (conflict) {
      // Fetch current authoritative version; never approve a stale conflict copy.
      final remote = await queue.service.ownReview(row['local'] as int);
      if (!mounted) return;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.mapText('Revisar versões', 'Review versions')),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  context.mapText(
                    'Sua versão local (não enviada)',
                    'Your local version (not sent)',
                  ),
                ),
                SelectableText(
                  const JsonEncoder.withIndent('  ').convert(row['body']),
                ),
                const SizedBox(height: 16),
                Text(
                  context.mapText(
                    'Versão atual do servidor',
                    'Current server version',
                  ),
                ),
                SelectableText(
                  const JsonEncoder.withIndent('  ').convert(remote),
                ),
                Text(
                  context.mapText(
                    'A versão local original será preservada. Edite o novo rascunho antes de enviar.',
                    'The original local version will be preserved. Edit the new draft before sending.',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.mapText('Cancelar', 'Cancel')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(
                context.mapText('Preparar revisão', 'Prepare revision'),
              ),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      final body = Map<String, dynamic>.from(row['body'] as Map)
        ..remove('expected_revision');
      final observations = await const EvidenceService().ownObservations(row['local'] as int);
      if (!mounted) return;
      body['expected_observations'] = {
        for (final observation in observations)
          observation['resource'] as String:
            '${observation['revision']}:${observation['withdrawn'] == true}:${observation['superseded'] == true}:${observation['is_valid'] != false}',
      };
      body['operation_id'] = imageOperationId();
      if (remote != null) {
        body['expected_revision'] = remote['content_revision'];
      }
      editable = {
        ...row,
        'id': body['operation_id'],
        'body': body,
        'review_id': remote?['id'],
        'original': remote,
        'attempted': false,
        'state': 'draft',
      };
    }
    if (!mounted) return;
    await queue.beginEdit(editable);
    if (!mounted) { queue.endEdit(); return; }
    try {
      await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ReviewEditorScreen(
          place: {
            'id_local': row['local'],
            'nome': context.mapText(
              'Local ${row['local']}',
              'Place ${row['local']}',
            ),
          },
          offlineDraft: editable,
        ),
      ),
      );
    } finally { queue.endEdit(); }
    await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        context.mapText(
          'Rascunhos e pendências',
          'Drafts and pending contributions',
        ),
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          context.mapText(
            'Privado neste dispositivo. Fotos, denúncias e moderação não entram nesta fila.',
            'Private on this device. Photos, reports and moderation are not queued.',
          ),
        ),
        if (!AppHttp.authenticated)
          Text(
            context.mapText(
              'Entre novamente para sincronizar. Seus rascunhos continuam protegidos.',
              'Sign in again to sync. Your drafts remain protected.',
            ),
          ),
        if (error != null) Text(error!, semanticsLabel: error),
        if (rows.isEmpty)
          Text(
            context.mapText(
              'Nenhuma pendência salva.',
              'No saved pending contributions.',
            ),
          ),
        for (final row in rows)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${context.mapText('Local', 'Place')} ${row['local']} · ${label('${row['state']}')}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (row['state'] != 'sent')
                    Text(context.mapText('Não publicado', 'Not published')),
                  Text('${(row['body'] as Map)['comentario'] ?? ''}'),
                  if (row['failure'] != null)
                    Text(switch (row['failure']) {
                      401 => context.mapText(
                        'Sessão expirada.',
                        'Session expired.',
                      ),
                      403 => context.mapText(
                        'Sem permissão. Revise a contribuição.',
                        'Permission denied. Review contribution.',
                      ),
                      409 => context.mapText(
                        'Conflito. As versões foram preservadas.',
                        'Conflict. Both versions were preserved.',
                      ),
                      429 => context.mapText(
                        'Aguarde o prazo antes de reenviar.',
                        'Wait before retrying.',
                      ),
                      _ => context.mapText(
                        'Envio não confirmado. Reenvio usa a mesma operação.',
                        'Unconfirmed submission. Retry uses the same operation.',
                      ),
                    }),
                  if (row['retry_at'] != null)
                    Text(
                      '${context.mapText('Próxima tentativa a partir de', 'Next attempt after')}: ${row['retry_at']}',
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                    if (['draft', 'waiting', 'retryable'].contains(row['state']) && row['attempted'] != true)
                        TextButton(
                          onPressed: actionBusy || queue.busy
                              ? null
                              : () => _run(() => _edit(row)),
                          child: Text(context.mapText('Editar', 'Edit')),
                        ),
                      if (row['state'] == 'review')
                        TextButton(
                          onPressed:
                              actionBusy || queue.busy || !AppHttp.authenticated
                              ? null
                              : () => _run(() => _edit(row, conflict: true)),
                          child: Text(
                            context.mapText(
                              'Revisar versões',
                              'Review versions',
                            ),
                          ),
                        ),
                      if (!['sent', 'review'].contains(row['state']))
                        TextButton(
                          onPressed:
                              actionBusy || queue.busy || !AppHttp.authenticated
                              ? null
                              : () => _run(
                                  () => queue.enqueue(row['id'] as String),
                                ),
                          child: Text(
                            context.mapText(
                              'Enviar / tentar novamente',
                              'Send / retry',
                            ),
                          ),
                        ),
                      TextButton(
                        onPressed: actionBusy || queue.busy
                            ? null
                            : () => _run(() async {
                                final confirm = await showDialog<bool>(
                                  context: context,
                                  builder: (context) => AlertDialog(
                                    title: Text(
                                      context.mapText(
                                        'Descartar pendência?',
                                        'Discard pending item?',
                                      ),
                                    ),
                                    content: Text(
                                      context.mapText(
                                        'Isso remove a cópia local, mas não desfaz um envio já confirmado no servidor.',
                                        'This removes the local copy, but does not undo a submission already committed on the server.',
                                      ),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(context, false),
                                        child: Text(
                                          context.mapText('Cancelar', 'Cancel'),
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(context, true),
                                        child: Text(
                                          context.mapText(
                                            'Descartar',
                                            'Discard',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirm == true) {
                                  await queue.discard(row['id'] as String);
                                }
                              }),
                        child: Text(context.mapText('Descartar', 'Discard')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}
