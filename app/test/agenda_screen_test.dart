import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/models/calendar_event.dart';
import 'package:educonnect/screens/agenda_screen.dart';
import 'package:educonnect/services/academic_calendar_catalog.dart';
import 'package:educonnect/services/quimica_data.dart';

CalendarEvent _event(
  String id,
  String title,
  DateTime day, {
  String kind = 'avaliacao',
  String description = '',
}) =>
    CalendarEvent(
      id: id,
      roomId: 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c',
      title: title,
      description: description,
      kind: kind,
      allDay: true,
      timezone: 'America/Fortaleza',
      status: 'published',
      version: 1,
      startDate: DateTime(day.year, day.month, day.day),
      endDateExclusive: DateTime(day.year, day.month, day.day)
          .add(const Duration(days: 1)),
    );

Future<void> _pumpAgenda(
  WidgetTester tester, {
  required DateTime now,
  Future<CalendarFetchResult> Function(String roomId)? loader,
}) async {
  // Viewport alto o bastante para construir os 5 cartões da semana: a lista é
  // lazy e um viewport curto esconderia dias reais do teste.
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(MaterialApp(
    home: AgendaScreen(now: () => now, eventsLoader: loader),
  ));
  await tester.pumpAndSettle();
}

void main() {
  group('QuimicaData tests', () {
    test('contains exact 40 weekly slots and 16 subjects', () {
      expect(QuimicaData.weeklySlots.length, equals(40));
      final activeSlots =
          QuimicaData.weeklySlots.where((s) => !s.isFree).toList();
      expect(activeSlots.length, equals(32));
      expect(QuimicaData.assessments.isNotEmpty, isTrue);
    });

    test('schedulesForSubject resolves weekly slots and assessments', () {
      final bioSchedules = QuimicaData.schedulesForSubject('BIOLOGIA II');
      expect(bioSchedules.isNotEmpty, isTrue);
      final hasWeekly = bioSchedules.any((s) => s.dayOfWeek == 'Quarta-Feira');
      expect(hasWeekly, isTrue);
      final hasAssessment =
          bioSchedules.any((s) => s.dayOfWeek.contains('Avaliação'));
      expect(hasAssessment, isTrue);
    });
  });

  group('AgendaScreen — 2 abas', () {
    testWidgets('renderiza exatamente Calendário e Semana', (tester) async {
      await _pumpAgenda(tester, now: DateTime(2026, 10, 28, 9));

      expect(find.text('Agenda'), findsOneWidget);
      expect(find.text('Calendário'), findsOneWidget);
      expect(find.text('Semana'), findsOneWidget);
      expect(find.text('Grade Semanal'), findsNothing);
      expect(find.text('Avaliações'), findsNothing);
    });

    testWidgets('aba Semana mostra a semana corrente com blocos por dia',
        (tester) async {
      await _pumpAgenda(tester, now: DateTime(2026, 10, 28, 9));

      await tester.tap(find.text('Semana'));
      await tester.pumpAndSettle();

      expect(find.text('Semana de 26/10 a 31/10'), findsOneWidget);
      expect(find.text('Segunda'), findsOneWidget);
      expect(find.text('Sexta'), findsOneWidget);
      // Grade real da turma: dias úteis têm aulas, nenhum texto inventado.
      expect(find.text('Aula'), findsWidgets);
    });

    testWidgets('navega para a semana seguinte e volta para hoje',
        (tester) async {
      await _pumpAgenda(tester, now: DateTime(2026, 10, 28, 9));
      await tester.tap(find.text('Semana'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Próxima semana'));
      await tester.pumpAndSettle();
      expect(find.text('Semana de 02/11 a 07/11'), findsOneWidget);
      expect(find.text('Voltar para hoje'), findsOneWidget);

      await tester.tap(find.text('Voltar para hoje'));
      await tester.pumpAndSettle();
      expect(find.text('Semana de 26/10 a 31/10'), findsOneWidget);
    });

    testWidgets('usa prova, seminário e feriado reais no resumo e nos chips',
        (tester) async {
      final events = <CalendarEvent>[
        _event('p1', 'BIOLOGIA II: AP2', DateTime(2026, 10, 26),
            description: 'AP2'),
        _event('s1', 'Seminário de História', DateTime(2026, 10, 27),
            description: 'Seminário de História'),
        _event('f1', 'Feriado: Dia do Servidor', DateTime(2026, 10, 28),
            kind: 'calendario'),
      ];

      await _pumpAgenda(
        tester,
        now: DateTime(2026, 10, 28, 9),
        loader: (roomId) async => CalendarFetchResult(
          events: events,
          sourceState: CalendarSourceState.authoritativeRemote,
        ),
      );
      await tester.tap(find.text('Semana'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('1 prova'),
        findsWidgets,
        reason: 'o resumo deve contar a avaliação real',
      );
      expect(find.textContaining('1 seminário'), findsWidgets);
      expect(find.textContaining('1 feriado'), findsWidgets);
      expect(find.text('Prova'), findsOneWidget);
      expect(find.text('Seminário'), findsOneWidget);
      expect(find.text('Feriado'), findsOneWidget);
    });

    testWidgets('inclui Sábado (6 cartões) e exclui Domingo da aba Semana',
        (tester) async {
      await _pumpAgenda(tester, now: DateTime(2026, 10, 28, 9));
      await tester.tap(find.text('Semana'));
      await tester.pumpAndSettle();

      expect(find.text('Segunda'), findsOneWidget);
      expect(find.text('Terça'), findsOneWidget);
      expect(find.text('Quarta'), findsOneWidget);
      expect(find.text('Quinta'), findsOneWidget);
      expect(find.text('Sexta'), findsOneWidget);
      expect(find.text('Sábado'), findsOneWidget);
      expect(find.text('Domingo'), findsNothing);
    });

    testWidgets(
        'evento de domingo é excluído do resumo da semana mas visível no Calendário',
        (tester) async {
      final sundayEvent = _event(
        'dom-1',
        'Simulado Dominical Online',
        DateTime(2026, 11, 1),
        kind: 'avaliacao',
      );

      await _pumpAgenda(
        tester,
        now: DateTime(2026, 10, 28, 9),
        loader: (roomId) async => CalendarFetchResult(
          events: [sundayEvent],
          sourceState: CalendarSourceState.authoritativeRemote,
        ),
      );

      // Na aba Semana: resumo de 26/10 a 31/10 não deve contar o domingo (01/11)
      await tester.tap(find.text('Semana'));
      await tester.pumpAndSettle();

      expect(find.text('Semana de 26/10 a 31/10'), findsOneWidget);
      expect(find.text('Semana sem provas, seminários ou feriados'), findsOneWidget);
      expect(find.textContaining('1 prova'), findsNothing);

      // Na aba Calendário: domingo 01/11 existe e exibe o evento
      await tester.tap(find.text('Calendário'));
      await tester.pumpAndSettle();

      // Rola o calendário para selecionar o dia 1 de novembro
      // AgendaScreen inicializa em outubro (2026-10-28); avançar para novembro
      await tester.tap(find.byTooltip('Próximo mês'));
      await tester.pumpAndSettle();

      // Clicar no dia 1 no GridView
      await tester.tap(find.text('1').first);
      await tester.pumpAndSettle();

      // Rolar para a lista de eventos abaixo do grid
      await tester.drag(find.byType(ListView).first, const Offset(0, -300));
      await tester.pumpAndSettle();

      expect(find.text('Simulado Dominical Online'), findsOneWidget);
    });

    testWidgets('sábado com prova entra no resumo da semana e no sexto cartão',
        (tester) async {
      final satExam = _event(
        'sat-1',
        'QUÍMICA: Prova Prática',
        DateTime(2026, 10, 31),
        kind: 'avaliacao',
      );

      await _pumpAgenda(
        tester,
        now: DateTime(2026, 10, 28, 9),
        loader: (roomId) async => CalendarFetchResult(
          events: [satExam],
          sourceState: CalendarSourceState.authoritativeRemote,
        ),
      );

      await tester.tap(find.text('Semana'));
      await tester.pumpAndSettle();

      expect(find.textContaining('1 prova'), findsWidgets);
      expect(find.text('Sábado'), findsOneWidget);
      expect(
        find.textContaining('Prova Prática', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('QUÍMICA', findRichText: true),
        findsWidgets,
      );
    });

    testWidgets('navegação na virada de ano preserva passo de 7 dias',
        (tester) async {
      await _pumpAgenda(tester, now: DateTime(2026, 12, 30, 10));
      await tester.tap(find.text('Semana'));
      await tester.pumpAndSettle();

      expect(find.text('Semana de 28/12 a 02/01'), findsOneWidget);

      await tester.tap(find.byTooltip('Próxima semana'));
      await tester.pumpAndSettle();
      expect(find.text('Semana de 04/01 a 09/01'), findsOneWidget);

      await tester.tap(find.byTooltip('Semana anterior'));
      await tester.pumpAndSettle();
      expect(find.text('Semana de 28/12 a 02/01'), findsOneWidget);
    });

    testWidgets(
        'no domingo, Hoje mostra a semana imediatamente anterior encerrada',
        (tester) async {
      // 2026-11-01 é domingo
      await _pumpAgenda(tester, now: DateTime(2026, 11, 1, 10));
      await tester.tap(find.text('Semana'));
      await tester.pumpAndSettle();

      // Mantém a semana de segunda a sábado anteriores
      expect(find.text('Semana de 26/10 a 31/10'), findsOneWidget);
      expect(find.textContaining('Semana encerrada'), findsOneWidget);

      // Nenhum dia dos 6 cartões tem o badge 'hoje'
      expect(find.text('hoje'), findsNothing);

      // Próxima semana permite avançar
      await tester.tap(find.byTooltip('Próxima semana'));
      await tester.pumpAndSettle();
      expect(find.text('Semana de 02/11 a 07/11'), findsOneWidget);
      expect(find.text('Voltar para hoje'), findsOneWidget);

      // Voltar para hoje retorna à semana encerrada
      await tester.tap(find.text('Voltar para hoje'));
      await tester.pumpAndSettle();
      expect(find.text('Semana de 26/10 a 31/10'), findsOneWidget);
      expect(find.textContaining('Semana encerrada'), findsOneWidget);
    });

    testWidgets(
        'exibe ação contextual Adicionar evento para líder e abre editor',
        (tester) async {
      await _pumpAgenda(
        tester,
        now: DateTime(2026, 10, 28, 9),
        loader: (roomId) async => const CalendarFetchResult(
          events: [],
          sourceState: CalendarSourceState.authoritativeEmpty,
          capabilities: {
            'room_role': 'leader',
            'can_publish_events': true,
            'allowed_subject_ids': [],
          },
        ),
      );

      final addBtn = find.byKey(const Key('agenda_add_event_action'));
      expect(addBtn, findsOneWidget);

      await tester.tap(addBtn);
      await tester.pumpAndSettle();

      expect(find.text('Nova publicação na Agenda'), findsOneWidget);
      expect(find.text('2 Química'), findsNWidgets(2));
    });

    testWidgets(
        'oculta ação Adicionar evento para estudante sem permissão',
        (tester) async {
      await _pumpAgenda(
        tester,
        now: DateTime(2026, 10, 28, 9),
        loader: (roomId) async => const CalendarFetchResult(
          events: [],
          sourceState: CalendarSourceState.authoritativeEmpty,
          capabilities: {
            'room_role': 'student',
            'can_publish_events': false,
            'allowed_subject_ids': [],
          },
        ),
      );

      final addBtn = find.byKey(const Key('agenda_add_event_action'));
      expect(addBtn, findsNothing);
    });

    testWidgets('tapping an assessment entry in week view opens editor for that event', (tester) async {
      final examEvent = CalendarEvent(
        id: 'week-exam-1',
        roomId: AcademicCalendarCatalog.defaultRoomId,
        title: 'BIOLOGIA II: Prova Bimestral',
        description: 'Prova Bimestral',
        kind: 'avaliacao',
        allDay: true,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 1,
        startDate: DateTime(2026, 10, 28),
        endDateExclusive: DateTime(2026, 10, 29),
      );

      await _pumpAgenda(
        tester,
        now: DateTime(2026, 10, 28, 9),
        loader: (roomId) async => CalendarFetchResult(
          events: [examEvent],
          sourceState: CalendarSourceState.authoritativeRemote,
          capabilities: const {
            'room_role': 'leader',
            'can_publish_events': true,
            'allowed_subject_ids': [],
          },
        ),
      );

      // Switch to week tab
      await tester.tap(find.text('Semana'));
      await tester.pumpAndSettle();

      final entryFinder = find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().contains('Prova Bimestral'),
      );
      expect(entryFinder, findsOneWidget);

      await tester.tap(entryFinder);
      await tester.pumpAndSettle();

      expect(find.text('Editar publicação na Agenda'), findsOneWidget);
    });

    testWidgets('propagates custom roomName to appbar and editor without fake fallback', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: AgendaScreen(
          now: () => DateTime(2026, 10, 28, 9),
          roomId: 'sala-informatica-uuid',
          roomName: 'Informática 3',
          eventsLoader: (roomId) async => const CalendarFetchResult(
            events: [],
            sourceState: CalendarSourceState.authoritativeEmpty,
            capabilities: {
              'room_role': 'leader',
              'can_publish_events': true,
              'allowed_subject_ids': [],
            },
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Informática 3'), findsOneWidget);
      expect(find.text('2 Química'), findsNothing);

      await tester.tap(find.byKey(const Key('agenda_add_event_action')));
      await tester.pumpAndSettle();

      expect(find.text('Informática 3'), findsWidgets);
      expect(find.text('2 Química'), findsNothing);
    });
  });
}
