import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:educonnect/screens/agenda_screen.dart';
import 'package:educonnect/services/academic_calendar_catalog.dart';
import 'package:educonnect/models/calendar_event.dart';
import 'package:educonnect/widgets/agenda_event_presentation.dart';

CalendarEvent event(String title, {String description = ''}) => CalendarEvent(
    id: 'fixture',
    roomId: 'fixture-room',
    title: title,
    description: description,
    kind: 'avaliacao',
    allDay: true,
    timezone: 'America/Fortaleza',
    status: 'published',
    version: 2,
    sourceKey: 'fixture:source');

void main() {
  testWidgets(
      'weekly UI shows assessment content instead of redundant metadata',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final source = CalendarEvent(
        id: 'fixture',
        roomId: AcademicCalendarCatalog.defaultRoomId,
        title: "BIOLOGIA II: Avaliação 'AP2'",
        description: 'Avaliação (avaliacao) de BIOLOGIA II - Turma 2 Química',
        kind: 'avaliacao',
        allDay: true,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 1,
        sourceKey: 'fixture:source',
        startDate: DateTime(2026, 10, 28),
        endDateExclusive: DateTime(2026, 10, 29));
    await tester.pumpWidget(MaterialApp(
        home: AgendaScreen(
      now: () => DateTime.utc(2026, 10, 28, 12),
      eventsLoader: (_) async => CalendarFetchResult(
          events: [source],
          sourceState: CalendarSourceState.authoritativeRemote),
    )));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Avaliação · BIOLOGIA II'), 250,
        scrollable: find
            .descendant(
                of: find.byType(ListView).first,
                matching: find.byType(Scrollable))
            .first);
    expect(find.text('AP2'), findsOneWidget);
    await tester.tap(find.text('Semana'));
    await tester.pumpAndSettle();
    expect(
        find.byWidgetPredicate((w) =>
            w is RichText && w.text.toPlainText() == 'AP2  ·  BIOLOGIA II'),
        findsOneWidget);
    expect(find.textContaining('(avaliacao)'), findsNothing);
    expect(source.sourceKey, 'fixture:source');
  });
  test('assessment display removes only redundant source wrapper', () {
    final source = event("BIOLOGIA II: Avaliação 'AP2'",
        description: 'Avaliação (avaliacao) de BIOLOGIA II - Turma 2 Química');
    final display = AgendaEventPresentation.assessment(source,
        subjects: ['BIOLOGIA II'], roomName: '2 Química');
    expect(display.title, 'AP2');
    expect(display.subject, 'BIOLOGIA II');
    expect(source.title, "BIOLOGIA II: Avaliação 'AP2'");
    expect(source.sourceKey, 'fixture:source');
    expect(source.isImported, isTrue);
    expect(source.status, 'published');
  });
  test('ambiguous titles and meaningful content are preserved', () {
    for (final title in [
      'Encontro: Química e sociedade',
      'Prova 1.2 Gases Ideais: capítulos 1 a 8'
    ]) {
      final display = AgendaEventPresentation.assessment(event(title),
          subjects: ['BIOLOGIA II']);
      expect(display.title, title);
      expect(display.subject, isNull);
    }
    final display = AgendaEventPresentation.assessment(
        event('BIOLOGIA II: AP2',
            description: 'Capítulos 1–8; entregar relatório'),
        subjects: ['BIOLOGIA II']);
    expect(display.title, 'AP2');
  });
}
