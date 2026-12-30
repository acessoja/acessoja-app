import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'places_service.dart';
import 'network_hint.dart';

enum ConnectionIssue { none, network, api, timeout }

class OfflineStatus extends ChangeNotifier {
  static final instance = OfflineStatus();
  ConnectionIssue issue = ConnectionIssue.none;
  bool saved = false;
  bool confirmedOffline = false;
  DateTime? retryUntil;
  final retries = ValueNotifier<int>(0);
  bool get canRetry => retryUntil == null || !DateTime.now().isBefore(retryUntil!);
  void requestRetry() {
    if (!canRetry) return;
    retryUntil = DateTime.now().add(const Duration(seconds: 2));
    retries.value++;
    notifyListeners();
  }
  void success() {
    issue = ConnectionIssue.none;
    saved = false;
    confirmedOffline = false;
    retryUntil = null;
    notifyListeners();
  }

  bool failure(Object error, {bool hasSaved = false}) {
    if (error is! TimeoutException &&
        error is! http.ClientException &&
        !(error is PlacesException &&
            (error.status == 429 || error.status >= 500))) {
      return false;
    }
    confirmedOffline = deviceOffline == true;
    issue = error is TimeoutException
        ? ConnectionIssue.timeout
        : error is http.ClientException && deviceOffline != false
        ? ConnectionIssue.network
        : ConnectionIssue.api;
    saved = hasSaved;
    final wait = error is PlacesException ? error.retryAfterSeconds : null;
    retryUntil = DateTime.now().add(Duration(seconds: wait ?? 15));
    notifyListeners();
    return true;
  }
}
