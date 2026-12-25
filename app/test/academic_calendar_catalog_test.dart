import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/models/calendar_event.dart';
import 'package:educonnect/services/academic_calendar_catalog.dart';
import 'package:educonnect/services/room_catalog.dart';
import 'package:educonnect/screens/agenda_screen.dart';

void main() {
  const roomId = 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c';

  group('AcademicCalendarCatalog unit tests (RED phase)', () {
    test('default request supplies bounded real date range', () async {
      await AcademicCalendarCatalog.loadEvents(roomId: roomId, request: (action, payload) async {
        expect(payload['start_date'], isA<String>());
        expect(payload['end_date'], isA<String>());
        final width = DateTime.parse(payload['end_date'] as String).difference(DateTime.parse(payload['start_date'] as String)).inDays;
        expect(width, inInclusiveRange(1, 93));
        return {'events': [], 'capabilities': {'can_read': true}, 'next_cursor': null, 'total_count': 0};
      });
    });
    test('missing capabilities cannot become authoritative empty', () async {
      final result = await AcademicCalendarCatalog.loadEvents(roomId: 'other-room', request: (_, __) async => {'events': [], 'next_cursor': null, 'total_count': 0});
      expect(result.isError, isTrue);
      expect(result.events, isEmpty);
    });
    test('cursor loop is an error, not truncated success', () async {
      final result = await AcademicCalendarCatalog.loadEvents(roomId: 'other-room', request: (_, __) async => {'events': [], 'capabilities': {'can_read': true}, 'next_cursor': 'loop', 'total_count': 5});
      expect(result.isError, isTrue);
    });
    test('fetches published events with pagination and filters out non-published or different room', () async {
      int callCount = 0;
      Future<Map<String, dynamic>> mockRequest(String action, Map<String, dynamic> payload) async {
        callCount++;
        expect(action, 'list_events');
        expect(payload['room_id'], roomId);

        if (payload['cursor'] == null) {
          return {
            'events': [
              {
                'id': 'evt-1',
                'room_id': roomId,
                'subject_id': '02cc9e87-97c0-449c-9bd6-3f798f5889c7',
                'title': 'QUÍMICA INORGÂNICA: Avaliação 1',
                'description': 'Prova Teórica 1',
                'kind': 'avaliacao',
                'all_day': true,
                'timezone': 'America/Fortaleza',
                'location': 'SALA 11 B1',
                'status': 'published',
                'version': 1,
                'start_date': '2026-03-10',
                'end_date_exclusive': '2026-03-11',
              },
              {
                // Draft event - should be filtered out
                'id': 'evt-draft',
                'room_id': roomId,
                'subject_id': '02cc9e87-97c0-449c-9bd6-3f798f5889c7',
                'title': 'Rascunho não aprovado',
                'description': 'Draft',
                'kind': 'avaliacao',
                'all_day': true,
                'timezone': 'America/Fortaleza',
                'location': 'SALA 11 B1',
                'status': 'draft',
                'version': 1,
                'start_date': '2026-03-12',
                'end_date_exclusive': '2026-03-13',
              },
              {
                // Other room event - should be filtered out
                'id': 'evt-other-room',
                'room_id': '00000000-0000-0000-0000-000000000000',
                'subject_id': null,
                'title': 'Evento de outra sala',
                'description': '',
                'kind': 'academico',
                'all_day': true,
                'timezone': 'America/Fortaleza',
                'location': '',
                'status': 'published',
                'version': 1,
                'start_date': '2026-03-15',
                'end_date_exclusive': '2026-03-16',
              },
            ],
            'total_count': 3,
            'next_cursor': 'offset:50',
            'capabilities': {'can_read': true},
          };
        } else {
          return {
            'events': [
              {
                // General exam (subject_id == null)
                'id': 'evt-2',
                'room_id': roomId,
                'subject_id': null,
                'title': 'Exames Finais do Semestre',
                'description': 'Período Geral de Provas Finais',
                'kind': 'avaliacao',
                'all_day': true,
                'timezone': 'America/Fortaleza',
                'location': 'Campus IFCE',
                'status': 'published',
                'version': 1,
                'start_date': '2026-12-18',
                'end_date_exclusive': '2026-12-23',
              },
            ],
            'total_count': 2,
            'next_cursor': null,
            'capabilities': {'can_read': true},
          };
        }
      }

      final result = await AcademicCalendarCatalog.loadEvents(
        roomId: roomId,
        request: mockRequest,
      );

      expect(callCount, 2);
      expect(result.isAuthoritative, isTrue);
      expect(result.isAuthoritativeEmpty, isFalse);
      expect(result.events.length, 2);
      expect(result.events[0].id, 'evt-1');
      expect(result.events[0].subjectId, '02cc9e87-97c0-449c-9bd6-3f798f5889c7');
      expect(result.events[1].id, 'evt-2');
      expect(result.events[1].subjectId, isNull);
    });

    test('authoritative empty: backend returns empty list and catalog does NOT inject duplicates or historical snapshot', () async {
      Future<Map<String, dynamic>> mockEmptyRequest(String action, Map<String, dynamic> payload) async {
        return {
          'events': [],
          'total_count': 0,
          'next_cursor': null,
          'capabilities': {'can_read': true},
        };
      }

      final result = await AcademicCalendarCatalog.loadEvents(
        roomId: roomId,
        request: mockEmptyRequest,
      );

      expect(result.isAuthoritative, isTrue);
      expect(result.isAuthoritativeEmpty, isTrue);
      expect(result.events, isEmpty);
      expect(result.isOfflineFallback, isFalse);
    });

    test('offline fallback: when network error occurs, provides distinct offline fallback state', () async {
      Future<Map<String, dynamic>> mockFailingRequest(String action, Map<String, dynamic> payload) async {
        throw Exception('Network unreachable / offline');
      }

      final result = await AcademicCalendarCatalog.loadEvents(
        roomId: roomId,
        request: mockFailingRequest,
      );

      expect(result.isAuthoritative, isFalse);
      expect(result.isOfflineFallback, isTrue);
      expect(result.isOffline, isTrue);
      expect(result.events.isNotEmpty, isTrue);
    });

    test('capabilities failure returns distinct error state', () async {
      Future<Map<String, dynamic>> mockUnauthorizedRequest(String action, Map<String, dynamic> payload) async {
        return {
          'events': [],
          'total_count': 0,
          'next_cursor': null,
          'capabilities': {'can_read': false},
        };
      }

      final result = await AcademicCalendarCatalog.loadEvents(
        roomId: roomId,
        request: mockUnauthorizedRequest,
      );

      expect(result.isError, isTrue);
      expect(result.errorMessage, contains('permissão'));
    });

    test('multi-day half-open exclusive intervals are handled correctly', () {
      final event = CalendarEvent(
        id: 'recesso-1',
        roomId: roomId,
        title: 'Recesso Escolar',
        kind: 'recesso',
        allDay: true,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 1,
        startDate: DateTime(2026, 6, 22),
        endDateExclusive: DateTime(2026, 8, 1),
      );

      expect(AcademicCalendarCatalog.isEventOnDay(event, DateTime(2026, 6, 21)), isFalse);
      expect(AcademicCalendarCatalog.isEventOnDay(event, DateTime(2026, 6, 22)), isTrue);
      expect(AcademicCalendarCatalog.isEventOnDay(event, DateTime(2026, 7, 15)), isTrue);
      expect(AcademicCalendarCatalog.isEventOnDay(event, DateTime(2026, 7, 31)), isTrue);
      expect(AcademicCalendarCatalog.isEventOnDay(event, DateTime(2026, 8, 1)), isFalse);
    });

    test('timed event ending at midnight Fortaleza belongs only to prior day (half-open)', () {
      // 2026-11-02 19:00:00 to 2026-11-03 00:00:00 America/Fortaleza (UTC-3)
      // In UTC: 2026-11-02 22:00:00Z to 2026-11-03 03:00:00Z
      final event = CalendarEvent(
        id: 'timed-midnight-1',
        roomId: roomId,
        title: 'Reunião Noturna',
        kind: 'evento',
        allDay: false,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 1,
        startsAt: DateTime.utc(2026, 11, 2, 22),
        endsAt: DateTime.utc(2026, 11, 3, 3),
      );

      expect(AcademicCalendarCatalog.isEventOnDay(event, DateTime(2026, 11, 1)), isFalse);
      expect(AcademicCalendarCatalog.isEventOnDay(event, DateTime(2026, 11, 2)), isTrue);
      expect(AcademicCalendarCatalog.isEventOnDay(event, DateTime(2026, 11, 3)), isFalse);
    });

    test('upsertEvent builds exact envelope and validates returned ACK', () async {
      final newEvent = CalendarEvent(
        id: '',
        roomId: roomId,
        title: 'Nova Avaliação',
        description: 'Capítulo 1 a 3',
        kind: 'avaliacao',
        allDay: true,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 1,
        startDate: DateTime(2026, 11, 10),
        endDateExclusive: DateTime(2026, 11, 11),
        subjectId: '02cc9e87-97c0-449c-9bd6-3f798f5889c7',
      );

      final result = await AcademicCalendarCatalog.upsertEvent(
        roomId: roomId,
        event: newEvent,
        expectedVersion: null,
        requestId: 'req-add-01',
        publishNotice: true,
        request: (action, payload) async {
          expect(action, 'upsert_event');
          expect(payload['action'], 'upsert_event');
          expect(payload['room_id'], roomId);
          expect(payload['expected_version'], isNull);
          expect(payload['request_id'], 'req-add-01');
          expect(payload['publish_notice'], isTrue);

          final inner = payload['event'] as Map<String, dynamic>;
          expect(inner.containsKey('id'), isFalse);
          expect(inner.containsKey('room_id'), isFalse);
          expect(inner.containsKey('expected_version'), isFalse);
          expect(inner['title'], 'Nova Avaliação');
          expect(inner['start_date'], '2026-11-10');
          expect(inner['end_date_exclusive'], '2026-11-11');

          return {
            'event': {
              'id': 'saved-uuid-123',
              'room_id': roomId,
              'subject_id': '02cc9e87-97c0-449c-9bd6-3f798f5889c7',
              'title': 'Nova Avaliação',
              'description': 'Capítulo 1 a 3',
              'kind': 'avaliacao',
              'all_day': true,
              'timezone': 'America/Fortaleza',
              'location': '',
              'status': 'published',
              'version': 1,
              'start_date': '2026-11-10',
              'end_date_exclusive': '2026-11-11',
            }
          };
        },
      );

      expect(result.isSuccess, isTrue);
      expect(result.event?.id, 'saved-uuid-123');
      expect(result.event?.version, 1);
    });

    test('cancelEvent builds cancel envelope and validates cancelled status', () async {
      final result = await AcademicCalendarCatalog.cancelEvent(
        roomId: roomId,
        eventId: 'saved-uuid-123',
        subjectId: '02cc9e87-97c0-449c-9bd6-3f798f5889c7',
        expectedVersion: 1,
        requestId: 'req-cancel-01',
        request: (action, payload) async {
          expect(action, 'cancel_event');
          expect(payload['action'], 'cancel_event');
          expect(payload['room_id'], roomId);
          expect(payload['event_id'], 'saved-uuid-123');
          expect(payload['subject_id'], '02cc9e87-97c0-449c-9bd6-3f798f5889c7');
          expect(payload['expected_version'], 1);
          expect(payload['request_id'], 'req-cancel-01');

          return {
            'event': {
              'id': 'saved-uuid-123',
              'room_id': roomId,
              'subject_id': '02cc9e87-97c0-449c-9bd6-3f798f5889c7',
              'title': 'Nova Avaliação',
              'description': '',
              'kind': 'avaliacao',
              'all_day': true,
              'timezone': 'America/Fortaleza',
              'location': '',
              'status': 'cancelled',
              'version': 2,
              'start_date': '2026-11-10',
              'end_date_exclusive': '2026-11-11',
            }
          };
        },
      );

      expect(result.isSuccess, isTrue);
      expect(result.event?.status, 'cancelled');
      expect(result.event?.version, 2);
    });

    test('RoomCatalog exposes calendarEvents and schedulesForSubject preserving weekly slots', () async {
      final schedules = await RoomCatalog.schedulesForSubject('BIOLOGIA II');
      expect(schedules.isNotEmpty, isTrue);
      // Biologia II has Wednesday weekly slots in QuimicaData
      expect(schedules.any((s) => s.dayOfWeek.contains('Quarta')), isTrue);
    });
  });

  group('AgendaScreen integration with remote calendar', () {
    testWidgets('renders authoritative empty state honestly without losing weekly timetable', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: AgendaScreen(
          now: () => DateTime.utc(2026, 10, 5, 11),
          eventsLoader: (rId) async => const CalendarFetchResult(
            events: [],
            sourceState: CalendarSourceState.authoritativeEmpty,
            totalCount: 0,
            capabilities: {'can_read': true},
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Scroll to view day events
      await tester.drag(find.byType(ListView).first, const Offset(0, -300));
      await tester.pumpAndSettle();

      // Check Calendário tab empty indicator for remote events
      expect(find.text('Nenhum evento registrado para este dia.'), findsOneWidget);
      // Weekly schedule slots remain intact on day
      expect(find.text('8 aulas previstas'), findsOneWidget);

      // Aba Semana: sem avaliações remotas, só a grade real, sem texto inventado
      await tester.tap(find.text('Semana'));
      await tester.pumpAndSettle();

      expect(find.text('Semana sem provas, seminários ou feriados'), findsWidgets);
      expect(find.text('Aula'), findsWidgets);
      expect(find.text('Prova'), findsNothing);
      expect(find.text('Feriado'), findsNothing);
    });

    testWidgets('renders authoritative remote published events with subject and general exams', (tester) async {
      final remoteEvents = [
        CalendarEvent(
          id: 'pub-eval-1',
          roomId: roomId,
          subjectId: '02cc9e87-97c0-449c-9bd6-3f798f5889c7',
          title: 'QUÍMICA INORGÂNICA: Avaliação 1',
          description: 'Prova Escrita de Coordenação',
          kind: 'avaliacao',
          allDay: true,
          timezone: 'America/Fortaleza',
          status: 'published',
          version: 1,
          startDate: DateTime(2026, 10, 5),
          endDateExclusive: DateTime(2026, 10, 6),
        ),
        CalendarEvent(
          id: 'pub-eval-final',
          roomId: roomId,
          subjectId: null, // subjectnull -> general exam
          title: 'Exames Finais 2026',
          description: 'Avaliação Final Geral',
          kind: 'avaliacao',
          allDay: true,
          timezone: 'America/Fortaleza',
          status: 'published',
          version: 1,
          startDate: DateTime(2026, 10, 5),
          endDateExclusive: DateTime(2026, 10, 6),
        ),
      ];

      await tester.pumpWidget(MaterialApp(
        home: AgendaScreen(
          now: () => DateTime.utc(2026, 10, 5, 11),
          eventsLoader: (rId) async => CalendarFetchResult(
            events: remoteEvents,
            sourceState: CalendarSourceState.authoritativeRemote,
            totalCount: 2,
            capabilities: const {'can_read': true},
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // In Calendário tab, on 05/10/2026 both events should show (scroll down past calendar)
      await tester.drag(find.byType(ListView).first, const Offset(0, -300));
      await tester.pumpAndSettle();

      expect(find.text('Avaliação 1'), findsOneWidget);
      expect(find.textContaining(RegExp('Química Inorgânica', caseSensitive: false)), findsWidgets);
      expect(find.text('Exames Finais 2026'), findsOneWidget);

      // Aba Semana: as avaliações viram marcadores dentro do dia (sem aba própria)
      await tester.tap(find.text('Semana'));
      await tester.pumpAndSettle();

      expect(find.text('Prova'), findsOneWidget);
      expect(
        find.textContaining('Avaliação 1', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('Exames Finais 2026', findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('renders distinct offline state when network fails', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: AgendaScreen(
          now: () => DateTime.utc(2026, 10, 5, 11),
          eventsLoader: (rId) async => const CalendarFetchResult(
            events: [],
            sourceState: CalendarSourceState.offlineFallback,
            isOffline: true,
            errorMessage: 'Conexão indisponível',
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Modo offline: exibindo histórico local'), findsOneWidget);
    });
  });
}
