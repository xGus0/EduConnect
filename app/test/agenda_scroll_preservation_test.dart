import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/screens/agenda_screen.dart';
import 'package:educonnect/models/calendar_event.dart';
import 'package:educonnect/services/academic_calendar_catalog.dart';

Future<void> pumpAgenda(WidgetTester tester) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(bottom: 80);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPadding);
  final event = CalendarEvent(
      id: 'fixture',
      roomId: AcademicCalendarCatalog.defaultRoomId,
      title: 'Último evento de sábado',
      kind: 'evento',
      allDay: true,
      timezone: 'America/Fortaleza',
      status: 'published',
      version: 1,
      sourceKey: 'fixture:import',
      startDate: DateTime(2026, 10, 10),
      endDateExclusive: DateTime(2026, 10, 11));
  await tester.pumpWidget(MaterialApp(
      home: AgendaScreen(
    now: () => DateTime.utc(2026, 10, 5, 10),
    eventsLoader: (_) async => CalendarFetchResult(
        events: [event], sourceState: CalendarSourceState.authoritativeRemote),
  )));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
      'last weekly block respects effective system inset and week survives detail',
      (tester) async {
    await pumpAgenda(tester);
    await tester.tap(find.text('Semana'));
    await tester.pumpAndSettle();
    final scroll = find.byType(Scrollable).last;
    await tester.drag(scroll, const Offset(0, -3000));
    await tester.pumpAndSettle();
    final last = find.byWidgetPredicate((w) =>
        w is RichText && w.text.toPlainText() == 'Último evento de sábado');
    expect(last.hitTestable(), findsOneWidget);
    expect(tester.getRect(last).bottom, lessThanOrEqualTo(560));
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(find.text('Detalhes do evento na Agenda'), findsOneWidget);
    await tester.tap(find.byTooltip('Fechar'));
    await tester.pumpAndSettle();
    expect(find.text('Semana de 05/10 a 10/10'), findsOneWidget);
    expect(last.hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Próxima semana'));
    await tester.pumpAndSettle();
    expect(find.text('Semana de 12/10 a 17/10'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('last timetable row stays above system inset', (tester) async {
    await pumpAgenda(tester);
    final last = find.textContaining('15:50 - 17:50');
    await tester.scrollUntilVisible(last, 300,
        scrollable: find
            .descendant(
                of: find.byType(ListView).first,
                matching: find.byType(Scrollable))
            .first);
    await tester.pumpAndSettle();
    expect(last.hitTestable(), findsOneWidget);
    expect(tester.getRect(last).bottom, lessThanOrEqualTo(560));
    expect(tester.takeException(), isNull);
  });
}
