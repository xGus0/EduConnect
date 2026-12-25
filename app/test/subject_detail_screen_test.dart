import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:educonnect/models/calendar_event.dart';
import 'package:educonnect/models/subject.dart';
import 'package:educonnect/screens/subject_detail_screen.dart';
import 'package:educonnect/services/room_catalog.dart';
import 'package:educonnect/widgets/edu_animated_icon.dart';

void main() {
  const testSubject = Subject(
    id: 'quimica-01',
    name: 'Química Geral',
    teacherName: 'Prof. Carlos Silva',
    progress: 0.6,
    color: Colors.teal,
    icon: LucideIcons.bookOpen,
    roomCode: 'SALA 11 B1',
    weeklyClasses: 2,
    syllabus:
        'Introdução aos princípios químicos, estrutura atômica e termoquímica.',
  );

  const testMaterials = [
    SubjectMaterial(
      id: 'mat-1',
      title: 'Apostila de Termoquímica',
      kind: MaterialKind.handout,
      uploadDate: '15/03/2026',
      fileSize: '2.5 MB',
    ),
    SubjectMaterial(
      id: 'mat-2',
      title: 'Slides de Cinética Química',
      kind: MaterialKind.slide,
      uploadDate: '20/03/2026',
      fileSize: '4.1 MB',
    ),
  ];

  const testSchedules = [
    SubjectScheduleItem(
      id: 'sched-1',
      title: 'Aula Teórica',
      dayOfWeek: 'Segunda-feira',
      timeRange: '07:30 - 08:20',
      room: 'SALA 11 B1',
    ),
    SubjectScheduleItem(
      id: 'sched-2',
      title: 'Prática de Laboratório',
      dayOfWeek: 'Quarta-feira',
      timeRange: '08:20 - 09:10',
      room: 'Laboratório 2',
    ),
  ];

  Widget createSubjectDetailWidget({
    String subjectId = 'quimica-01',
    Subject? subject = testSubject,
    List<SubjectMaterial>? materials = testMaterials,
    List<SubjectScheduleItem>? scheduleItems = testSchedules,
    String? teacherContactEmail,
    Future<Subject?> Function(String)? loadSubject,
    Future<List<SubjectMaterial>> Function(String)? loadMaterials,
    Future<List<SubjectScheduleItem>> Function(String)? loadSchedule,
    Future<void> Function(Uri)? onOpenUrl,
    void Function(String)? onExportIcs,
    void Function(SubjectMaterial)? onDownloadMaterial,
  }) {
    return MaterialApp(
      home: SubjectDetailScreen(
        subjectId: subjectId,
        subject: subject,
        materials: materials,
        scheduleItems: scheduleItems,
        teacherContactEmail: teacherContactEmail,
        loadSubject: loadSubject,
        loadMaterials: loadMaterials,
        loadSchedule: loadSchedule,
        onOpenUrl: onOpenUrl,
        onExportIcs: onExportIcs,
        onDownloadMaterial: onDownloadMaterial,
      ),
    );
  }

  testWidgets(
      'renders header with subject name, teacher chip, room chip and quick actions',
      (tester) async {
    await tester.pumpWidget(createSubjectDetailWidget());
    await tester.pumpAndSettle();

    // Verify Subject title
    expect(find.text('Química Geral'), findsWidgets);

    // Verify chips in header
    expect(find.text('Prof. Carlos Silva'), findsWidgets);
    expect(find.text('SALA 11 B1'), findsWidgets);
    expect(find.text('2 aulas/sem'), findsOneWidget);

    // Verify TabBar with 2 tabs (Plano removed per user requirement)
    expect(find.text('Materiais'), findsOneWidget);
    expect(find.text('Agenda'), findsOneWidget);
    expect(find.text('Plano'), findsNothing);

    // As ações de calendário vivem só na AppBar (sem duplicar no cabeçalho).
    expect(find.byTooltip('Adicionar agenda ao Google'), findsOneWidget);
    expect(find.byTooltip('Exportar ICS'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Exportar ICS'), findsNothing);
  });

  testWidgets('displays empty state for materials when list is empty',
      (tester) async {
    await tester.pumpWidget(createSubjectDetailWidget(
      materials: const [],
    ));
    await tester.pumpAndSettle();

    expect(find.text('Nenhum material publicado'), findsOneWidget);
    expect(
        find.text(
            'Os materiais didáticos, apostilas e exercícios desta disciplina aparecerão aqui quando forem disponibilizados pelo professor.'),
        findsOneWidget);
  });

  testWidgets('displays empty state for schedule when schedule list is empty',
      (tester) async {
    await tester.pumpWidget(createSubjectDetailWidget(
      scheduleItems: const [],
    ));
    await tester.pumpAndSettle();

    // Switch to Agenda tab
    await tester.tap(find.text('Agenda'));
    await tester.pumpAndSettle();

    expect(find.text('Nenhuma aula agendada'), findsOneWidget);
    expect(
        find.text(
            'Os horários semanais e compromissos desta disciplina aparecerão aqui quando forem divulgados.'),
        findsOneWidget);
  });

  testWidgets('renders materials list and triggers download callback',
      (tester) async {
    SubjectMaterial? downloaded;
    await tester.pumpWidget(createSubjectDetailWidget(
      onDownloadMaterial: (material) => downloaded = material,
    ));
    await tester.pumpAndSettle();

    // Verify materials exist
    expect(find.text('Apostila de Termoquímica'), findsOneWidget);
    expect(find.text('Slides de Cinética Química'), findsOneWidget);
    // Metadados agora são uma linha só (tipo · tamanho · data).
    expect(find.textContaining('APOSTILA'), findsWidgets);
    expect(find.textContaining('SLIDES'), findsWidgets);
    expect(find.textContaining('2.5 MB'), findsWidgets);
    expect(find.textContaining('4.1 MB'), findsWidgets);

    // O botão de celular saiu: baixar agora vive no menu do material.
    await tester.tap(find.byKey(const ValueKey('material-menu-mat-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Baixar arquivo'));
    await tester.pumpAndSettle();

    expect(downloaded, isNotNull);
    expect(downloaded!.id, equals('mat-1'));
    expect(downloaded!.title, equals('Apostila de Termoquímica'));
  });

  testWidgets('renders schedule tab and triggers Google Calendar URL export',
      (tester) async {
    Uri? openedUri;
    await tester.pumpWidget(createSubjectDetailWidget(
      onOpenUrl: (uri) async => openedUri = uri,
    ));
    await tester.pumpAndSettle();

    // Switch to Agenda tab
    await tester.tap(find.text('Agenda'));
    await tester.pumpAndSettle();

    // Verify schedule items
    expect(find.text('Segunda-feira'), findsOneWidget);
    expect(find.text('07:30 - 08:20'), findsOneWidget);
    expect(find.text('Quarta-feira'), findsOneWidget);
    expect(find.text('08:20 - 09:10'), findsOneWidget);
    expect(find.text('Laboratório 2'), findsOneWidget);

    // Tap Google Agenda button on the first schedule card (o cabeçalho não
    // tem mais esse botão).
    final googleButtons = find.widgetWithText(FilledButton, 'Google Agenda');
    expect(googleButtons, findsWidgets);
    await tester.tap(googleButtons.first);
    await tester.pumpAndSettle();

    expect(openedUri, isNotNull);
    expect(openedUri!.host, equals('calendar.google.com'));
    expect(openedUri!.path, equals('/calendar/r/eventedit'));
    expect(openedUri!.queryParameters['action'], equals('TEMPLATE'));
    expect(openedUri!.queryParameters['text'], contains('Química Geral'));
  });

  testWidgets('quick action in header exports ICS with valid structure',
      (tester) async {
    String? exportedIcs;
    await tester.pumpWidget(createSubjectDetailWidget(
      onExportIcs: (ics) => exportedIcs = ics,
    ));
    await tester.pumpAndSettle();

    // Exportar ICS agora é ação da AppBar.
    final icsButton = find.byTooltip('Exportar ICS');
    expect(icsButton, findsOneWidget);
    await tester.tap(icsButton);
    await tester.pumpAndSettle();

    expect(exportedIcs, isNotNull);
    expect(exportedIcs, contains('BEGIN:VCALENDAR'));
    expect(exportedIcs, contains('BEGIN:VEVENT'));
    expect(exportedIcs, contains('SUMMARY:Química Geral'));
    expect(exportedIcs, contains('END:VCALENDAR'));
  });

  testWidgets('renders subject chips and tabs correctly without Plano tab',
      (tester) async {
    await tester.pumpWidget(createSubjectDetailWidget(
      teacherContactEmail: 'carlos.quimica@escola.ce.gov.br',
    ));
    await tester.pumpAndSettle();

    // Verify chips in header
    expect(find.text('2 aulas/sem'), findsOneWidget);
    expect(find.text('Prof. Carlos Silva'), findsWidgets);
    expect(find.text('SALA 11 B1'), findsWidgets);

    // Verify teacher contacts/emails are NOT displayed (privacy rule)
    expect(find.text('Contato Acadêmico'), findsNothing);
    expect(find.text('carlos.quimica@escola.ce.gov.br'), findsNothing);
    expect(find.text('Enviar mensagem institucional'), findsNothing);

    // Verify Plano tab is not present
    expect(find.text('Plano'), findsNothing);
  });

  testWidgets('handles asynchronous loaders correctly', (tester) async {
    await tester.pumpWidget(createSubjectDetailWidget(
      subject: null,
      materials: null,
      scheduleItems: null,
      loadSubject: (id) async => testSubject,
      loadMaterials: (id) async => testMaterials,
      loadSchedule: (id) async => testSchedules,
    ));

    // Initially loading
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // Settle after async load completes
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Química Geral'), findsWidgets);
    expect(find.text('Apostila de Termoquímica'), findsOneWidget);
  });

  testWidgets('formats subjectId into a readable title when subject is null',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: SubjectDetailScreen(
        subjectId: 'fisica-mecanica',
        loadSubject: (_) async => null,
        materials: const [],
        scheduleItems: const [],
      ),
    ));
    // Exercise formatting only; catalog resolution has separate navigation tests.
    await tester.pumpAndSettle();

    expect(find.text('Fisica Mecanica'), findsWidgets);
    expect(find.text('Técnico em Química • 2 Química'), findsOneWidget);
  });

  testWidgets('supports custom CalendarEvent passed in SubjectScheduleItem',
      (tester) async {
    final customEvent = CalendarEvent(
      id: 'custom-event-1',
      roomId: 'room-1',
      title: 'Prova Bimestral de Química',
      kind: 'avaliacao',
      allDay: true,
      timezone: 'America/Fortaleza',
      location: 'Auditório Principal',
      status: 'published',
      version: 1,
      startDate: DateTime(2026, 11, 10),
      endDateExclusive: DateTime(2026, 11, 11),
    );

    final scheduleWithEvent = [
      SubjectScheduleItem(
        id: 's-custom',
        title: 'Prova Bimestral',
        dayOfWeek: 'Terça-feira',
        timeRange: '10/11/2026',
        room: 'Auditório Principal',
        calendarEvent: customEvent,
      ),
    ];

    Uri? openedUri;
    await tester.pumpWidget(createSubjectDetailWidget(
      scheduleItems: scheduleWithEvent,
      onOpenUrl: (uri) async => openedUri = uri,
    ));
    await tester.pumpAndSettle();

    // Switch to Agenda
    await tester.tap(find.text('Agenda'));
    await tester.pumpAndSettle();

    // The fixed-date fixture may now be historical. Navigate to it rather than
    // treating the default future-only filter as a missing-title regression.
    final pastEvents = find.text('Ver Aulas Passadas (1)');
    if (pastEvents.evaluate().isNotEmpty) {
      await tester.tap(pastEvents);
      await tester.pumpAndSettle();
    }
    expect(find.text('Prova Bimestral'), findsOneWidget);

    // Tap Google Agenda (primeiro card da agenda)
    final googleButtons = find.widgetWithText(FilledButton, 'Google Agenda');
    await tester.tap(googleButtons.first);
    await tester.pumpAndSettle();

    expect(openedUri, isNotNull);
    expect(openedUri!.queryParameters['text'],
        equals('Prova Bimestral de Química'));
    expect(openedUri!.queryParameters['dates'], equals('20261110/20261111'));
  });

  testWidgets(
      'triggers loadMaterials callback and displays returned materials correctly',
      (tester) async {
    String? calledSubjectId;
    const customMaterials = [
      SubjectMaterial(
        id: 'mat-async-1',
        title: 'Manual de Laboratório Orgânica',
        kind: MaterialKind.handout,
        uploadDate: '18/03/2026',
        fileSize: '5.2 MB',
      ),
      SubjectMaterial(
        id: 'mat-async-2',
        title: 'Exercícios de Nomenclatura IUPAC',
        kind: MaterialKind.exercise,
        uploadDate: '22/03/2026',
        fileSize: '780 KB',
      ),
    ];

    await tester.pumpWidget(createSubjectDetailWidget(
      subjectId: 'quim-org-custom',
      materials: null,
      loadMaterials: (id) async {
        calledSubjectId = id;
        return customMaterials;
      },
    ));

    await tester.pumpAndSettle();

    expect(calledSubjectId, equals('quim-org-custom'));
    expect(find.text('Manual de Laboratório Orgânica'), findsOneWidget);
    expect(find.text('Exercícios de Nomenclatura IUPAC'), findsOneWidget);
    expect(find.textContaining('APOSTILA'), findsWidgets);
    expect(find.textContaining('EXERCÍCIO'), findsWidgets);
    expect(find.textContaining('5.2 MB'), findsWidgets);
    expect(find.textContaining('780 KB'), findsWidgets);
  });

  testWidgets(
      'integrates with RoomCatalog.materials to load and display materials or clean empty state',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: SubjectDetailScreen(
        subjectId: 'quim-qorg-2',
        loadMaterials: RoomCatalog.materials,
      ),
    ));
    await tester.pumpAndSettle();

    // When no materials exist for subject (e.g. Química Orgânica), renders empty state cleanly
    expect(find.text('Nenhum material publicado'), findsOneWidget);
  });

  testWidgets('cabeçalho encolhe ao descer e volta ao topo', (tester) async {
    // Lista longa o suficiente para rolar no viewport de teste.
    final many = List<SubjectMaterial>.generate(
      8,
      (i) => SubjectMaterial(
        id: 'm$i',
        title: 'Material $i',
        kind: MaterialKind.pdf,
        uploadDate: '10/03/2026',
        fileSize: '1.0 MB',
      ),
    );
    await tester.pumpWidget(createSubjectDetailWidget(materials: many));
    await tester.pumpAndSettle();

    expect(find.text('Técnico em Química • 2 Química'), findsOneWidget);
    expect(find.text('Prof. Carlos Silva'), findsWidgets);

    // Rolar a lista de materiais recolhe chips e subtítulo.
    final list = find.descendant(
        of: find.byType(ListView), matching: find.byType(Scrollable));
    await tester.drag(list, const Offset(0, -260));
    await tester.pumpAndSettle();
    expect(find.text('Técnico em Química • 2 Química'), findsNothing);
    expect(find.text('Prof. Carlos Silva'), findsNothing);
    // As abas também encolhem: os ícones de Materiais/Agenda saem.
    expect(
      find.descendant(
        of: find.byType(TabBar),
        matching: find.byType(EduAnimatedIcon),
      ),
      findsNothing,
    );

    // Voltar ao topo reexpande.
    await tester.drag(list, const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(find.text('Técnico em Química • 2 Química'), findsOneWidget);
    expect(find.text('Prof. Carlos Silva'), findsWidgets);
  });
}
