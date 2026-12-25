import 'package:educonnect/app.dart';
import 'package:educonnect/routes.dart';
import 'package:educonnect/screens/attendance_screen.dart';
import 'package:educonnect/screens/settings_screen.dart';
import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/theme/theme_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

void main() {
  test('attendance has one root destination and a legacy redirect', () {
    final routes = appRouter.configuration.routes.whereType<GoRoute>();
    final attendance = routes.singleWhere((r) => r.path == '/attendance');
    expect(attendance.builder, isNotNull);
    expect(routes.singleWhere((r) => r.path == '/home/attendance').redirect,
        isNotNull);
  });

  testWidgets('both attendance paths open above the tab and pop to it',
      (tester) async {
    AppAuth.setSessionForTesting(
        token: 'fixture-session',
        account: {'id': 'test', 'role': 'student'},
        isOffline: true);
    addTearDown(() => AppAuth.setSessionForTesting());
    appRouter.go('/settings');
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => ThemeController(),
      child: MaterialApp.router(routerConfig: appRouter),
    ));
    await tester.pumpAndSettle();
    for (final path in ['/attendance', '/home/attendance']) {
      final open = appRouter.push<void>(path);
      await tester.pumpAndSettle();
      expect(find.byType(AttendanceScreen).hitTestable(), findsOneWidget);
      expect(find.byType(SettingsScreen).hitTestable(), findsNothing);
      appRouter.pop();
      await open;
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen).hitTestable(), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('direct attendance link has a pt-BR DatePicker and Home fallback',
      (tester) async {
    AppAuth.setSessionForTesting(
      token: 'fixture-session',
      account: {'id': 'test', 'role': 'student'},
      isOffline: true,
    );
    addTearDown(() => AppAuth.setSessionForTesting());
    appRouter.go('/home/attendance');
    await tester.pumpWidget(const EduConnectApp());
    await tester.pumpAndSettle();
    expect(find.byType(AttendanceScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Alterar data da chamada'));
    await tester.pumpAndSettle();
    final picker = find.byType(DatePickerDialog);
    expect(picker, findsOneWidget);
    expect(Localizations.localeOf(tester.element(picker)),
        const Locale('pt', 'BR'));
    Navigator.of(tester.element(picker)).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(appRouter.routerDelegate.currentConfiguration.uri.path, '/home');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('appearance stacks its choices at 360dp and 1.5x',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => ThemeController(),
      child: MaterialApp(
          builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
                child: child!,
              ),
          home: const SettingsScreen()),
    ));
    expect(tester.getTopLeft(find.text('Sistema')).dy,
        lessThan(tester.getTopLeft(find.text('Claro')).dy));
    expect(tester.takeException(), isNull);
  });
}
