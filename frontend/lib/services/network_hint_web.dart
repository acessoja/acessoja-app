import 'dart:js_interop';
import 'package:web/web.dart' as web;

bool? get deviceOffline => !web.window.navigator.onLine;
bool _watching = false;
void watchOnline(void Function() onOnline) {
  if (_watching) return;
  _watching = true;
  web.window.addEventListener('online', ((web.Event _) => onOnline()).toJS);
}
