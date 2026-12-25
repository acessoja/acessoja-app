import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../config.dart';
import 'app_http.dart';

class NotificationException implements Exception {
  const NotificationException(this.status);
  final int status;
}

class NotificationsService {
  static final changed = ValueNotifier<int>(0);
  Future<Map<String, dynamic>> request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? data,
  }) async {
    final generation = AppHttp.sessionRevision.value;
    final uri = Uri.parse('${Config.baseUrl}/api/notificacoes/$path');
    const headers = {'Content-Type': 'application/json'};
    final response = switch (method) {
      'POST' => await AppHttp.post(
        uri,
        headers: headers,
        body: jsonEncode(data ?? {}),
      ),
      'PATCH' => await AppHttp.patch(
        uri,
        headers: headers,
        body: jsonEncode(data ?? {}),
      ),
      'PUT' => await AppHttp.put(
        uri,
        headers: headers,
        body: jsonEncode(data ?? {}),
      ),
      _ => await AppHttp.get(uri),
    };
    if (generation != AppHttp.sessionRevision.value) {
      throw StateError('session_changed');
    }
    if (response.statusCode != 200) {
      throw NotificationException(response.statusCode);
    }
    final result = Map<String, dynamic>.from(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map,
    );
    if (method != 'GET') changed.value++;
    return result;
  }
}
