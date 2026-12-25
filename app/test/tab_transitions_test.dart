import 'package:educonnect/routes.dart';
import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/widgets/bottom_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  for (final reduced in [false, true]) {
    testWidgets('router tabs use short fade and respect reduced motion $reduced', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      addTearDown(AppAuth.resetForTesting);
      AppAuth.setSessionForTesting(token: 'fixture-token', account: {'id': 'test', 'role': 'student', 'name': 'Aluno'});
      appRouter.go('/home');
      await tester.pumpWidget(MaterialApp.router(routerConfig: appRouter,
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: reduced), child: child!)));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(BottomNav), matching: find.text('Turmas')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      final page = ModalRoute.of(tester.element(find.text('Minhas turmas')))!.settings;
      expect(page, isA<CustomTransitionPage<void>>());
      expect((page as CustomTransitionPage<void>).transitionDuration,
        reduced ? Duration.zero : const Duration(milliseconds: 180));
      await tester.pumpAndSettle();
      expect(tester.widget<BottomNav>(find.byType(BottomNav)).currentIndex, 1);
      expect(tester.takeException(), isNull);
      if (reduced) {
        for (final item in tester.widgetList<AnimatedContainer>(find.descendant(of: find.byType(BottomNav), matching: find.byType(AnimatedContainer)))) {
          expect(item.duration, Duration.zero);
        }
      }
    });
  }
}
