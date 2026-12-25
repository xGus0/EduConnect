import 'package:educonnect/screens/agenda_screen.dart';
import 'package:educonnect/services/calendar_export.dart';
import 'package:educonnect/services/quimica_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'agenda exposes no .ics export action it cannot fulfil',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AgendaScreen()));
    await tester.pumpAndSettle();
    // O botão de exportação só existia para dizer "indisponível": foi removido.
    expect(find.byTooltip('Exportar Grade (.ics)'), findsNothing);
    expect(find.textContaining('exportada no formato'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('same-day upcoming and exact-start classes stay today', () {
    final slot = QuimicaData.weeklySlots.first;
    for (final now in [
      DateTime.utc(2026, 10, 5, 10),
      DateTime.utc(2026, 10, 5, 10, 40)
    ]) {
      final event = AgendaEventBuilder.slot(slot, now: now);
      expect(event.startsAt, DateTime.utc(2026, 10, 5, 10, 40));
      expect(event.endsAt, DateTime.utc(2026, 10, 5, 11, 39));
    }
  });

  test(
      'next class uses timed fields and moves an already started class to next week',
      () {
    final slot = QuimicaData.weeklySlots.first;
    // Monday 08:00 in Fortaleza, during the official 07:40–08:39 class.
    final now = DateTime.utc(2026, 10, 5, 11);
    final event = AgendaEventBuilder.slot(slot, now: now);
    expect(event.startsAt, DateTime.utc(2026, 10, 12, 10, 40));
    expect(event.endsAt, DateTime.utc(2026, 10, 12, 11, 39));
    expect(event.startDate, isNull);
    expect(CalendarExport.googleUri(event).queryParameters['dates'],
        '20261012T104000Z/20261012T113900Z');
    expect(CalendarExport.exportIcs([event]),
        contains('DTSTART:20261012T104000Z'));
  });
  test('official school ranges include the last day in 2026', () {
    for (final source
        in QuimicaData.schoolCalendar.where((e) => e.date.contains(' - '))) {
      final event = AgendaEventBuilder.school(source);
      final dates = source.date.split(' - ');
      DateTime parse(String value) {
        final parts = value.split('/').map(int.parse).toList();
        return DateTime(2026, parts[1], parts[0]);
      }

      expect(event.startDate, parse(dates.first));
      expect(event.endDateExclusive,
          parse(dates.last).add(const Duration(days: 1)));
    }
  });
  test('school export preserves the official event date, not today', () {
    final source = QuimicaData.schoolCalendar.first;
    final event = AgendaEventBuilder.school(source);
    expect(event.startDate, DateTime(2026, 2, 4));
    expect(event.endDateExclusive, DateTime(2026, 2, 5));
    expect(CalendarExport.googleUri(event).queryParameters['dates'],
        '20260204/20260205');
  });
}
