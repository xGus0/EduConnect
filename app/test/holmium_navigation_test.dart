import 'package:educonnect/screens/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('Home opens HolMium from a visible accessible entry', (tester) async {
    final router = GoRouter(initialLocation: '/home', routes: [
      GoRoute(path: '/home', builder: (_, __) => HomeScreen(loadRooms: () async => [])),
      GoRoute(path: '/holmium', builder: (_, __) => const Scaffold(body: Text('Conversa HolMium'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Conversar com HolMium'), findsOneWidget);
    await tester.tap(find.byTooltip('Conversar com HolMium'));
    await tester.pumpAndSettle();
    expect(find.text('Conversa HolMium'), findsOneWidget);
  });
}
