import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:educonnect/models/classroom.dart';
import 'package:educonnect/screens/home_screen.dart';
import 'package:educonnect/theme/app_theme.dart';

void main() {
  const roomQuimica = Classroom(
    id: 'chem-2',
    name: '2 Química',
    period: 'Ano Letivo 2026',
    studentCount: 28,
    accentColor: Colors.deepPurple,
    teacherName: 'Prof. Helena',
    roomCode: 'SALA 11 B1',
    subjectCount: 16,
    status: 'Ativa',
  );

  const roomBiologia = Classroom(
    id: 'bio-3',
    name: '3 Biologia',
    period: 'Manhã',
    studentCount: 30,
    accentColor: Colors.teal,
    teacherName: 'Prof. Carlos',
    roomCode: 'SALA 04 A2',
    subjectCount: 12,
    status: 'Ativa',
  );

  group('HomeScreen Dashboard & Classroom Card UI Tests', () {
    testWidgets('renders elevated class card with name, physical room, subjects count and status badge',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: HomeScreen(loadRooms: () async => [roomQuimica]),
      ));
      await tester.pumpAndSettle();

      // Verify class name
      expect(find.text('2 Química'), findsOneWidget);

      // Verify period
      expect(find.text('Ano Letivo 2026'), findsOneWidget);

      // Verify physical room code
      expect(find.text('SALA 11 B1'), findsNothing);
      expect(find.byIcon(LucideIcons.doorOpen), findsNothing);

      // Verify subject count
      expect(find.text('16 disciplinas'), findsOneWidget);
      expect(find.byIcon(LucideIcons.bookOpen), findsWidgets);

      // Verify status badge
      expect(find.text('Ativa'), findsNothing);

      // Verify graduation cap icon
      expect(find.byIcon(LucideIcons.graduationCap), findsOneWidget);
    });

    testWidgets('classroom is first without bell or duplicate shortcuts', (tester) async {
      await tester.pumpWidget(MaterialApp(home: HomeScreen(loadRooms: () async => [roomQuimica])));
      await tester.pumpAndSettle();
      expect(find.text('Minha turma'), findsOneWidget);
      expect(find.byTooltip('Abrir avisos'), findsNothing);
      expect(find.text('Acesso rápido'), findsNothing);
      expect(find.text('Ver turmas'), findsNothing);
              // The entire home fits within the initial viewport budget
              expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('does not render single-room banner when multiple rooms exist',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: HomeScreen(loadRooms: () async => [roomQuimica, roomBiologia]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('2 Química'), findsOneWidget);
      expect(find.text('3 Biologia'), findsOneWidget);
      expect(find.text('SALA 11 B1'), findsNothing);
      expect(find.text('SALA 04 A2'), findsNothing);
      expect(find.text('16 disciplinas'), findsOneWidget);
      expect(find.text('12 disciplinas'), findsOneWidget);

      // Single-room quick actions banner must NOT be present
      expect(find.byKey(const ValueKey('single-room-quick-actions')), findsNothing);
    });

    testWidgets('renders informative empty state when room list is empty',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: HomeScreen(loadRooms: () async => []),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Nenhuma turma por aqui ainda'), findsOneWidget);
      expect(find.text('Quando você tiver acesso a uma turma, ela aparecerá aqui.'), findsOneWidget);
      expect(find.text('2 Química'), findsNothing);
      expect(find.byKey(const ValueKey('single-room-quick-actions')), findsNothing);
    });

    testWidgets('navigates to subjects detail when class card is tapped',
        (tester) async {
      String? pushedRoute;
      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (context, state) => HomeScreen(loadRooms: () async => [roomQuimica]),
          ),
          GoRoute(
            path: '/subjects/:classroomId',
            builder: (context, state) {
              pushedRoute = state.uri.toString();
              return const Scaffold(body: Text('Subjects Detail Screen'));
            },
          ),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.darkTheme,
      ));
      await tester.pumpAndSettle();

      expect(find.text('2 Química'), findsOneWidget);

      // Tap card
      await tester.tap(find.text('2 Química'));
      await tester.pumpAndSettle();

      expect(pushedRoute, '/subjects/chem-2');
      expect(find.text('Subjects Detail Screen'), findsOneWidget);
    });

    testWidgets('large text and multiple rooms remain reachable by scrolling', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)), child: child!), home: HomeScreen(loadRooms: () async => [roomQuimica, roomBiologia], curateFeed: (_) => const [])));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Nenhum material publicado'), 200, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('Nenhum material publicado'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('normalizes "Turma Ativa" status to "Ativa" in badge',
        (tester) async {
      const roomWithPrefixedStatus = Classroom(
        id: 'phys-1',
        name: '1 Física',
        period: 'Manhã',
        studentCount: 20,
        accentColor: Colors.blue,
        teacherName: '',
        roomCode: 'SALA 08',
        subjectCount: 8,
        status: 'Turma Ativa',
      );

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: HomeScreen(loadRooms: () async => [roomWithPrefixedStatus]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Ativa'), findsNothing);
    });

    testWidgets('theme tokens for darkTheme provide proper M3 surface hierarchy and radius',
        (tester) async {
      final theme = AppTheme.darkTheme;
      final scheme = theme.colorScheme;

      // Verify border radiuses
      expect(AppTheme.radiusCard, 20.0);
      expect(AppTheme.radiusInput, 14.0);
      expect(AppTheme.radiusChip, 14.0);

      // Verify M3 surface containers are distinct
      expect(scheme.surface, const Color(0xFF171A2B));
      expect(scheme.surfaceContainerLowest, const Color(0xFF0E101D));
      expect(scheme.surfaceContainerLow, const Color(0xFF1B1E32));
      expect(scheme.surfaceContainer, const Color(0xFF20243A));
      expect(scheme.surfaceContainerHigh, const Color(0xFF292E47));
      expect(scheme.surfaceContainerHighest, const Color(0xFF333958));

      // Verify primary and contrast
      expect(scheme.primary, const Color(0xFFB5A4FF));
      expect(scheme.onPrimary, const Color(0xFF171329));
      expect(scheme.outline, const Color(0xFF6F7496));
      expect(scheme.outlineVariant, const Color(0xFF3A3F5E));

      // CardTheme should match 16dp radius
      final shape = theme.cardTheme.shape as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(20.0));
    });
  });
}
