import 'package:educonnect/screens/agenda_screen.dart';
import 'package:educonnect/services/quimica_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('small calendar shows today count and classes in $brightness',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: AgendaScreen(now: () => DateTime.utc(2026, 10, 5, 11))));
      expect(find.text('7 aulas restantes hoje'), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(find.text('MATEMÁTICA II'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }
  test('remaining lessons count not-yet-started slots today, not free periods',
      () {
    expect(AgendaEventBuilder.remainingToday(DateTime.utc(2026, 10, 5, 10)), 8);
    expect(AgendaEventBuilder.remainingToday(DateTime.utc(2026, 10, 5, 11)), 7);
    expect(AgendaEventBuilder.remainingToday(DateTime.utc(2026, 10, 5, 23)), 0);
    expect(AgendaEventBuilder.classesOn(DateTime(2026, 10, 12)), isEmpty);
    expect(AgendaEventBuilder.classesOn(DateTime(2026, 7, 1)), isEmpty);
    expect(AgendaEventBuilder.classesOn(DateTime(2027, 10, 5)), isEmpty);
    expect(AgendaEventBuilder.classesOn(DateTime(2026, 8, 15)).length, 8);
  });
  testWidgets('opens present Fortaleza month in seven columns and navigates',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: AgendaScreen(now: () => DateTime.utc(2026, 10, 1, 1))));
    expect(find.text('Setembro 2026'), findsOneWidget);
    expect(find.text('Dom'), findsOneWidget);
    expect(find.text('Sáb'), findsOneWidget);
    final grid =
        tester.widget<GridView>(find.byKey(const ValueKey('month-grid')));
    expect(
        (grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount,
        7);
    await tester.tap(find.byTooltip('Próximo mês'));
    await tester.pumpAndSettle();
    expect(find.text('Outubro 2026'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('day-2026-10-05')));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('05/10/2026'), findsOneWidget);
    expect(find.text('Término da 3ª Etapa (N3)'), findsOneWidget);
  });
  test('assessment ISO date is exported on its actual day, never today', () {
    const source = AcademicAssessment(
        date: '2026-10-05',
        subjectName: 'Química',
        type: 'Prova',
        description: 'Avaliação');
    final event = AgendaEventBuilder.assessment(source);
    expect(event.startDate, DateTime(2026, 10, 5));
    expect(event.endDateExclusive, DateTime(2026, 10, 6));
  });
}
