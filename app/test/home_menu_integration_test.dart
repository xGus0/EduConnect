import 'package:educonnect/routes.dart';
import 'package:educonnect/screens/home_screen.dart';
import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/theme/app_theme.dart';
import 'package:educonnect/widgets/bottom_nav.dart';
import 'package:educonnect/widgets/role_speed_dial.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Finder fab(String tag) => find
    .byWidgetPredicate((w) => w is FloatingActionButton && w.heroTag == tag);

Future<void> pumpHome(WidgetTester tester,
    {Size size = const Size(360, 800), bool dark = true}) async {
  await tester.binding.setSurfaceSize(size);
  AppAuth.setSessionForTesting(token: 'test-token', account: {
    'id': 'admin-menu',
    'role': 'admin',
    'name': 'Admin',
  });
  appRouter.go('/home');
  await tester.pumpWidget(MaterialApp.router(
    theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
    routerConfig: appRouter,
  ));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() {
    AppAuth.resetForTesting();
  });

  for (final size in [const Size(360, 800), const Size(320, 568)]) {
    testWidgets('real home shell keeps actions at right above nav $size',
        (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await pumpHome(tester, size: size);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(BottomNav), findsOneWidget);
      final closed = tester.getRect(fab('role-main-fab'));
      expect(closed.right, closeTo(size.width - 16, 1));
      expect(
          closed.bottom, lessThan(tester.getRect(find.byType(BottomNav)).top));
      await tester.tap(fab('role-main-fab'));
      await tester.pump();
      for (final duration in [40, 80, 160]) {
        await tester.pump(Duration(milliseconds: duration));
        expect(tester.takeException(), isNull);
        expect(tester.getRect(fab('role-main-fab')).left,
            closeTo(closed.left, 0.01));
        expect(tester.getRect(fab('role-main-fab')).bottom,
            closeTo(closed.bottom, 0.01));
        // 'Adicionar Aluno' saiu do app: cadastro agora é solicitação + aprovação no portal.
        expect(find.text('Adicionar Aluno'), findsNothing);
        for (final label in ['Fazer Frequência']) {
          final rect = tester.getRect(fab('dial-$label'));
          expect(rect.center.dx, closeTo(closed.center.dx, 1));
          expect(rect.right, lessThanOrEqualTo(size.width));
          expect(tester.getRect(find.text(label)).left, greaterThanOrEqualTo(0),
              reason:
                  '$label duration=$duration dial=${tester.getRect(find.byType(RoleSpeedDial))} main=$closed action=$rect');
        }
      }
      await tester.pumpAndSettle();
      expect(tester.getRect(fab('dial-Fazer Frequência')).top,
          greaterThanOrEqualTo(0));
    });
  }

  for (final label in [
    'Adicionar Material',
    'Enviar Aviso',
    'Notificar Aluno'
  ]) {
    testWidgets('$label is omitted without a working integration',
        (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await pumpHome(tester);
      await tester.tap(fab('role-main-fab'));
      await tester.pumpAndSettle();
      expect(fab('dial-$label'), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });
  }

  for (final dark in [true, false]) {
    testWidgets('home and menu have no shadows, including pressed FAB ($dark)',
        (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await pumpHome(tester, dark: dark);
      await tester.tap(fab('role-main-fab'));
      await tester.pumpAndSettle();
      void expectFlat() {
        final scope =
            find.byWidgetPredicate((w) => w is HomeScreen || w is BottomNav);
        for (final material in tester.widgetList<Material>(
            find.descendant(of: scope, matching: find.byType(Material)))) {
          expect(material.elevation, 0,
              reason:
                  'Home/menu must not cast a shadow: ${material.type} ${material.key}');
        }
        for (final box in tester.widgetList<DecoratedBox>(
            find.descendant(of: scope, matching: find.byType(DecoratedBox)))) {
          if (box.decoration is BoxDecoration) {
            expect((box.decoration as BoxDecoration).boxShadow ?? [], isEmpty);
          }
        }
      }

      expectFlat();
      final gesture = await tester
          .startGesture(tester.getCenter(fab('dial-Fazer Frequência')));
      await tester.pump(const Duration(milliseconds: 200));
      expectFlat();
      await gesture.cancel();
      await tester.pumpAndSettle();
    });
  }
}
