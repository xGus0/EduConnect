import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/models/calendar_event.dart';
import 'package:educonnect/models/subject.dart';
import 'package:educonnect/widgets/agenda_event_editor.dart';

void main() {
  const roomId = 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c';
  const sub1 = Subject(
    id: '02cc9e87-97c0-449c-9bd6-3f798f5889c7',
    name: 'QUÍMICA INORGÂNICA',
    teacherName: 'Prof. Ítalo',
    progress: 0,
    color: Colors.blue,
    icon: Icons.science,
    roomCode: '',
    weeklyClasses: 3,
  );
  const sub2 = Subject(
    id: '1b6080a0-619d-4be7-ad6a-6ce2b6a37d0c',
    name: 'QUÍMICA ORGÂNICA',
    teacherName: 'Profª. Karen',
    progress: 0,
    color: Colors.green,
    icon: Icons.science,
    roomCode: '',
    weeklyClasses: 3,
  );

  Widget createWidget({
    CalendarEvent? initialEvent,
    Map<String, dynamic>? capabilities,
    List<Subject> availableSubjects = const [sub1, sub2],
    Future<Map<String, dynamic>> Function(String action, Map<String, dynamic> payload)? request,
    ValueChanged<CalendarEvent>? onSaved,
    ValueChanged<CalendarEvent>? onCancelled,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: AgendaEventEditor(
          roomId: roomId,
          roomName: '2 Química',
          initialEvent: initialEvent,
          capabilities: capabilities ??
              const {
                'room_role': 'leader',
                'can_publish_events': true,
                'allowed_subject_ids': [],
              },
          availableSubjects: availableSubjects,
          request: request,
          onSaved: onSaved,
          onCancelled: onCancelled,
        ),
      ),
    );
  }

  void setHighViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  group('AgendaEventEditor TDD tests', () {
    testWidgets('renders contextual class name and fields', (tester) async {
      setHighViewport(tester);
      await tester.pumpWidget(createWidget());
      await tester.pumpAndSettle();

      expect(find.text('2 Química'), findsOneWidget);
      expect(find.text('Nova publicação na Agenda'), findsOneWidget);
      expect(find.byType(TextFormField), findsWidgets);
      expect(find.text('Publicar também em Avisos da turma'), findsOneWidget);
      expect(find.text('Prévia da publicação'), findsOneWidget);
    });

    testWidgets('creates new exam event and sends exact envelope with publish_notice', (tester) async {
      setHighViewport(tester);
      Map<String, dynamic>? capturedPayload;
      CalendarEvent? savedAck;

      await tester.pumpWidget(createWidget(
        request: (action, payload) async {
          expect(action, 'upsert_event');
          capturedPayload = payload;
          return {
            'event': {
              'id': 'new-evt-uuid-001',
              'room_id': roomId,
              'subject_id': sub1.id,
              'title': 'Prova Teórica 1',
              'description': 'Capítulo 1 ao 3',
              'kind': 'avaliacao',
              'all_day': true,
              'timezone': 'America/Fortaleza',
              'location': 'Sala 11',
              'status': 'published',
              'version': 1,
              'start_date': '2026-11-15',
              'end_date_exclusive': '2026-11-16',
            }
          };
        },
        onSaved: (ev) => savedAck = ev,
      ));
      await tester.pumpAndSettle();

      // Enter title
      await tester.enterText(find.byKey(const Key('agenda_editor_title_input')), 'Prova Teórica 1');
      await tester.pumpAndSettle();

      // Select subject
      await tester.tap(find.byKey(const Key('agenda_editor_subject_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('QUÍMICA INORGÂNICA').last);
      await tester.pumpAndSettle();

      // Explicitly opt-in notice
      await tester.tap(find.byKey(const Key('agenda_editor_notice_checkbox')));
      await tester.pumpAndSettle();

      // Check preview
      expect(find.textContaining('Destinos: Agenda e Avisos da turma'), findsOneWidget);

      // Submit
      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(capturedPayload, isNotNull);
      expect(capturedPayload!['action'], 'upsert_event');
      expect(capturedPayload!['room_id'], roomId);
      expect(capturedPayload!['publish_notice'], isTrue);
      expect(capturedPayload!['expected_version'], isNull);

      final inner = capturedPayload!['event'] as Map<String, dynamic>;
      expect(inner['title'], 'Prova Teórica 1');
      expect(inner['kind'], 'evento');
      expect(inner['subject_id'], sub1.id);
      expect(inner['all_day'], isTrue);
      expect(inner.containsKey('room_id'), isFalse);
      expect(inner.containsKey('expected_version'), isFalse);
      expect(inner.containsKey('starts_at'), isFalse);

      expect(savedAck?.id, 'new-evt-uuid-001');
    });

    testWidgets('teacher is restricted to assigned subjects and cannot leave subject empty', (tester) async {
      setHighViewport(tester);
      await tester.pumpWidget(createWidget(
        capabilities: {
          'room_role': 'teacher',
          'can_publish_events': true,
          'allowed_subject_ids': [sub2.id], // Only Química Orgânica
        },
      ));
      await tester.pumpAndSettle();

      // Open subject dropdown
      await tester.tap(find.byKey(const Key('agenda_editor_subject_dropdown')));
      await tester.pumpAndSettle();

      // sub1 is NOT in allowed_subject_ids, so it must not be present
      expect(find.text('QUÍMICA INORGÂNICA'), findsNothing);
      // General is NOT allowed for teachers
      expect(find.text('Geral / Nenhuma disciplina'), findsNothing);
      // sub2 IS present
      expect(find.text('QUÍMICA ORGÂNICA'), findsWidgets);
    });

    testWidgets('creates event with free title without forced prefixes using generic evento kind', (tester) async {
      setHighViewport(tester);
      Map<String, dynamic>? capturedPayload;

      await tester.pumpWidget(createWidget(
        request: (action, payload) async {
          capturedPayload = payload;
          return {
            'event': {
              'id': 'seminar-001',
              'room_id': roomId,
              'subject_id': null,
              'title': 'Seminário: Revolução Industrial',
              'description': '',
              'kind': 'evento',
              'all_day': true,
              'timezone': 'America/Fortaleza',
              'location': '',
              'status': 'published',
              'version': 1,
              'start_date': '2026-11-20',
              'end_date_exclusive': '2026-11-21',
            }
          };
        },
      ));
      await tester.pumpAndSettle();

      // Closed type selector is absent
      expect(find.byKey(const Key('agenda_editor_kind_dropdown')), findsNothing);

      // Notice checkbox is false by default (opt-in)
      final noticeTile = tester.widget<CheckboxListTile>(find.byKey(const Key('agenda_editor_notice_checkbox')));
      expect(noticeTile.value, isFalse);

      await tester.enterText(find.byKey(const Key('agenda_editor_title_input')), 'Seminário: Revolução Industrial');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(capturedPayload, isNotNull);
      final inner = capturedPayload!['event'] as Map<String, dynamic>;
      expect(inner['kind'], 'evento');
      expect(inner['title'], 'Seminário: Revolução Industrial');
    });

    testWidgets('editing manual event sends expected_version and allows cancellation', (tester) async {
      setHighViewport(tester);
      final existingEvent = CalendarEvent(
        id: 'evt-manual-1',
        roomId: roomId,
        title: 'Trabalho em Grupo',
        kind: 'atividade',
        allDay: true,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 3,
        startDate: DateTime(2026, 11, 25),
        endDateExclusive: DateTime(2026, 11, 26),
      );

      Map<String, dynamic>? cancelPayload;
      CalendarEvent? cancelledAck;

      await tester.pumpWidget(createWidget(
        initialEvent: existingEvent,
        request: (action, payload) async {
          if (action == 'cancel_event') {
            cancelPayload = payload;
            return {
              'event': {
                'id': 'evt-manual-1',
                'room_id': roomId,
                'title': 'Trabalho em Grupo',
                'kind': 'atividade',
                'all_day': true,
                'timezone': 'America/Fortaleza',
                'status': 'cancelled',
                'version': 4,
                'start_date': '2026-11-25',
                'end_date_exclusive': '2026-11-26',
              }
            };
          }
          return {};
        },
        onCancelled: (ev) => cancelledAck = ev,
      ));
      await tester.pumpAndSettle();

      expect(find.text('Editar publicação na Agenda'), findsOneWidget);
      expect(find.byKey(const Key('agenda_editor_cancel_button')), findsOneWidget);

      // Tap cancel
      await tester.tap(find.byKey(const Key('agenda_editor_cancel_button')));
      await tester.pumpAndSettle();

      // Confirm in dialog
      expect(find.text('Cancelar este evento?'), findsOneWidget);
      await tester.tap(find.text('Sim, cancelar'));
      await tester.pumpAndSettle();

      expect(cancelPayload, isNotNull);
      expect(cancelPayload!['action'], 'cancel_event');
      expect(cancelPayload!['event_id'], 'evt-manual-1');
      expect(cancelPayload!['expected_version'], 3);

      expect(cancelledAck?.status, 'cancelled');
      expect(cancelledAck?.version, 4);
    });

    testWidgets('imported event renders in read-only mode without mutation buttons', (tester) async {
      setHighViewport(tester);
      final importedEvent = CalendarEvent(
        id: 'evt-imported-1',
        roomId: roomId,
        title: 'Tarefa Google Classroom',
        kind: 'atividade',
        allDay: true,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 1,
        startDate: DateTime(2026, 11, 25),
        endDateExclusive: DateTime(2026, 11, 26),
        sourceMeta: const {'source': 'classroom', 'classroom_item_id': 'abc123'},
      );

      await tester.pumpWidget(createWidget(initialEvent: importedEvent));
      await tester.pumpAndSettle();

      expect(find.textContaining('Evento importado (somente leitura)'), findsOneWidget);
      expect(find.byKey(const Key('agenda_editor_submit_button')), findsNothing);
      expect(find.byKey(const Key('agenda_editor_cancel_button')), findsNothing);
    });

    testWidgets('network failure preserves form and displays error banner', (tester) async {
      setHighViewport(tester);
      int attempts = 0;
      await tester.pumpWidget(createWidget(
        request: (action, payload) async {
          attempts++;
          throw Exception('Falha de conexão com o servidor');
        },
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('agenda_editor_title_input')), 'Apresentação Final');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(attempts, 1);
      // Error message shown
      expect(find.textContaining('Falha de conexão com o servidor'), findsOneWidget);
      // Form content preserved (both in input field and in live preview)
      expect(find.text('Apresentação Final'), findsNWidgets(2));
    });

    testWidgets('editing existing event preserves original backend kind without closed selector', (tester) async {
      setHighViewport(tester);
      Map<String, dynamic>? capturedPayload;
      final eventWithoutAccent = CalendarEvent(
        id: 'sem-no-accent',
        roomId: roomId,
        title: 'Seminario de Historia',
        kind: 'avaliacao',
        allDay: true,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 1,
        startDate: DateTime(2026, 11, 20),
        endDateExclusive: DateTime(2026, 11, 21),
      );

      await tester.pumpWidget(createWidget(
        initialEvent: eventWithoutAccent,
        request: (action, payload) async {
          capturedPayload = payload;
          return {'event': eventWithoutAccent.toBackendEventPayload()};
        },
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('agenda_editor_kind_dropdown')), findsNothing);

      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(capturedPayload, isNotNull);
      final inner = capturedPayload!['event'] as Map<String, dynamic>;
      expect(inner['kind'], 'avaliacao');
      expect(inner['title'], 'Seminario de Historia');
    });

    testWidgets('student role sees read-only editor with disabled inputs and no submit or cancel buttons', (tester) async {
      setHighViewport(tester);
      final event = CalendarEvent(
        id: 'evt-student-view',
        roomId: roomId,
        title: 'Aviso da Turma',
        kind: 'academico',
        allDay: true,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 1,
        startDate: DateTime(2026, 11, 20),
        endDateExclusive: DateTime(2026, 11, 21),
      );

      await tester.pumpWidget(createWidget(
        initialEvent: event,
        capabilities: const {
          'room_role': 'student',
          'can_publish_events': false,
          'allowed_subject_ids': [],
        },
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('Modo somente leitura'), findsOneWidget);
      expect(find.byKey(const Key('agenda_editor_submit_button')), findsNothing);
      expect(find.byKey(const Key('agenda_editor_cancel_button')), findsNothing);

      final titleField = tester.widget<TextFormField>(
        find.byKey(const Key('agenda_editor_title_input')),
      );
      expect(titleField.enabled, isFalse);
    });

    testWidgets('teacher viewing event outside assigned subjects sees read-only editor without dropdown assertion or silent reassociation', (tester) async {
      setHighViewport(tester);
      final eventOtherSubject = CalendarEvent(
        id: 'evt-other-sub',
        roomId: roomId,
        subjectId: sub1.id, // Química Inorgânica (teacher only has sub2)
        title: 'Prova de Inorgânica',
        kind: 'avaliacao',
        allDay: true,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 1,
        startDate: DateTime(2026, 11, 20),
        endDateExclusive: DateTime(2026, 11, 21),
      );

      await tester.pumpWidget(createWidget(
        initialEvent: eventOtherSubject,
        capabilities: {
          'room_role': 'teacher',
          'can_publish_events': true,
          'allowed_subject_ids': [sub2.id],
        },
      ));
      await tester.pumpAndSettle();

      // Must not crash with assertion; must be read-only for teacher outside subject
      expect(find.textContaining('você não leciona'), findsOneWidget);
      expect(find.byKey(const Key('agenda_editor_submit_button')), findsNothing);
      expect(find.byKey(const Key('agenda_editor_cancel_button')), findsNothing);
      // Selected subject must remain sub1, not silently switched to sub2
      expect(find.text('QUÍMICA INORGÂNICA'), findsWidgets);
    });

    testWidgets('committee without notice permission has disabled notice checkbox and handles 403 honestly', (tester) async {
      setHighViewport(tester);
      Map<String, dynamic>? sentPayload;
      await tester.pumpWidget(createWidget(
        capabilities: const {
          'room_role': 'committee',
          'can_publish_events': true,
          'can_publish_notices': false,
          'allowed_subject_ids': [],
        },
        request: (action, payload) async {
          sentPayload = payload;
          throw Exception('403 Forbidden: Usuário não tem permissão para publicar avisos vinculados');
        },
      ));
      await tester.pumpAndSettle();

      final noticeCheckbox = tester.widget<CheckboxListTile>(
        find.byKey(const Key('agenda_editor_notice_checkbox')),
      );
      expect(noticeCheckbox.value, isFalse);
      expect(noticeCheckbox.enabled, isFalse);

      await tester.enterText(find.byKey(const Key('agenda_editor_title_input')), 'Reunião de Turma');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(sentPayload, isNotNull);
      expect(sentPayload!['publish_notice'], isFalse);
      expect(find.textContaining('403 Forbidden'), findsOneWidget);
    });

    testWidgets('editor builds and parses timed event in America/Fortaleza regardless of device timezone', (tester) async {
      setHighViewport(tester);
      Map<String, dynamic>? sentPayload;

      // Event at 14:00 Fortaleza (17:00 UTC)
      final existingTimed = CalendarEvent(
        id: 'evt-timed-1',
        roomId: roomId,
        title: 'Aula de Reposição',
        kind: 'academico',
        allDay: false,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 1,
        startsAt: DateTime.utc(2026, 11, 15, 17, 0), // 14:00 Fortaleza
        endsAt: DateTime.utc(2026, 11, 15, 18, 30),   // 15:30 Fortaleza
      );

      await tester.pumpWidget(createWidget(
        initialEvent: existingTimed,
        request: (action, payload) async {
          sentPayload = payload;
          return {'event': existingTimed.toBackendEventPayload()};
        },
      ));
      await tester.pumpAndSettle();

      // UI should show 14:00 and 15:30 (Fortaleza time)
      expect(find.text('Início: 14:00'), findsOneWidget);
      expect(find.text('Fim: 15:30'), findsOneWidget);

      // Submit without changing time
      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(sentPayload, isNotNull);
      final inner = sentPayload!['event'] as Map<String, dynamic>;
      expect(inner['starts_at'], '2026-11-15T17:00:00.000Z');
      expect(inner['ends_at'], '2026-11-15T18:30:00.000Z');
    });

    testWidgets('rejects invalid time interval where end is not after start without calling service and preserves inputs', (tester) async {
      setHighViewport(tester);
      bool serviceCalled = false;

      final invalidTimed = CalendarEvent(
        id: 'evt-invalid-timed',
        roomId: roomId,
        title: 'Aula de Laboratório',
        kind: 'academico',
        allDay: false,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 1,
        startsAt: DateTime.utc(2026, 11, 15, 17, 0), // 14:00 Fortaleza
        endsAt: DateTime.utc(2026, 11, 15, 17, 0),   // 14:00 Fortaleza (fEnd <= fStart)
      );

      await tester.pumpWidget(createWidget(
        initialEvent: invalidTimed,
        request: (action, payload) async {
          serviceCalled = true;
          return {'event': invalidTimed.toBackendEventPayload()};
        },
      ));
      await tester.pumpAndSettle();

      expect(find.text('Início: 14:00'), findsOneWidget);
      expect(find.text('Fim: 14:00'), findsOneWidget);

      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(serviceCalled, isFalse);
      expect(find.text('O horário de término deve ser posterior ao horário de início.'), findsOneWidget);
      expect(find.text('Início: 14:00'), findsOneWidget);
      expect(find.text('Fim: 14:00'), findsOneWidget);
    });

    testWidgets('retains request_id on retry with identical payload but generates new request_id if publish_notice checkbox or event changes', (tester) async {
      setHighViewport(tester);
      final capturedRequestIds = <String>[];
      final capturedPublishNotices = <bool?>[];
      int callCount = 0;

      await tester.pumpWidget(createWidget(
        request: (action, payload) async {
          callCount++;
          capturedRequestIds.add(payload['request_id'] as String);
          capturedPublishNotices.add(payload['publish_notice'] as bool?);
          if (callCount < 4) {
            throw Exception('Simulated network failure on attempt $callCount');
          }
          return {
            'event': {
              'id': 'evt-retry-test',
              'room_id': roomId,
              'title': 'Trabalho de Biologia',
              'kind': 'avaliacao',
              'all_day': true,
              'timezone': 'America/Fortaleza',
              'status': 'published',
              'version': 1,
              'start_date': '2026-11-20',
              'end_date_exclusive': '2026-11-21',
            }
          };
        },
      ));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('agenda_editor_title_input')),
        'Trabalho de Biologia',
      );
      await tester.pumpAndSettle();

      // 1st attempt: notice is false by default (opt-in)
      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(callCount, 1);
      expect(capturedPublishNotices[0], isFalse);
      expect(find.textContaining('Simulated network failure on attempt 1'), findsOneWidget);
      final reqId1 = capturedRequestIds[0];

      // 2nd attempt: exact same payload retry without touching any fields
      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(callCount, 2);
      expect(capturedPublishNotices[1], isFalse);
      expect(capturedRequestIds[1], equals(reqId1), reason: 'Identical payload retry must retain request_id');

      // 3rd attempt: modify ONLY the publish_notice checkbox
      await tester.tap(find.byKey(const Key('agenda_editor_notice_checkbox')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(callCount, 3);
      expect(capturedPublishNotices[2], isTrue);
      expect(capturedRequestIds[2], isNot(equals(reqId1)), reason: 'Toggling publish_notice must generate new request_id');

      // 4th attempt: modify event description
      await tester.tap(find.byKey(const Key('agenda_editor_details_toggle')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('agenda_editor_description_input')),
        'Entregar relatório em PDF',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(callCount, 4);
      expect(capturedRequestIds[3], isNot(equals(capturedRequestIds[2])), reason: 'Modifying event body must generate new request_id');
    });

    testWidgets('editing existing event without touching notice option OMITS publish_notice from payload', (tester) async {
      setHighViewport(tester);
      Map<String, dynamic>? capturedPayload;

      final existingEvent = CalendarEvent(
        id: 'evt-preserve-notice-1',
        roomId: roomId,
        title: 'Prova de Recuperação',
        kind: 'avaliacao',
        allDay: true,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 2,
        startDate: DateTime(2026, 11, 28),
        endDateExclusive: DateTime(2026, 11, 29),
      );

      await tester.pumpWidget(createWidget(
        initialEvent: existingEvent,
        request: (action, payload) async {
          capturedPayload = payload;
          return {'event': existingEvent.toBackendEventPayload()};
        },
      ));
      await tester.pumpAndSettle();

      // UI honesty: In edition, displays "Manter publicação atual" switch turned on by default
      final keepSwitch = find.byKey(const Key('agenda_editor_keep_notice_switch'));
      expect(keepSwitch, findsOneWidget);
      final switchWidget = tester.widget<SwitchListTile>(keepSwitch);
      expect(switchWidget.value, isTrue);

      // Notice checkbox must NOT be shown when keeping current publication
      expect(find.byKey(const Key('agenda_editor_notice_checkbox')), findsNothing);

      // Live preview shows honest copy that it preserves current destination
      expect(find.textContaining('Destinos: Manter publicação atual'), findsOneWidget);

      // Submit without touching notice option
      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(capturedPayload, isNotNull);
      expect(capturedPayload!['action'], 'upsert_event');
      expect(
        capturedPayload!.containsKey('publish_notice'),
        isFalse,
        reason: 'Editing without explicitly changing notice option must OMIT publish_notice to preserve link on backend',
      );
    });

    testWidgets('editing existing event and explicitly changing notice option sends boolean true/false', (tester) async {
      setHighViewport(tester);
      Map<String, dynamic>? capturedPayload;

      final existingEvent = CalendarEvent(
        id: 'evt-change-notice-1',
        roomId: roomId,
        title: 'Seminário de Sociologia',
        kind: 'avaliacao',
        allDay: true,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 1,
        startDate: DateTime(2026, 11, 30),
        endDateExclusive: DateTime(2026, 12, 1),
      );

      await tester.pumpWidget(createWidget(
        initialEvent: existingEvent,
        request: (action, payload) async {
          capturedPayload = payload;
          return {'event': existingEvent.toBackendEventPayload()};
        },
      ));
      await tester.pumpAndSettle();

      // Explicitly turn OFF "Manter publicação atual" to configure destination
      await tester.tap(find.byKey(const Key('agenda_editor_keep_notice_switch')));
      await tester.pumpAndSettle();

      // Now the notice checkbox is exposed
      final noticeCheckbox = find.byKey(const Key('agenda_editor_notice_checkbox'));
      expect(noticeCheckbox, findsOneWidget);

      // Explicitly check notice checkbox to opt-in
      await tester.tap(find.byKey(const Key('agenda_editor_notice_checkbox')));
      await tester.pumpAndSettle();

      // Submit with notice option chosen as true
      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(capturedPayload, isNotNull);
      expect(capturedPayload!['publish_notice'], isTrue);

      // Toggle notice checkbox to false
      await tester.tap(find.byKey(const Key('agenda_editor_notice_checkbox')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(capturedPayload!['publish_notice'], isFalse);
    });

    testWidgets('retry on edit preserves request_id when omitted, but generates new request_id when destination option changes', (tester) async {
      setHighViewport(tester);
      final capturedRequestIds = <String>[];
      final capturedPayloads = <Map<String, dynamic>>[];
      int callCount = 0;

      final existingEvent = CalendarEvent(
        id: 'evt-idempotency-1',
        roomId: roomId,
        title: 'Atividade Avaliativa',
        kind: 'atividade',
        allDay: true,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 1,
        startDate: DateTime(2026, 12, 5),
        endDateExclusive: DateTime(2026, 12, 6),
      );

      await tester.pumpWidget(createWidget(
        initialEvent: existingEvent,
        request: (action, payload) async {
          callCount++;
          capturedRequestIds.add(payload['request_id'] as String);
          capturedPayloads.add(Map<String, dynamic>.from(payload));
          if (callCount < 5) {
            throw Exception('Simulated network error attempt $callCount');
          }
          return {'event': existingEvent.toBackendEventPayload()};
        },
      ));
      await tester.pumpAndSettle();

      // 1st attempt: default edit mode (publish_notice omitted)
      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(callCount, 1);
      expect(capturedPayloads[0].containsKey('publish_notice'), isFalse);
      final reqId1 = capturedRequestIds[0];

      // 2nd attempt: retry without touching anything (same omitted semantic)
      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(callCount, 2);
      expect(capturedPayloads[1].containsKey('publish_notice'), isFalse);
      expect(capturedRequestIds[1], equals(reqId1), reason: 'Retry with identical omitted notice semantic must keep request_id');

      // 3rd attempt: opt to change destination (switch OFF "Manter publicação atual" -> explicit true)
      await tester.tap(find.byKey(const Key('agenda_editor_keep_notice_switch')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('agenda_editor_notice_checkbox')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(callCount, 3);
      expect(capturedPayloads[2]['publish_notice'], isTrue);
      expect(capturedRequestIds[2], isNot(equals(reqId1)), reason: 'Changing from omitted to explicit boolean must generate new request_id');

      // 4th attempt: toggle notice checkbox to false
      await tester.tap(find.byKey(const Key('agenda_editor_notice_checkbox')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(callCount, 4);
      expect(capturedPayloads[3]['publish_notice'], isFalse);
      expect(capturedRequestIds[3], isNot(equals(capturedRequestIds[2])), reason: 'Changing from true to false must generate new request_id');

      // 5th attempt: toggle "Manter publicação atual" back ON (switch ON -> omitted)
      await tester.tap(find.byKey(const Key('agenda_editor_keep_notice_switch')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(callCount, 5);
      expect(capturedPayloads[4].containsKey('publish_notice'), isFalse);
      expect(capturedRequestIds[4], isNot(equals(capturedRequestIds[3])), reason: 'Switching back to omitted must generate new request_id');
    });

    testWidgets('committee without notices permission cannot choose to change notice destination on edit', (tester) async {
      setHighViewport(tester);
      Map<String, dynamic>? capturedPayload;

      final existingEvent = CalendarEvent(
        id: 'evt-committee-edit',
        roomId: roomId,
        title: 'Reunião de Alunos',
        kind: 'academico',
        allDay: true,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 1,
        startDate: DateTime(2026, 12, 10),
        endDateExclusive: DateTime(2026, 12, 11),
      );

      await tester.pumpWidget(createWidget(
        initialEvent: existingEvent,
        capabilities: const {
          'room_role': 'committee',
          'can_publish_events': true,
          'can_publish_notices': false,
          'allowed_subject_ids': [],
        },
        request: (action, payload) async {
          capturedPayload = payload;
          return {'event': existingEvent.toBackendEventPayload()};
        },
      ));
      await tester.pumpAndSettle();

      final keepSwitch = tester.widget<SwitchListTile>(find.byKey(const Key('agenda_editor_keep_notice_switch')));
      expect(keepSwitch.value, isTrue);
      expect(keepSwitch.onChanged, isNull, reason: 'Committee without notice permission cannot toggle destination change');
      expect(find.textContaining('Sem permissão para alterar avisos da turma.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(capturedPayload, isNotNull);
      expect(capturedPayload!.containsKey('publish_notice'), isFalse);
    });
  });
}
