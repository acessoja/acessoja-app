import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../config.dart';
import '../media/media_models.dart';
import 'app_http.dart';
import 'contribution_service.dart';
import 'offline_repository.dart';
import 'places_service.dart' show parseRetryAfter;

enum DraftState { draft, waiting, sending, sent, retryable, review }

/// Text and V3 answers only. No photos, reports, moderation or optimistic points.
class OfflineContributions extends ChangeNotifier {
  OfflineContributions({this.service = const ContributionService()});
  static final instance = OfflineContributions();
  final ContributionService service;
  bool busy = false;
  final _live = <String>{};
  Timer? _recovery;
  DateTime? _probeRetry;

  void start() {
    AppHttp.sessionRevision.addListener(_sessionChanged);
    // Foreground-only recovery: an API probe, not a network-interface guess.
    _recovery ??= Timer.periodic(const Duration(seconds: 30), (_) => sync());
  }

  void _sessionChanged() {
    _live.clear();
    notifyListeners();
  }

  Future<List<Map<String, dynamic>>> rows() async {
    final owner = AppHttp.userId;
    if (owner == null) return [];
    final doc = await OfflineRepository.instance.privateDocument(owner);
    if (owner != AppHttp.userId) return [];
    return (doc['drafts'] as List? ?? [])
        .whereType<Map>()
        .map((v) => Map<String, dynamic>.from(v))
        .toList();
  }

  Future<void> _save(Map<String, dynamic> row, int owner) async {
    if (AppHttp.userId != owner) throw StateError('session_changed');
    await OfflineRepository.instance.updatePrivate(owner, (doc) {
      if (AppHttp.userId != owner) throw StateError('session_changed');
      final list = (doc['drafts'] as List? ?? []).whereType<Map>().toList();
      list.removeWhere((v) => v['id'] == row['id']);
      if (list.length >= 100) throw StateError('draft_limit');
      list.add(row);
      doc['drafts'] = list;
    });
    notifyListeners();
  }

  Future<String> save({
    required int local,
    required Map<String, dynamic> body,
    int? reviewId,
    String? id,
    Map<String, dynamic>? original,
    bool queue = false,
  }) async {
    final owner = AppHttp.userId;
    if (owner == null || local < 1 || body['local'] != local) {
      throw StateError('invalid_owner_or_place');
    }
    final identifier =
        id ?? body['operation_id'] as String? ?? imageOperationId();
    final previous = (await rows())
        .where((r) => r['id'] == identifier)
        .firstOrNull;
    // A possibly committed request must be reconciled before editing its body.
    if (previous != null &&
        previous['attempted'] == true &&
        previous['state'] != DraftState.sent.name) {
      throw StateError('reconcile_before_edit');
    }
    await _save({
      'id': identifier,
      'local': local,
      'review_id': reviewId,
      'body': {...body, 'operation_id': identifier},
      'original': original,
      'state': queue ? DraftState.waiting.name : DraftState.draft.name,
      'at': DateTime.now().toUtc().toIso8601String(),
      'attempted': false,
    }, owner);
    return identifier;
  }

  Future<void> discard(String id) async {
    final owner = AppHttp.userId;
    if (owner == null || busy) return;
    await OfflineRepository.instance.updatePrivate(owner, (doc) {
      doc['drafts'] = (doc['drafts'] as List? ?? [])
          .where((r) => r['id'] != id)
          .toList();
    });
    notifyListeners();
  }

  Future<void> beginEdit(Map<String, dynamic> row) async {
    if (busy || AppHttp.userId == null) throw StateError('queue_busy');
    busy = true;
    try {
      final previous = (await rows()).where((r) => r['id'] == row['id']).firstOrNull;
      if (previous?['attempted'] == true) throw StateError('reconcile_before_edit');
      await _save({...row, 'state': 'draft'}, AppHttp.userId!);
    } catch (_) { busy = false; rethrow; }
    notifyListeners();
  }

  void endEdit() {
    busy = false;
    notifyListeners();
  }

  Future<void> trackLive(
    Map<String, dynamic> body,
    int? reviewId,
    Map<String, dynamic>? original,
  ) async {
    final owner = AppHttp.userId;
    if (owner == null) return;
    final id = body['operation_id'] as String;
    _live.add(id);
    try {
      await _save({
        'id': id,
        'local': body['local'],
        'review_id': reviewId,
        'body': body,
        'original': original,
        'at': DateTime.now().toUtc().toIso8601String(),
        'attempted': true,
        'state': 'sending',
      }, owner);
    } catch (_) {
      _live.remove(id);
      rethrow;
    }
  }

  Future<void> finishLive(
    String id, {
    Map<String, dynamic>? result,
    Object? error,
  }) async {
    _live.remove(id);
    final owner = AppHttp.userId;
    if (owner == null) return;
    final row = (await rows()).where((r) => r['id'] == id).firstOrNull;
    if (row == null) return;
    final status = error is ContributionException ? error.status : 0;
    row['state'] = result != null
        ? 'sent'
        : [400, 403, 404, 409, 410, 413].contains(status)
        ? 'review'
        : 'retryable';
    if (result != null) row['result'] = result;
    if (error != null) row['failure'] = status;
    final wait = error is ContributionException ? error.retryAfter : null;
    row['retry_at'] = DateTime.now()
        .add(Duration(seconds: wait ?? 30))
        .toUtc()
        .toIso8601String();
    await _save(row, owner);
  }

  Future<void> enqueue(String id) async {
    final owner = AppHttp.userId;
    if (owner == null || busy) return;
    final row = (await rows()).where((r) => r['id'] == id).firstOrNull;
    if (row == null || ['sent', 'review'].contains(row['state'])) return;
    row['state'] = DraftState.waiting.name;
    await _save(row, owner);
    await sync();
  }

  Future<void> sync() async {
    if (busy || !AppHttp.authenticated || AppHttp.userId == null) return;
    if (_probeRetry != null && DateTime.now().isBefore(_probeRetry!)) return;
    busy = true;
    final owner = AppHttp.userId!, generation = AppHttp.sessionRevision.value;
    bool current() =>
        owner == AppHttp.userId &&
        generation == AppHttp.sessionRevision.value &&
        AppHttp.authenticated;
    try {
      final list = await rows();
      final candidates = list
          .where(
            (r) =>
                !_live.contains(r['id']) &&
                ['waiting', 'retryable', 'sending'].contains(r['state']),
          )
          .toList();
      if (candidates.isEmpty) return;
      final probe = await AppHttp.get(
        Uri.parse('${Config.baseUrl}/api/usuarios/me/'),
      );
      if (!current()) return;
      if (probe.statusCode != 200) {
        final seconds = parseRetryAfter(probe.headers['retry-after']) ?? 30;
        _probeRetry = DateTime.now().add(Duration(seconds: seconds));
        return;
      }
      _probeRetry = null;
      final profile = jsonDecode(probe.body);
      if (profile['id_usuario'] != owner) return;
      for (final row in candidates) {
        if (!current()) return;
        final until = DateTime.tryParse('${row['retry_at']}');
        if (until != null && DateTime.now().isBefore(until)) continue;
        row['state'] = DraftState.sending.name;
        row['attempted'] = true;
        await _save(
          row,
          owner,
        ); // durable before dispatch, including process death
        if (!current()) return;
        try {
          final body = Map<String, dynamic>.from(row['body'] as Map);
          final result = await service.saveReview(
            body,
            id: row['review_id'] as int?,
          );
          if (!current()) return;
          if (result['id'] is! int || result['local'] != row['local']) {
            throw const ContributionException(502, 'unconfirmed');
          }
          row['state'] = DraftState.sent.name;
          row['result'] = result;
          row.remove('failure');
        } catch (error) {
          if (!current()) return;
          final status = error is ContributionException ? error.status : 0;
          row['failure'] = status;
          row['state'] = [400, 403, 404, 409, 410, 413].contains(status)
              ? DraftState.review.name
              : DraftState.retryable.name;
          if (status == 409) {
            try {
              row['remote'] = await service.ownReview(row['local'] as int);
            } catch (_) {
              /* Keep both versions until explicit review. */
            }
          }
          final attempts = (row['attempts'] as int? ?? 0) + 1;
          row['attempts'] = attempts;
          final delay =
              error is ContributionException && error.retryAfter != null
              ? error.retryAfter!
              : (15 * (1 << attempts.clamp(0, 8)));
          row['retry_at'] = DateTime.now()
              .add(Duration(seconds: delay))
              .toUtc()
              .toIso8601String();
          await _save(row, owner);
          if (status == 429 || status == 401 || status == 0 || status >= 500) {
            break;
          }
          continue;
        }
        await _save(row, owner);
      }
    } catch (_) {
      /* No credential/content logging. Persisted pending rows survive. */
    } finally {
      busy = false;
      notifyListeners();
    }
  }
}
