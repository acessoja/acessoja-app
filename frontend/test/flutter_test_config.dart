import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/services/offline_repository.dart';
import 'package:flutter_application_1/services/places_service.dart';
import 'dart:async';
import 'package:flutter_application_1/services/app_http.dart';
import 'package:flutter_application_1/services/secure_session_store.dart';

// Unit/widget tests use an in-memory adapter; native plugin persistence is
// verified separately on Android. Never invoke a platform keystore in widgets.
class TestSessionStore implements SecureSessionStore {
  String? token;
  @override
  Future<String?> read() async => token;
  @override
  Future<void> write(String value) async {
    token = value;
  }

  @override
  Future<void> delete() async {
    token = null;
  }
}

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  AppHttp.store = TestSessionStore();
  await testMain();
  // File fixtures may bind an owner synchronously. Finish those asynchronous
  // keystore writes before entering the widget test's FakeAsync zone.
  setUp(() async {
    await OfflineRepository.instance.privateSerial(() async {});
    OfflineRepository.instance = OfflineRepository();
    PlacesService.resetOfflineRecovery();
  });
}
