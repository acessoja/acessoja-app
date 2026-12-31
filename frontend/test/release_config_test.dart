import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/config.dart';

void main() {
  test(
    'environment URL policy preserves local and rejects unsafe deployment',
    () {
      if (Config.environment == 'local') {
        expect(Config.baseUrl, startsWith('http://'));
      } else {
        const url = String.fromEnvironment('API_BASE_URL');
        if (url.startsWith('https://')) {
          expect(Config.baseUrl, url);
        } else {
          expect(() => Config.baseUrl, throwsStateError);
        }
      }
      expect(Config.appVersion, '1.0.0+1');
    },
  );
}
