import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/models/classroom.dart';
import 'package:educonnect/screens/home_screen.dart';

void main() {
  const mockRoom = Classroom(
    id: 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c',
    name: '2 Química',
    period: '2026.1',
    studentCount: 30,
    accentColor: Color(0xFF6B4C9A),
    teacherName: 'Prof. Silva',
  );

  testWidgets('HomeScreen renders honest unavailable state when is_available is false',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        loadRooms: () async => [mockRoom],
        loadAttendanceSummary: (roomId, {accountId}) async => {
          'room_id': roomId,
          'por_disciplina': const <Map<String, dynamic>>[],
          'total': const <String, dynamic>{
            'aulas_dadas': 0,
            'aluno_aulas_total': 0,
            'presentes': 0,
            'ausentes': 0,
            'justificadas': 0,
            'frequencia_pct': null,
            'previstas_na_grade': 0,
          },
          'escopo': 'self',
          'is_available': false,
        },
      ),
    ));
    await tester.pumpAndSettle();

    // Spec 19 Parte C2: Never 91.5%, never 54/59 invented
    expect(find.textContaining('91.5%'), findsNothing);
    expect(find.textContaining('92% Geral'), findsNothing);
    expect(find.text('54'), findsNothing);
    expect(find.text('59'), findsNothing);
    expect(find.text('Frequência indisponível'), findsOneWidget);
    expect(find.text('Recarregar frequência'), findsOneWidget);
  });

  testWidgets('HomeScreen renders honest empty state when server returns confirmed 0 classes',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        loadRooms: () async => [mockRoom],
        loadAttendanceSummary: (roomId, {accountId}) async => {
          'room_id': roomId,
          'por_disciplina': const <Map<String, dynamic>>[],
          'total': const <String, dynamic>{
            'aulas_dadas': 0,
            'aluno_aulas_total': 0,
            'presentes': 0,
            'ausentes': 0,
            'justificadas': 0,
            'frequencia_pct': null,
            'previstas_na_grade': 0,
          },
          'escopo': 'self',
          'is_available': true,
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Nenhuma chamada registrada ainda'), findsOneWidget);
    expect(find.text('Abrir'), findsOneWidget);
  });

  testWidgets('HomeScreen renders Aluno-aulas label when room scope is used',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        loadRooms: () async => [mockRoom],
        loadAttendanceSummary: (roomId, {accountId}) async => {
          'room_id': roomId,
          'por_disciplina': const <Map<String, dynamic>>[],
          'total': const <String, dynamic>{
            'aulas_dadas': 4,
            'aluno_aulas_total': 80,
            'presentes': 72,
            'ausentes': 8,
            'justificadas': 0,
            'frequencia_pct': 90.0,
            'previstas_na_grade': 100,
          },
          'escopo': 'room',
          'is_available': true,
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Aluno-aulas'), findsOneWidget);
    expect(find.text('80'), findsOneWidget);
    expect(find.text('72'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    expect(find.text('90% Turma'), findsOneWidget);
  });
}
