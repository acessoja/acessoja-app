import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/services/public_link_observer.dart';

void main() {
  testWidgets('repeat intent preserves details and return stack', (tester) async {
    final observer = PublicLinkObserver();
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: key,
      navigatorObservers: [observer], home: const Text('previous')));
    key.currentState!.push(MaterialPageRoute<void>(
      settings: const RouteSettings(name: '/p/osm:node:12'),
      builder: (_) => const Scaffold(body: Text('place'))));
    await tester.pumpAndSettle();
    expect(await observer.didPushRoute('/p/osm:node:12'), isTrue);
    expect(await observer.didPushRoute('/p/local:5'), isFalse);
    key.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('previous'), findsOneWidget);
    expect(await observer.didPushRoute('/p/osm:node:12'), isFalse);
  });
}
