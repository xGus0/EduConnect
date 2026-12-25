import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/models/calendar_event.dart';

void main() {
  test('a date-only event retains its local dates and exclusive end', () {
    final event = CalendarEvent.fromJson({
      'id': 'event-1',
      'room_id': 'room-1',
      'title': 'Avaliação de Química',
      'kind': 'avaliacao',
      'all_day': true,
      'start_date': '2026-10-06',
      'end_date_exclusive': '2026-10-07',
      'timezone': 'America/Fortaleza',
      'status': 'published',
      'version': 1,
    });
    expect(event.startDate, DateTime(2026, 10, 6));
    expect(event.endDateExclusive, DateTime(2026, 10, 7));
    expect(event.startsAt, isNull);
    expect(event.allDay, isTrue);
    expect(event.toUpsertJson()['start_date'], '2026-10-06');
  });

  test('toBackendEventPayload strictly adheres to date-only schema', () {
    final event = CalendarEvent(
      id: 'event-1',
      roomId: 'room-1',
      title: 'Prova de Biologia',
      description: 'Capítulo 4',
      kind: 'avaliacao',
      allDay: true,
      timezone: 'America/Fortaleza',
      location: 'Sala 12',
      status: 'published',
      version: 1,
      startDate: DateTime(2026, 10, 15),
      endDateExclusive: DateTime(2026, 10, 16),
      subjectId: 'sub-uuid-1',
    );

    final payload = event.toBackendEventPayload();
    expect(payload['id'], 'event-1');
    expect(payload['subject_id'], 'sub-uuid-1');
    expect(payload['title'], 'Prova de Biologia');
    expect(payload['description'], 'Capítulo 4');
    expect(payload['kind'], 'avaliacao');
    expect(payload['all_day'], isTrue);
    expect(payload['timezone'], 'America/Fortaleza');
    expect(payload['location'], 'Sala 12');
    expect(payload['status'], 'published');
    expect(payload['start_date'], '2026-10-15');
    expect(payload['end_date_exclusive'], '2026-10-16');

    // Strict validator expectations: NEVER include room_id or expected_version in inner event,
    // and NEVER include timed fields in date-only event.
    expect(payload.containsKey('room_id'), isFalse);
    expect(payload.containsKey('expected_version'), isFalse);
    expect(payload.containsKey('starts_at'), isFalse);
    expect(payload.containsKey('ends_at'), isFalse);
  });

  test('toBackendEventPayload strictly adheres to timed schema', () {
    final event = CalendarEvent(
      id: '',
      roomId: 'room-1',
      title: 'Palestra de Abertura',
      description: 'Auditório Principal',
      kind: 'evento',
      allDay: false,
      timezone: 'America/Fortaleza',
      location: 'Auditório',
      status: 'published',
      version: 1,
      startsAt: DateTime.utc(2026, 10, 20, 13, 0),
      endsAt: DateTime.utc(2026, 10, 20, 15, 0),
    );

    final payload = event.toBackendEventPayload();
    expect(payload.containsKey('id'), isFalse); // Empty id omitted on creation
    expect(payload['subject_id'], isNull);
    expect(payload['title'], 'Palestra de Abertura');
    expect(payload['all_day'], isFalse);
    expect(payload['starts_at'], '2026-10-20T13:00:00.000Z');
    expect(payload['ends_at'], '2026-10-20T15:00:00.000Z');

    // Strict validator expectations: NEVER include date-only fields in timed event.
    expect(payload.containsKey('start_date'), isFalse);
    expect(payload.containsKey('end_date_exclusive'), isFalse);
    expect(payload.containsKey('room_id'), isFalse);
    expect(payload.containsKey('expected_version'), isFalse);
  });

  test('envelopes match backend coordinate contracts', () {
    final upsertEnv = CalendarEvent.buildUpsertEnvelope(
      roomId: 'room-abc',
      event: {'title': 'Evento Teste'},
      expectedVersion: 2,
      requestId: 'req-001',
      publishNotice: true,
    );
    expect(upsertEnv['action'], 'upsert_event');
    expect(upsertEnv['room_id'], 'room-abc');
    expect(upsertEnv['expected_version'], 2);
    expect(upsertEnv['request_id'], 'req-001');
    expect(upsertEnv['publish_notice'], isTrue);
    expect(upsertEnv['event'], {'title': 'Evento Teste'});

    final cancelEnv = CalendarEvent.buildCancelEnvelope(
      roomId: 'room-abc',
      eventId: 'evt-001',
      subjectId: 'sub-001',
      expectedVersion: 3,
      requestId: 'req-002',
    );
    expect(cancelEnv['action'], 'cancel_event');
    expect(cancelEnv['room_id'], 'room-abc');
    expect(cancelEnv['event_id'], 'evt-001');
    expect(cancelEnv['subject_id'], 'sub-001');
    expect(cancelEnv['expected_version'], 3);
    expect(cancelEnv['request_id'], 'req-002');
  });

  test('isImported distinguishes Classroom/sync items from manual items', () {
    const manualEvent = CalendarEvent(
      id: 'm1',
      roomId: 'room-1',
      title: 'Manual',
      kind: 'evento',
      allDay: true,
      timezone: 'America/Fortaleza',
      status: 'published',
      version: 1,
    );
    expect(manualEvent.isImported, isFalse);

    const classroomEvent = CalendarEvent(
      id: 'c1',
      roomId: 'room-1',
      title: 'Classroom item',
      kind: 'atividade',
      allDay: true,
      timezone: 'America/Fortaleza',
      status: 'published',
      version: 1,
      sourceMeta: {'source': 'classroom', 'source_key': 'abc'},
    );
    expect(classroomEvent.isImported, isTrue);

    const fallbackEvent = CalendarEvent(
      id: 'h1',
      roomId: 'room-1',
      title: 'Histórico',
      kind: 'academico',
      allDay: true,
      timezone: 'America/Fortaleza',
      status: 'published',
      version: 1,
      sourceMeta: {'is_historical_fallback': true},
    );
    expect(fallbackEvent.isImported, isTrue);
  });

  test('fromJson preserves root source_key and marks isImported even with empty sourceMeta', () {
    final event = CalendarEvent.fromJson({
      'id': 'c-sync-1',
      'room_id': 'room-1',
      'title': 'Tarefa Sincronizada',
      'kind': 'atividade',
      'all_day': true,
      'timezone': 'America/Fortaleza',
      'status': 'published',
      'version': 1,
      'start_date': '2026-11-01',
      'end_date_exclusive': '2026-11-02',
      'source_key': 'classroom:course_1:work_2',
      'source_meta': <String, dynamic>{},
    });

    expect(event.sourceKey, 'classroom:course_1:work_2');
    expect(event.isImported, isTrue);
  });
}
