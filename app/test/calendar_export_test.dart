import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/models/calendar_event.dart';
import 'package:educonnect/services/calendar_export.dart';

CalendarEvent sample(
        {String title = 'Química & laboratório',
        String status = 'published',
        bool allDay = true}) =>
    CalendarEvent(
      id: 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c',
      roomId: 'room-1',
      title: title,
      kind: 'avaliacao',
      allDay: allDay,
      timezone: 'America/Fortaleza',
      status: status,
      version: 1,
      startDate: DateTime(2026, 10, 6),
      endDateExclusive: DateTime(2026, 10, 7),
      startsAt: DateTime.utc(2026, 10, 6, 10, 40),
      endsAt: DateTime.utc(2026, 10, 6, 11, 39),
      description:
          'Não exportar dados pessoais que possam existir nesta descrição.',
    );

void main() {
  test('Google opens a distinct encoded all-day copy with an exclusive end',
      () {
    final uri = CalendarExport.googleUri(sample());
    expect(uri.host, 'calendar.google.com');
    expect(uri.queryParameters['action'], 'TEMPLATE');
    expect(uri.queryParameters['text'], 'Química & laboratório');
    expect(uri.queryParameters['dates'], '20261006/20261007');
    expect(uri.queryParameters['details'], isNot(contains('dados pessoais')));
  });

  test('timed Google copy uses UTC instants and refuses unpublished content',
      () {
    expect(
        CalendarExport.googleUri(sample(allDay: false))
            .queryParameters['dates'],
        '20261006T104000Z/20261006T113900Z');
    expect(() => CalendarExport.googleUri(sample(status: 'draft')),
        throwsArgumentError);
  });

  test(
      'ICS exports only published copies with CRLF, stable UID and exclusive end',
      () {
    final output = CalendarExport.ics(
      [sample(), sample(status: 'cancelled')],
      generatedAt: DateTime.utc(2026, 10, 1),
    );
    expect(output, startsWith('BEGIN:VCALENDAR\r\nVERSION:2.0\r\n'));
    expect(output, endsWith('END:VCALENDAR\r\n'));
    expect(output.split('BEGIN:VEVENT').length - 1, 1);
    expect(output, contains('DTSTART;VALUE=DATE:20261006\r\n'));
    expect(output, contains('DTEND;VALUE=DATE:20261007\r\n'));
    expect(output,
        contains('UID:b48bc65f-235b-4c3b-a95f-9d7d6aae330c@educonnect\r\n'));
    expect(output, isNot(contains('dados pessoais')));
  });

  test('ICS escapes untrusted text and folds without breaking UTF-8', () {
    final title =
        '${List.filled(70, 'Química').join(' ')}; linha, dois\nBEGIN:VEVENT';
    final output = CalendarExport.ics([sample(title: title)],
        generatedAt: DateTime.utc(2026, 10, 1));
    final lines = output.split('\r\n').where((line) => line.isNotEmpty);
    for (final line in lines) {
      expect(utf8.encode(line).length, lessThanOrEqualTo(75));
      expect(line, isNot(contains('\uFFFD')));
    }
    final unfolded = output.replaceAll('\r\n ', '');
    expect(unfolded, contains(r'\; linha\, dois\nBEGIN:VEVENT'));
    expect(lines.where((line) => line == 'BEGIN:VEVENT').length, 1);
  });
}
