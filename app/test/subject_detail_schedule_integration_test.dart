import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/models/subject.dart';
import 'package:educonnect/screens/subject_detail_screen.dart';
import 'package:educonnect/models/calendar_event.dart';

void main() {
  const testSub = Subject(
    id: 'sub-uuid-quimica',
    name: 'Química Geral',
    teacherName: 'Prof. Carlos',
    progress: 0,
    color: Colors.blue,
    icon: Icons.science,
    roomCode: 'SALA 11 B1',
    weeklyClasses: 2,
  );

  Widget createSubjectWidget({
    required String roomId,
    Map<String, dynamic>? calendarCapabilities,
    List<SubjectScheduleItem>? scheduleItems,
  }) {
    return MaterialApp(
      home: SubjectDetailScreen(
        subjectId: testSub.id,
        subject: testSub,
        roomId: roomId,
        materials: const [],
        scheduleItems: scheduleItems ??
            [
              const SubjectScheduleItem(
                id: 'sched-1',
                title: 'Aula Semanal',
                dayOfWeek: 'Segunda-feira',
                timeRange: '07:30 - 08:20',
                room: 'SALA 11 B1',
              ),
            ],
        calendarCapabilities: calendarCapabilities,
      ),
    );
  }

  void setHighViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  group('SubjectDetailScreen contextual agenda integration', () {
    testWidgets('shows contextual add event action when user has calendar capabilities and opens editor', (tester) async {
      setHighViewport(tester);
      await tester.pumpWidget(createSubjectWidget(
        roomId: 'room-real-uuid-001',
        calendarCapabilities: const {
          'room_role': 'leader',
          'can_publish_events': true,
          'allowed_subject_ids': [],
        },
      ));
      await tester.pumpAndSettle();

      // Switch to Agenda tab
      await tester.tap(find.text('Agenda'));
      await tester.pumpAndSettle();

      final addBtn = find.byKey(const ValueKey('add-schedule-event-button'));
      expect(addBtn, findsOneWidget);

      await tester.tap(addBtn);
      await tester.pumpAndSettle();

      expect(find.text('Nova publicação na Agenda'), findsOneWidget);
      // Pre-selects this subject
      expect(find.text('Química Geral'), findsWidgets);
    });

    testWidgets('hides contextual add event action for student without permission', (tester) async {
      setHighViewport(tester);
      await tester.pumpWidget(createSubjectWidget(
        roomId: 'room-real-uuid-001',
        calendarCapabilities: const {
          'room_role': 'student',
          'can_publish_events': false,
          'allowed_subject_ids': [],
        },
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Agenda'));
      await tester.pumpAndSettle();

      final addBtn = find.byKey(const ValueKey('add-schedule-event-button'));
      expect(addBtn, findsNothing);
    });

    testWidgets('hides contextual add event action for teacher outside assigned subject', (tester) async {
      setHighViewport(tester);
      await tester.pumpWidget(createSubjectWidget(
        roomId: 'room-real-uuid-001',
        calendarCapabilities: const {
          'room_role': 'teacher',
          'can_publish_events': true,
          'allowed_subject_ids': ['different-sub-uuid'],
        },
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Agenda'));
      await tester.pumpAndSettle();

      final addBtn = find.byKey(const ValueKey('add-schedule-event-button'));
      expect(addBtn, findsNothing);
    });

    testWidgets('tapping existing assessment item opens editor with event', (tester) async {
      setHighViewport(tester);
      final ev = CalendarEvent(
        id: 'real-cal-event-1',
        roomId: 'room-real-uuid-001',
        subjectId: testSub.id,
        title: 'Química Geral: Avaliação N1',
        description: 'Capítulo 1 e 2',
        kind: 'avaliacao',
        allDay: true,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 1,
        startDate: DateTime(2026, 11, 10),
        endDateExclusive: DateTime(2026, 11, 11),
      );

      await tester.pumpWidget(createSubjectWidget(
        roomId: 'room-real-uuid-001',
        calendarCapabilities: const {
          'room_role': 'leader',
          'can_publish_events': true,
          'allowed_subject_ids': [],
        },
        scheduleItems: [
          SubjectScheduleItem(
            id: ev.id,
            title: 'Avaliação N1',
            dayOfWeek: 'Avaliação: 10/11/2026',
            timeRange: 'AVALIAÇÃO',
            room: 'SALA 11 B1',
            calendarEvent: ev,
            date: DateTime(2026, 11, 10),
          ),
        ],
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Agenda'));
      await tester.pumpAndSettle();

      // The fixed-date fixture moves to history as time passes; the title is
      // unchanged, but the default agenda intentionally only shows future items.
      final pastEvents = find.text('Ver Aulas Passadas (1)');
      if (pastEvents.evaluate().isNotEmpty) {
        await tester.tap(pastEvents);
        await tester.pumpAndSettle();
      }

      // Card must be present, including its useful assessment title.
      expect(find.text('Avaliação N1'), findsOneWidget);

      await tester.tap(find.text('Avaliação N1'));
      await tester.pumpAndSettle();

      expect(find.text('Editar publicação na Agenda'), findsOneWidget);
      final titleInput = tester.widget<TextFormField>(
        find.byKey(const Key('agenda_editor_title_input')),
      );
      // The editor must retain the canonical title, not the shortened card text.
      expect(titleInput.controller!.text, 'Química Geral: Avaliação N1');
    });
  });
}
