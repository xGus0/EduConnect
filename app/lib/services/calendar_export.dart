import 'dart:convert';
import '../models/calendar_event.dart';

/// The caller must show a privacy/copy warning before opening an external URL.
class CalendarExport {
  CalendarExport._();

  static const copyWarning =
      'Será criada uma cópia. Alterações no EduConnect não atualizarão essa cópia. '
      'Os dados ficarão sujeitos ao compartilhamento da agenda escolhida.';

  static Uri googleUri(CalendarEvent event) {
    if (event.status != 'published') {
      throw ArgumentError('Somente eventos publicados podem ser exportados.');
    }
    final dates = event.allDay
        ? '${_date(event.startDate!)}/${_date(event.endDateExclusive!)}'
        : '${_instant(event.startsAt!)}/${_instant(event.endsAt!)}';
    return Uri.https('calendar.google.com', '/calendar/r/eventedit', {
      'action': 'TEMPLATE',
      'dates': dates,
      'stz': event.timezone,
      'etz': event.timezone,
      'text': event.title,
      'details':
          'Cópia de um evento do EduConnect. Consulte o aplicativo para atualizações.',
      if (event.location.isNotEmpty) 'location': event.location,
    });
  }

  static Uri createGoogleCalendarUri(CalendarEvent event) => googleUri(event);

  static String ics(Iterable<CalendarEvent> events, {DateTime? generatedAt}) {
    final lines = <String>[
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//EduConnect//Agenda//PT-BR',
      'CALSCALE:GREGORIAN'
    ];
    for (final event in events.where((item) => item.status == 'published')) {
      lines.addAll([
        'BEGIN:VEVENT',
        'UID:${_escape(event.id)}@educonnect',
        'DTSTAMP:${_instant(generatedAt ?? DateTime.now())}',
        if (event.allDay) ...[
          'DTSTART;VALUE=DATE:${_date(event.startDate!)}',
          'DTEND;VALUE=DATE:${_date(event.endDateExclusive!)}',
        ] else ...[
          'DTSTART:${_instant(event.startsAt!)}',
          'DTEND:${_instant(event.endsAt!)}',
        ],
        'SUMMARY:${_escape(event.title)}',
        'DESCRIPTION:Cópia do EduConnect. Consulte o aplicativo para atualizações.',
        if (event.location.isNotEmpty) 'LOCATION:${_escape(event.location)}',
        'CLASS:PRIVATE',
        'END:VEVENT',
      ]);
    }
    lines.add('END:VCALENDAR');
    return '${lines.map(_fold).join('\r\n')}\r\n';
  }

  static String exportIcs(List<CalendarEvent> events) => ics(events);

  static String _escape(String text) => text
      .replaceAll('\\', '\\\\')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll('\n', r'\n')
      .replaceAll(';', r'\;')
      .replaceAll(',', r'\,');

  static String _fold(String line) {
    final parts = <String>[];
    var current = '';
    var bytes = 0;
    for (final rune in line.runes) {
      final character = String.fromCharCode(rune);
      final length = utf8.encode(character).length;
      if (bytes + length > 75) {
        parts.add(current);
        current = ' ';
        bytes = 1;
      }
      current += character;
      bytes += length;
    }
    parts.add(current);
    return parts.join('\r\n');
  }

  static String _date(DateTime date) =>
      CalendarEvent.dateString(date).replaceAll('-', '');
  static String _instant(DateTime value) {
    final utc = value.toUtc();
    return '${_date(utc)}T'
        '${utc.hour.toString().padLeft(2, '0')}'
        '${utc.minute.toString().padLeft(2, '0')}'
        '${utc.second.toString().padLeft(2, '0')}Z';
  }
}
