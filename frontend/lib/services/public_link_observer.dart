import 'package:flutter/widgets.dart';

import '../models/public_place_link.dart';

/// Repeated platform intents reuse the mounted public route and its back stack.
class PublicLinkObserver extends NavigatorObserver with WidgetsBindingObserver {
  final List<Route<dynamic>> _stack = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.add(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : _stack.indexOf(oldRoute);
    if (index >= 0 && newRoute != null) _stack[index] = newRoute;
  }

  @override
  Future<bool> didPushRoute(String route) async {
    final identity = PublicPlaceLink.parseRoute(route);
    if (identity == null) return false;
    for (final mounted in _stack.reversed) {
      if (PublicPlaceLink.parseRoute(mounted.settings.name ?? '') == identity) {
        return true;
      }
    }
    return false;
  }
}
