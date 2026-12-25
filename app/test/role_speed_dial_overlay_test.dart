import 'dart:ui';

import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/widgets/role_speed_dial.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

void main() {
  setUp(() {
    AppAuth.resetForTesting();
    AppAuth.setSessionForTesting(token: 'test', account: {
      'id': 'admin',
      'role': 'admin',
      'name': 'Admin',
    });
  });
  tearDown(AppAuth.resetForTesting);

  testWidgets(
      'blur and scrim share reversible progress without horizontal drift',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(floatingActionButton: RoleSpeedDial()),
    ));
    final closed = tester.getCenter(find.byIcon(LucideIcons.shieldCheck));
    await tester.tap(find.byIcon(LucideIcons.shieldCheck));
    await tester.pump();
    double alpha() => tester
        .widget<ColoredBox>(find.byKey(const ValueKey('role-dial-dim')))
        .color
        .a;
    void expectBlur(double progress) {
      final actualProgress = Curves.easeOutCubic.transform(
          ModalRoute.of(tester.element(find.byType(BackdropFilter)))!
              .animation!
              .value);
      expect(progress, closeTo(actualProgress, 0.000001));
      expect(
          tester.widget<BackdropFilter>(find.byType(BackdropFilter)).filter,
          ImageFilter.blur(
              sigmaX: 4 * actualProgress, sigmaY: 4 * actualProgress));
    }

    expect(
        ModalRoute.of(tester.element(find.byType(BackdropFilter)))!
            .reverseTransitionDuration,
        const Duration(milliseconds: 180));
    expect(alpha(), 0);
    expectBlur(0);
    for (final step in [40, 40, 80]) {
      await tester.pump(Duration(milliseconds: step));
      final progress = alpha() / 0.28;
      expect(progress, inExclusiveRange(0, 1));
      expectBlur(progress);
      expect(tester.getCenter(find.byIcon(LucideIcons.x)).dx, closed.dx);
      for (final item
          in tester.widgetList<SlideTransition>(find.byType(SlideTransition))) {
        expect(item.position.value.dx, 0);
      }
    }
    await tester.pumpAndSettle();
    expect(alpha(), closeTo(0.28, 0.0001));
    expectBlur(1);
    await tester.tap(find.byTooltip('Fechar ações'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(alpha(), inExclusiveRange(0, 0.28));
    expectBlur(alpha() / 0.28);
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('Actions has an accessible name and restores trigger focus',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(floatingActionButton: RoleSpeedDial()),
    ));
    final button =
        tester.widget<FloatingActionButton>(find.byType(FloatingActionButton));
    expect(button.tooltip, 'Ações');
    expect(button.focusNode, isNotNull);
    button.focusNode!.requestFocus();
    await tester.pump();
    await tester.tap(find.byTooltip('Ações'));
    await tester.pumpAndSettle();
    expect(button.focusNode!.hasFocus, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(button.focusNode!.hasFocus, isTrue);
  });

  testWidgets('rapid open-close-repeat leaves no stranded modal',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
      floatingActionButton: RoleSpeedDial(),
    )));
    for (var repeat = 0; repeat < 3; repeat++) {
      await tester.tap(find.byTooltip('Ações'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tap(find.byTooltip('Fechar ações'));
      await tester.pumpAndSettle();
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byTooltip('Ações'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('reduced motion opens the modal without an animated transition',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: const Scaffold(floatingActionButton: RoleSpeedDial()),
    ));
    await tester.tap(find.byIcon(LucideIcons.shieldCheck));
    await tester.pump();
    final route = ModalRoute.of(tester.element(find.byType(BackdropFilter)))!;
    expect(route.animation!.value, 1);
    expect(route.transitionDuration, Duration.zero);
    expect(route.reverseTransitionDuration, Duration.zero);
    expect(tester.widget<BackdropFilter>(find.byType(BackdropFilter)).filter,
        ImageFilter.blur(sigmaX: 4, sigmaY: 4));
    expect(
        tester
            .widget<ColoredBox>(find.byKey(const ValueKey('role-dial-dim')))
            .color
            .a,
        0.28);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('back dismisses the root modal without popping a nested page',
      (tester) async {
    final root = GlobalKey<NavigatorState>();
    final nested = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: root,
      home: Scaffold(
        body: Navigator(
            key: nested,
            onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(
                    body: Text('Página interna'),
                    floatingActionButton: RoleSpeedDial(),
                  ),
                )),
        bottomNavigationBar: const SizedBox(height: 80),
      ),
    ));
    await tester.tap(find.byIcon(LucideIcons.shieldCheck));
    await tester.pumpAndSettle();
    expect(root.currentState!.canPop(), isTrue);
    expect(nested.currentState!.canPop(), isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text('Página interna'), findsOneWidget);
    expect(root.currentState!.canPop(), isFalse);
  });

  testWidgets('action closes the modal and preserves its callback without glow',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      floatingActionButton: RoleSpeedDial(onAttendance: () => calls++),
    )));
    await tester.tap(find.byIcon(LucideIcons.shieldCheck));
    await tester.pumpAndSettle();
    for (final button in tester
        .widgetList<FloatingActionButton>(find.byType(FloatingActionButton))) {
      expect(button.elevation, 0);
      expect(button.focusElevation, 0);
      expect(button.hoverElevation, 0);
      expect(button.highlightElevation, 0);
    }
    await tester.tap(find.text('Fazer Frequência'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.byType(BackdropFilter), findsNothing);
    await tester.tap(find.byIcon(LucideIcons.shieldCheck));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Fechar ações'));
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('menu scrolls within a compact landscape viewport',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(640, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
      bottomNavigationBar: SizedBox(height: 64),
      floatingActionButton: RoleSpeedDial(),
    )));
    await tester.tap(find.byIcon(LucideIcons.shieldCheck));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final scroll = find.byType(SingleChildScrollView);
    expect(tester.getRect(scroll).top, greaterThanOrEqualTo(0));
    expect(tester.getRect(scroll).bottom,
        lessThan(tester.getRect(find.byIcon(LucideIcons.x)).top));
  });

  testWidgets('modal blurs and dims the entire screen without moving the FAB',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var navigationTaps = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: const Center(child: Text('Conteúdo')),
      bottomNavigationBar: SizedBox(
          height: 80,
          child: TextButton(
            onPressed: () => navigationTaps++,
            child: const Text('Navegação'),
          )),
      floatingActionButton: const RoleSpeedDial(),
    )));
    final anchor = tester.getRect(find.byIcon(LucideIcons.shieldCheck));
    await tester.tap(find.byIcon(LucideIcons.shieldCheck));
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(tester.getRect(find.byType(BackdropFilter)),
        const Rect.fromLTWH(0, 0, 360, 800));
    final dim =
        tester.widget<ColoredBox>(find.byKey(const ValueKey('role-dial-dim')));
    expect(dim.color.a, greaterThan(0));
    expect(tester.getRect(find.byIcon(LucideIcons.x)).center, anchor.center);
    await tester.tapAt(const Offset(180, 760));
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
    expect(navigationTaps, 0);
    expect(find.byIcon(LucideIcons.shieldCheck), findsOneWidget);
  });
}
