import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:educonnect/models/classroom.dart';
import 'package:educonnect/models/subject.dart';
import 'package:educonnect/widgets/classroom_card.dart';
import 'package:educonnect/widgets/subject_card.dart';
import 'package:educonnect/theme/app_theme.dart';

void main() {
  const fullRoom = Classroom(
    id: 'room-chem-2',
    name: '2 Química',
    period: 'Ano Letivo 2026',
    studentCount: 32,
    accentColor: Colors.teal,
    teacherName: 'Maria Silva',
    roomCode: 'SALA 11 B1',
    subjectCount: 16,
    status: 'Turma Ativa',
  );

  const testSubject = Subject(
    id: 'sub-quimica',
    name: 'Química Orgânica',
    teacherName: 'Prof. Carlos',
    progress: 0.75,
    color: Colors.amber,
    icon: Icons.book_outlined,
    roomCode: 'Lab 2',
    weeklyClasses: 4,
  );

  group('ClassroomCard tests', () {
    testWidgets('ClassroomCard renders full room details in standard mode',
        (tester) async {
      var tapped = false;

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: ClassroomCard(
            classroom: fullRoom,
            onTap: () => tapped = true,
          ),
        ),
      ));

      expect(find.text('2 Química'), findsOneWidget);
      expect(find.text('Turma Ativa'), findsNothing);
      expect(find.text('SALA 11 B1'), findsNothing);
      expect(find.text('16 disciplinas'), findsOneWidget);
      expect(find.text('Ano Letivo 2026'), findsOneWidget);
      expect(find.text('32 alunos'), findsOneWidget);
      expect(find.text('Prof. Maria Silva'), findsOneWidget);
      expect(find.byIcon(LucideIcons.flaskConical), findsOneWidget);
      expect(find.byIcon(LucideIcons.chevronRight), findsOneWidget);

      await tester.tap(find.byType(ClassroomCard));
      expect(tapped, isTrue);
    });

    testWidgets('ClassroomCard resolves thematic icons based on room name',
        (tester) async {
      const quimica = Classroom(
        id: '1',
        name: '2 Química Matutino',
        period: 'Manhã',
        studentCount: 20,
        accentColor: Colors.blue,
        teacherName: '',
      );
      const info = Classroom(
        id: '2',
        name: '3 Informática Vespertino',
        period: 'Tarde',
        studentCount: 25,
        accentColor: Colors.cyan,
        teacherName: '',
      );
      const bio = Classroom(
        id: '3',
        name: 'Biologia Noturno',
        period: 'Noite',
        studentCount: 15,
        accentColor: Colors.green,
        teacherName: '',
      );
      const geral = Classroom(
        id: '4',
        name: 'Ensino Médio 1A',
        period: 'Integral',
        studentCount: 30,
        accentColor: Colors.purple,
        teacherName: '',
      );

      expect(ClassroomCard.resolveIcon(quimica.name), LucideIcons.flaskConical);
      expect(ClassroomCard.resolveIcon(info.name), LucideIcons.code);
      expect(ClassroomCard.resolveIcon(bio.name), LucideIcons.dna);
      expect(ClassroomCard.resolveIcon(geral.name), LucideIcons.graduationCap);
    });

    testWidgets('ClassroomCard compact mode renders cleanly', (tester) async {
      var tapped = false;

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: ClassroomCard(
            classroom: fullRoom,
            isCompact: true,
            onTap: () => tapped = true,
          ),
        ),
      ));

      expect(find.text('2 Química'), findsOneWidget);
      expect(find.text('Ano Letivo 2026'), findsOneWidget);
      expect(find.textContaining('SALA 11'), findsNothing);
      expect(find.byIcon(LucideIcons.flaskConical), findsOneWidget);
      expect(find.byIcon(LucideIcons.chevronRight), findsOneWidget);

      await tester.tap(find.byType(ClassroomCard));
      expect(tapped, isTrue);
    });

    testWidgets('ClassroomCard handles minimal fields without crashing',
        (tester) async {
      const minimalRoom = Classroom(
        id: 'min-1',
        name: '1 Ano B',
        period: '',
        studentCount: 0,
        accentColor: Colors.transparent,
        teacherName: '',
        roomCode: '',
        subjectCount: 0,
        status: '',
      );

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: const Scaffold(
          body: ClassroomCard(classroom: minimalRoom),
        ),
      ));

      expect(find.text('1 Ano B'), findsOneWidget);
      expect(find.byIcon(LucideIcons.chevronRight), findsNothing);
      expect(find.byIcon(LucideIcons.mapPin), findsNothing);
      expect(find.byIcon(LucideIcons.layers), findsNothing);
    });

    testWidgets('ClassroomCard includes accessible Semantics', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: ClassroomCard(
            classroom: fullRoom,
            onTap: () {},
          ),
        ),
      ));

      final semantics = tester.getSemantics(find.byType(ClassroomCard));
      expect(semantics.label, contains('2 Química'));
      expect(semantics.label, contains('SALA 11 B1'));
      expect(semantics.label, contains('16 disciplinas'));
    });

    testWidgets('ClassroomCard renders in both Light and Dark themes',
        (tester) async {
      for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        await tester.pumpWidget(MaterialApp(
          theme: theme,
          home: const Scaffold(
            body: ClassroomCard(classroom: fullRoom),
          ),
        ));
        expect(find.text('2 Química'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('SubjectCard tests', () {
    testWidgets('SubjectCard renders name, teacher, and responds to tap',
        (tester) async {
      var tapped = false;

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: SubjectCard(
            subject: testSubject,
            onTap: () => tapped = true,
          ),
        ),
      ));

      expect(find.text('Química Orgânica'), findsOneWidget);
      expect(find.text('Prof. Carlos'), findsOneWidget);
      expect(find.byIcon(LucideIcons.flaskConical), findsOneWidget);
      expect(find.byIcon(LucideIcons.chevronRight), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      await tester.tap(find.byType(SubjectCard));
      expect(tapped, isTrue);
    });

    testWidgets('SubjectCard resolves thematic icons according to subject name',
        (tester) async {
      const fis = Subject(
        id: '1',
        name: 'Física Clássica',
        teacherName: '',
        progress: 0,
        color: Colors.transparent,
        icon: Icons.book_outlined,
      );
      const mat = Subject(
        id: '2',
        name: 'Matemática e Funções',
        teacherName: '',
        progress: 0,
        color: Colors.transparent,
        icon: Icons.book_outlined,
      );
      const hist = Subject(
        id: '3',
        name: 'História Contemporânea',
        teacherName: '',
        progress: 0,
        color: Colors.transparent,
        icon: Icons.book_outlined,
      );
      const bio = Subject(
        id: '4',
        name: 'Biologia Molecular',
        teacherName: '',
        progress: 0,
        color: Colors.transparent,
        icon: Icons.book_outlined,
      );

      expect(SubjectCard.resolveIcon(fis), LucideIcons.atom);
      expect(SubjectCard.resolveIcon(mat), LucideIcons.calculator);
      expect(SubjectCard.resolveIcon(hist), LucideIcons.landmark);
      expect(SubjectCard.resolveIcon(bio), LucideIcons.dna);
    });

    testWidgets('SubjectCard displays room code when teacher is not specified',
        (tester) async {
      const noTeacher = Subject(
        id: 'sub-2',
        name: 'Geografia',
        teacherName: '',
        progress: 0,
        color: Colors.transparent,
        icon: Icons.book_outlined,
        roomCode: 'Sala 04',
      );

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: const Scaffold(
          body: SubjectCard(subject: noTeacher),
        ),
      ));

      expect(find.text('Geografia'), findsOneWidget);
      expect(find.text('Sala 04'), findsOneWidget);
      expect(find.byIcon(LucideIcons.globe), findsOneWidget);
    });

    testWidgets('SubjectCard includes accessible Semantics', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: SubjectCard(
            subject: testSubject,
            onTap: () {},
          ),
        ),
      ));

      final semantics = tester.getSemantics(find.byType(SubjectCard));
      expect(semantics.label, contains('Disciplina Química Orgânica'));
      expect(semantics.label, contains('professor Prof. Carlos'));
      expect(semantics.label, contains('75% concluído'));
    });
  });
}
