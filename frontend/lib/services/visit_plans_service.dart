import 'dart:convert';

import '../config.dart';
import 'app_http.dart';
import 'favorites_service.dart';

class VisitPlansService {
  static Uri endpoint = Uri.parse(
    '${Config.baseUrl}/api/favoritos/planos-visita/',
  );
  static Future<dynamic> request(
    int session, {
    String method = 'GET',
    int? id,
    Map<String, dynamic>? data,
    int? local,
    int? page,
  }) async {
    void check() {
      if (!AppHttp.authenticated || session != AppHttp.sessionRevision.value) {
        throw const FavoriteException(401);
      }
    }

    check();
    var uri = id == null ? endpoint : endpoint.resolve('$id/');
    if (local != null) uri = uri.replace(queryParameters: {'local': '$local'});
    if (page != null) uri = uri.replace(queryParameters: {...uri.queryParameters, 'page': '$page'});
    final headers = {'Content-Type': 'application/json'};
    final body = jsonEncode(data);
    final response = switch (method) {
      'POST' => await AppHttp.post(uri, headers: headers, body: body),
      'PATCH' => await AppHttp.patch(uri, headers: headers, body: body),
      'DELETE' => await AppHttp.delete(uri, headers: headers, body: body),
      _ => await AppHttp.get(uri),
    };
    check();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw FavoriteException(response.statusCode);
    }
    return response.statusCode == 204
        ? null
        : jsonDecode(utf8.decode(response.bodyBytes));
  }
}
