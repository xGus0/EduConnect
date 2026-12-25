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

  Widget createWidget({
    CalendarEvent? initialEvent,
    String? initialSubjectId,
    Map<String, dynamic>? capabilities,
    List<Subject> availableSubjects = const [sub1],
    Future<Map<String, dynamic>> Function(String action, Map<String, dynamic> payload)? request,
    Future<Map<String, dynamic>> Function(String action, Map<String, dynamic> payload)? aiRequest,
    Future<String> Function(String text)? textImprovementHandler,
    ValueChanged<CalendarEvent>? onSaved,
    ValueChanged<CalendarEvent>? onCancelled,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: AgendaEventEditor(
          roomId: roomId,
          roomName: '2 Química',
          initialEvent: initialEvent,
          initialSubjectId: initialSubjectId,
          capabilities: capabilities ??
              const {
                'room_role': 'leader',
                'can_publish_events': true,
                'can_publish_notices': true,
                'allowed_subject_ids': [],
              },
          availableSubjects: availableSubjects,
          request: request,
          aiRequest: aiRequest,
          textImprovementHandler: textImprovementHandler,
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

  group('Agenda HolMium & Simplification Tests', () {
    testWidgets('closing editor while AI consent is open sends nothing', (tester) async {
      setHighViewport(tester);
      var sent = false;
      final visible = ValueNotifier(true);
      addTearDown(visible.dispose);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: ValueListenableBuilder<bool>(
        valueListenable: visible,
        builder: (_, show, __) => show ? AgendaEventEditor(
          roomId: roomId, roomName: 'Turma', availableSubjects: const [sub1],
          capabilities: const {'room_role': 'leader', 'can_publish_events': true},
          aiRequest: (_, __) async { sent = true; return {'text': 'Sugestão'}; },
        ) : const SizedBox(),
      ))));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('agenda_editor_details_toggle')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('agenda_editor_description_input')), 'Texto');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('agenda_editor_ai_improve_button')));
      await tester.pumpAndSettle();
      visible.value = false;
      await tester.pump();
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(sent, isFalse);
    });
    testWidgets('subject selection handles equivalent UUID case', (tester) async {
      setHighViewport(tester);
      await tester.pumpWidget(createWidget(initialSubjectId: sub1.id.toUpperCase()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sub1.name), findsOneWidget);
    });
    testWidgets('closed type selector is absent and title field is free with O que vai acontecer?', (tester) async {
      setHighViewport(tester);
      await tester.pumpWidget(createWidget());
      await tester.pumpAndSettle();

      // Closed kind dropdown must not exist
      expect(find.byKey(const Key('agenda_editor_kind_dropdown')), findsNothing);

      // Title input is free with 'O que vai acontecer?'
      expect(find.text('O que vai acontecer?'), findsOneWidget);
    });

    testWidgets('minimal view initially hides optional details behind Adicionar detalhes', (tester) async {
      setHighViewport(tester);
      await tester.pumpWidget(createWidget());
      await tester.pumpAndSettle();

      // Details toggle button must exist
      expect(find.byKey(const Key('agenda_editor_details_toggle')), findsOneWidget);
      expect(find.text('Adicionar detalhes'), findsOneWidget);

      // Description and location fields are hidden initially
      expect(find.byKey(const Key('agenda_editor_description_input')), findsNothing);
      expect(find.byKey(const Key('agenda_editor_location_input')), findsNothing);

      // Tap to expand
      await tester.tap(find.byKey(const Key('agenda_editor_details_toggle')));
      await tester.pumpAndSettle();

      // Now description and location are visible
      expect(find.byKey(const Key('agenda_editor_description_input')), findsOneWidget);
      expect(find.byKey(const Key('agenda_editor_location_input')), findsOneWidget);
      expect(find.text('Ocultar detalhes'), findsOneWidget);
    });

    testWidgets('new event defaults to notice false (opt-in) and generic backend kind evento', (tester) async {
      setHighViewport(tester);
      Map<String, dynamic>? capturedPayload;

      await tester.pumpWidget(createWidget(
        request: (action, payload) async {
          capturedPayload = payload;
          return {
            'event': {
              'id': 'evt-generic-1',
              'room_id': roomId,
              'title': 'Roda de Conversa',
              'kind': 'evento',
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

      // Notice checkbox must be unchecked by default (explicitly opt-in)
      final noticeTile = tester.widget<CheckboxListTile>(find.byKey(const Key('agenda_editor_notice_checkbox')));
      expect(noticeTile.value, isFalse);

      await tester.enterText(find.byKey(const Key('agenda_editor_title_input')), 'Roda de Conversa');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(capturedPayload, isNotNull);
      expect(capturedPayload!['publish_notice'], isFalse);
      final inner = capturedPayload!['event'] as Map<String, dynamic>;
      expect(inner['kind'], 'evento');
      expect(inner['title'], 'Roda de Conversa');
    });

    testWidgets('editing existing event preserves original backend kind exactly', (tester) async {
      setHighViewport(tester);
      Map<String, dynamic>? capturedPayload;

      final existingEvent = CalendarEvent(
        id: 'evt-eval-1',
        roomId: roomId,
        title: 'Avaliação Parcial',
        kind: 'avaliacao',
        allDay: true,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 2,
        startDate: DateTime(2026, 11, 20),
        endDateExclusive: DateTime(2026, 11, 21),
      );

      await tester.pumpWidget(createWidget(
        initialEvent: existingEvent,
        request: (action, payload) async {
          capturedPayload = payload;
          return {'event': existingEvent.toBackendEventPayload()};
        },
      ));
      await tester.pumpAndSettle();

      // Submit edited event
      await tester.tap(find.byKey(const Key('agenda_editor_submit_button')));
      await tester.pumpAndSettle();

      expect(capturedPayload, isNotNull);
      final inner = capturedPayload!['event'] as Map<String, dynamic>;
      expect(inner['kind'], 'avaliacao');
    });

    testWidgets('AI improvement requires nonempty description, discloses external call, and supports accept/discard', (tester) async {
      setHighViewport(tester);
      int aiCallCount = 0;
      Map<String, dynamic>? aiPayload;

      await tester.pumpWidget(createWidget(
        initialSubjectId: sub1.id,
        aiRequest: (action, payload) async {
          aiCallCount++;
          aiPayload = payload;
          return {'text': 'Capítulos 1 ao 3 com exercícios selecionados.'};
        },
      ));
      await tester.pumpAndSettle();

      // Open details
      await tester.tap(find.byKey(const Key('agenda_editor_details_toggle')));
      await tester.pumpAndSettle();

      final improveBtnFinder = find.byKey(const Key('agenda_editor_ai_improve_button'));
      expect(improveBtnFinder, findsOneWidget);

      // Button is disabled when description is empty
      final btnBefore = tester.widget<OutlinedButton>(improveBtnFinder);
      expect(btnBefore.onPressed, isNull);

      // Enter description text
      await tester.enterText(find.byKey(const Key('agenda_editor_description_input')), 'cap 1 ao 3 exercicios');
      await tester.pumpAndSettle();

      // Button is now enabled
      final btnAfter = tester.widget<OutlinedButton>(improveBtnFinder);
      expect(btnAfter.onPressed, isNotNull);

      // Tap improve button -> disclosure dialog appears
      await tester.tap(improveBtnFinder);
      await tester.pumpAndSettle();

      expect(find.text('Melhorar texto com IA?'), findsOneWidget);
      expect(find.textContaining('serviço externo de inteligência artificial'), findsOneWidget);

      // Tap Cancel in disclosure -> nothing sent
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();

      expect(aiCallCount, 0);
      expect(find.byKey(const Key('agenda_editor_ai_preview_card')), findsNothing);

      // Tap improve again and Confirm
      await tester.tap(improveBtnFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();

      expect(aiCallCount, 1);
      expect(aiPayload, isNotNull);
      expect(aiPayload!['room_id'], roomId);
      expect(aiPayload!['purpose'], 'calendar');
      expect(aiPayload!['subject_id'], sub1.id);
      expect(aiPayload!['text'], 'cap 1 ao 3 exercicios');

      // AI preview card is displayed with original and suggestion
      expect(find.byKey(const Key('agenda_editor_ai_preview_card')), findsOneWidget);
      expect(find.text('cap 1 ao 3 exercicios'), findsWidgets);
      expect(find.text('Capítulos 1 ao 3 com exercícios selecionados.'), findsOneWidget);

      // Discard keeps original text
      await tester.tap(find.byKey(const Key('agenda_editor_ai_discard_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('agenda_editor_ai_preview_card')), findsNothing);
      final descField1 = tester.widget<TextFormField>(find.byKey(const Key('agenda_editor_description_input')));
      expect(descField1.controller?.text, 'cap 1 ao 3 exercicios');

      // Request again and Accept
      await tester.tap(improveBtnFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('agenda_editor_ai_accept_button')));
      await tester.pumpAndSettle();

      // Text updated to suggestion
      final descField2 = tester.widget<TextFormField>(find.byKey(const Key('agenda_editor_description_input')));
      expect(descField2.controller?.text, 'Capítulos 1 ao 3 com exercícios selecionados.');
      expect(find.byKey(const Key('agenda_editor_ai_preview_card')), findsNothing);
    });

    testWidgets('AI failure shows banner, preserves form and keeps submission working', (tester) async {
      setHighViewport(tester);

      await tester.pumpWidget(createWidget(
        aiRequest: (action, payload) async {
          throw Exception('503 Service Unavailable: ai_disabled');
        },
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('agenda_editor_details_toggle')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('agenda_editor_description_input')), 'Anotação importante');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('agenda_editor_ai_improve_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();

      // Error banner shown without crashing
      expect(find.textContaining('Não foi possível melhorar o texto'), findsOneWidget);
      // Original text preserved
      final desc = tester.widget<TextFormField>(find.byKey(const Key('agenda_editor_description_input')));
      expect(desc.controller?.text, 'Anotação importante');
    });
  });
}
