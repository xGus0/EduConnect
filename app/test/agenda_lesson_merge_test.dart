import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/screens/agenda_screen.dart';
import 'package:educonnect/services/quimica_data.dart';

// A grade real da turma tem aulas geminadas da mesma disciplina separadas por
// 1 minuto (07:40-08:39, 08:40-09:39). Antes da correção a lista do dia abria
// uma linha por período e o dia ficava com 8 linhas em vez de 4 blocos.

Future<void> _pumpDia(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(MaterialApp(
    home: AgendaScreen(now: () => DateTime(2026, 10, 26, 9)),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('aulas geminadas da mesma disciplina viram uma linha só',
      (tester) async {
    await _pumpDia(tester);

    // Segunda 26/10: MATEMÁTICA II 07:40-08:39 + 08:40-09:39.
    expect(find.textContaining('07:40 - 09:39'), findsOneWidget);
    expect(find.textContaining('07:40 - 08:39'), findsNothing);
    expect(find.text('MATEMÁTICA II'), findsOneWidget);

    // FÍSICA II 10:00-10:59 + 11:00-12:00 também fecha um bloco contínuo.
    expect(find.textContaining('10:00 - 12:00'), findsOneWidget);
  });

  testWidgets('intervalo separa blocos e disciplinas diferentes não fundem',
      (tester) async {
    await _pumpDia(tester);

    // QUÍMICA ORGÂNICA 13:30-14:29 + 14:30-15:29 funde...
    expect(find.textContaining('13:30 - 15:29'), findsOneWidget);
    // ...mas FÍSICO-QUÍMICA só começa 15:50, depois do intervalo.
    expect(find.textContaining('15:50 - 17:50'), findsOneWidget);
  });

  test('mergeConsecutive agrupa por disciplina e respeita o intervalo', () {
    final groups = AgendaEventBuilder.mergeConsecutive(const [
      ClassSlot(
          dayOfWeek: 'segunda-feira',
          startTime: '07:40',
          endTime: '08:39',
          subjectName: 'A',
          subjectSigla: 'A',
          teacherName: 'T',
          room: 'S'),
      ClassSlot(
          dayOfWeek: 'segunda-feira',
          startTime: '08:40',
          endTime: '09:39',
          subjectName: 'A',
          subjectSigla: 'A',
          teacherName: 'T',
          room: 'S'),
      ClassSlot(
          dayOfWeek: 'segunda-feira',
          startTime: '10:00',
          endTime: '10:59',
          subjectName: 'B',
          subjectSigla: 'B',
          teacherName: 'T',
          room: 'S'),
      ClassSlot(
          dayOfWeek: 'segunda-feira',
          startTime: '11:00',
          endTime: '12:00',
          subjectName: 'A',
          subjectSigla: 'A',
          teacherName: 'T',
          room: 'S'),
    ]);

    expect(groups.length, 3);
    expect(groups.first.length, 2);
    expect(groups[1].single.subjectName, 'B');
    expect(groups.last.single.subjectName, 'A');
  });
}
