import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:educonnect/models/classroom.dart';
import 'package:educonnect/models/subject.dart';
import 'package:educonnect/screens/subjects_screen.dart';
import 'package:educonnect/widgets/classroom_card.dart';
import 'package:educonnect/widgets/subject_card.dart';
import 'package:educonnect/theme/app_theme.dart';

void main() {
  const chemRoom = Classroom(
    id: 'chem-2',
    name: '2 Química',
    period: 'Ano Letivo 2026',
    studentCount: 28,
    accentColor: Colors.teal,
    teacherName: 'Prof. Marcos',
    roomCode: 'SALA 11 B1',
    subjectCount: 16,
    status: 'Turma Ativa',
  );

  const infoRoom = Classroom(
    id: 'info-3',
    name: '3 Informática',
    period: 'Ano Letivo 2026',
    studentCount: 30,
    accentColor: Colors.indigo,
    teacherName: 'Prof. Ana',
    roomCode: 'LAB INFO 2',
    subjectCount: 14,
    status: 'Turma Ativa',
  );

  const sub1 = Subject(
    id: 'sub-quim-org',
    name: 'Química Orgânica',
    teacherName: 'Prof. Marcos',
    progress: 0.6,
    color: Colors.teal,
    icon: Icons.book_outlined,
    roomCode: 'SALA 11 B1',
    weeklyClasses: 4,
  );

  const sub2 = Subject(
    id: 'sub-fis',
    name: 'Física Geral',
    teacherName: 'Prof. Roberto',
    progress: 0.4,
    color: Colors.blue,
    icon: Icons.book_outlined,
    roomCode: 'LAB FIS',
    weeklyClasses: 3,
  );

  group('SubjectsScreen - Index Mode', () {
    testWidgets('shows loading indicator while rooms are being fetched',
        (tester) async {
      final completer = Completer<List<Classroom>>();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: SubjectsScreen(
          classroomId: '',
          loadRooms: () => completer.future,
        ),
      ));

      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completer.complete([chemRoom]);
      await tester.pumpAndSettle();
      expect(find.text('2 Química'), findsWidgets);
    });

    testWidgets('shows empty state when no classrooms are assigned',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: SubjectsScreen(
          classroomId: '',
          loadRooms: () async => [],
        ),
      ));

      await tester.pumpAndSettle();
      expect(find.text('Minhas turmas'), findsOneWidget);
      expect(find.text('Nenhuma turma por aqui ainda'), findsOneWidget);
      expect(
          find.text('Quando você tiver acesso a uma turma, ela aparecerá aqui.'),
          findsOneWidget);
      expect(find.byIcon(LucideIcons.bookOpen), findsOneWidget);
    });

    testWidgets('shows error state with retry button when room fetch fails',
        (tester) async {
      var fetchCount = 0;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: SubjectsScreen(
          classroomId: '',
          loadRooms: () async {
            fetchCount++;
            if (fetchCount == 1) throw Exception('Network error');
            return [chemRoom];
          },
        ),
      ));

      await tester.pumpAndSettle();
      expect(find.text('Não foi possível carregar as turmas'), findsOneWidget);
      expect(find.text('Tentar novamente'), findsOneWidget);
      expect(find.byIcon(LucideIcons.wifiOff), findsOneWidget);

      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();
      expect(fetchCount, 2);
      expect(find.text('2 Química'), findsWidgets);
    });

    testWidgets(
        'renders noble Hero Card layout with quick shortcuts when only 1 room exists',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: SubjectsScreen(
          classroomId: '',
          loadRooms: () async => [chemRoom],
        ),
      ));

      await tester.pumpAndSettle();

      expect(find.text('Minhas turmas'), findsOneWidget);
      expect(find.text('Acompanhe suas salas e disciplinas'), findsOneWidget);

      // Hero Classroom Card
      expect(find.byType(ClassroomCard), findsOneWidget);
      expect(find.text('2 Química'), findsOneWidget);
      expect(find.text('SALA 11 B1'), findsNothing);
      expect(find.text('16 disciplinas'), findsOneWidget);

      // Quick shortcuts section
      expect(find.text('Acesso rápido'), findsOneWidget);
      expect(find.text('Disciplinas'), findsOneWidget);
      expect(find.text('Ver Grade'), findsOneWidget);
      expect(find.text('Avisos da Turma'), findsOneWidget);

      expect(find.byIcon(LucideIcons.calendarDays), findsWidgets);
      expect(find.byIcon(LucideIcons.bell), findsOneWidget);
    });

    testWidgets('renders list of cards when multiple classrooms exist',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: SubjectsScreen(
          classroomId: '',
          loadRooms: () async => [chemRoom, infoRoom],
        ),
      ));

      await tester.pumpAndSettle();

      expect(find.byType(ClassroomCard), findsNWidgets(2));
      expect(find.text('2 Química'), findsOneWidget);
      expect(find.text('3 Informática'), findsOneWidget);
      // Hero quick actions are not displayed for multiple rooms
      expect(find.text('Acesso rápido'), findsNothing);
    });

    testWidgets('pull-to-refresh triggers reload on index view', (tester) async {
      var callCount = 0;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: SubjectsScreen(
          classroomId: '',
          loadRooms: () async {
            callCount++;
            return [chemRoom];
          },
        ),
      ));

      await tester.pumpAndSettle();
      expect(callCount, 1);

      await tester.fling(find.text('Minhas turmas'), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();
      expect(callCount, greaterThanOrEqualTo(2));
    });
  });

  group('SubjectsScreen - Room Detail Mode', () {
    testWidgets('renders room header and subjects list', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: SubjectsScreen(
          classroomId: chemRoom.id,
          loadRoom: (_) async => chemRoom,
          loadSubjects: (_) async => [sub1, sub2],
        ),
      ));

      await tester.pumpAndSettle();

      expect(find.text('2 Química'), findsWidgets);
      expect(find.text('SALA 11 B1'), findsOneWidget);
      expect(find.text('Ano Letivo 2026'), findsOneWidget);
      expect(find.text('Disciplinas'), findsOneWidget);

      expect(find.byType(SubjectCard), findsNWidgets(2));
      expect(find.text('Química Orgânica'), findsOneWidget);
      expect(find.text('Física Geral'), findsOneWidget);
      expect(find.byIcon(LucideIcons.arrowLeft), findsOneWidget);
    });

    testWidgets('displays empty state when room has no subjects registered',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: SubjectsScreen(
          classroomId: chemRoom.id,
          loadRoom: (_) async => chemRoom,
          loadSubjects: (_) async => [],
        ),
      ));

      await tester.pumpAndSettle();

      expect(find.text('2 Química'), findsWidgets);
      expect(find.text('Sem disciplinas cadastradas'), findsOneWidget);
      expect(
          find.text(
              'As disciplinas desta turma aparecerão aqui quando forem cadastradas.'),
          findsOneWidget);
      expect(find.byType(SubjectCard), findsNothing);
    });

    testWidgets('displays error state when room loader fails', (tester) async {
      var callCount = 0;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: SubjectsScreen(
          classroomId: 'error-room',
          loadRoom: (_) async {
            callCount++;
            if (callCount == 1) throw Exception('Room fetch failed');
            return chemRoom;
          },
        ),
      ));

      await tester.pumpAndSettle();
      expect(find.text('Não foi possível carregar a turma'), findsOneWidget);
      expect(find.text('Tentar novamente'), findsOneWidget);

      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();
      expect(find.text('2 Química'), findsWidgets);
    });

    testWidgets('displays error state when subjects loader fails',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: SubjectsScreen(
          classroomId: chemRoom.id,
          loadRoom: (_) async => chemRoom,
          loadSubjects: (_) async => throw Exception('Subjects failed'),
        ),
      ));

      await tester.pumpAndSettle();
      expect(find.text('2 Química'), findsWidgets);
      expect(find.text('Não foi possível carregar as disciplinas'), findsOneWidget);
    });

    testWidgets('displays not found state when room is null', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: const SubjectsScreen(
          classroomId: 'unknown-id',
          loadRoom: _nullLoader,
        ),
      ));

      await tester.pumpAndSettle();
      expect(find.text('Turma indisponível'), findsOneWidget);
      expect(
          find.text('Esta turma não foi encontrada ou você não tem acesso a ela.'),
          findsOneWidget);
    });
  });
}

Future<Classroom?> _nullLoader(String id) async => null;
