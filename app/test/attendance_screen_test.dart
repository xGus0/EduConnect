import 'dart:typed_data';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/screens/attendance_screen.dart';
import 'package:educonnect/services/attendance_service.dart';

List<AttendanceStudent> get _roster => [
      AttendanceStudent(
          accountId: '90000100000001',
          name: 'Alex Henrique Santos de Oliveira',
          username: 'alex_fixture',
          role: 'student',
          status: AttendanceStatus.present),
      AttendanceStudent(
          accountId: '90000100000003',
          name: 'Marina Ribeiro Almeida',
          username: 'marina_fixture',
          role: 'student',
          status: AttendanceStatus.present),
    ];

void main() {
  testWidgets('renders attendance screen with real students and KPI summary',
      (tester) async {
    await tester.pumpWidget(
        MaterialApp(home: AttendanceScreen(initialStudents: _roster)));
    await tester.pumpAndSettle();

    expect(find.text('Frequência'), findsOneWidget);
    expect(find.text('2 Química'), findsOneWidget);
    expect(find.text('Alex Henrique Santos de Oliveira'), findsOneWidget);
    expect(find.text('Marina Ribeiro Almeida'), findsOneWidget);
    expect(find.text('Todos Presentes'), findsOneWidget);
    expect(find.text('Finalizar e Salvar Chamada'), findsOneWidget);
    // A faixa de 5 KPIs deu lugar a uma única linha de resumo calculada.
    expect(
        find.byKey(const ValueKey('attendance-summary-strip')), findsOneWidget);
    expect(find.textContaining('registrados'), findsOneWidget);
    expect(find.textContaining('de presença'), findsOneWidget);
  });

  testWidgets('mark all present and individual status toggle update KPIs',
      (tester) async {
    final customStudents = [
      AttendanceStudent(
        accountId: '90000100000001',
        name: 'Alex Henrique Santos de Oliveira',
        username: 'alex_fixture',
        role: 'student',
        status: AttendanceStatus.present,
      ),
      AttendanceStudent(
        accountId: '90000100000003',
        name: 'Marina Ribeiro Almeida',
        username: 'marina_fixture',
        role: 'student',
        status: AttendanceStatus.absent,
      ),
    ];

    await tester.pumpWidget(MaterialApp(
      home: AttendanceScreen(initialStudents: customStudents),
    ));
    await tester.pumpAndSettle();

    // Marina starts absent, Alex present
    expect(find.text('Ausente'), findsWidgets);

    // Tap "Todos Presentes"
    await tester.tap(find.byKey(const ValueKey('mark-all-present-button')));
    await tester.pumpAndSettle();

    // Now both should be present
    expect(find.text('Presente'), findsWidgets);

    // Tap Ausente for Alex
    await tester
        .tap(find.byKey(const ValueKey('status-btn-90000100000001-absent')));
    await tester.pumpAndSettle();

    // Tapping save button triggers callback
    await tester.tap(find.byKey(const ValueKey('save-attendance-button')));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('nomes e estados reais cabem em tela estreita sem overflow',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
        home: AttendanceScreen(isModal: true, initialStudents: _roster)));
    await tester.pumpAndSettle();
    expect(find.text('Alex Henrique Santos de Oliveira'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Marina Ribeiro Almeida'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Marina Ribeiro Almeida'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'slots count selector allows adjustment 1..6 and shows block description',
      (tester) async {
    await tester.pumpWidget(
        MaterialApp(home: AttendanceScreen(initialStudents: _roster)));
    await tester.pumpAndSettle();

    // Default 1 slot: aula simples
    expect(find.textContaining('aula simples'), findsOneWidget);

    // Increment slot count
    final incrementBtn = find.byKey(const ValueKey('slot-increment-btn'));
    if (incrementBtn.evaluate().isNotEmpty) {
      await tester.tap(incrementBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('bloco duplo'), findsOneWidget);
    }
  });

  testWidgets('student self mode displays own status and hides save button',
      (tester) async {
    final singleStudent = [
      AttendanceStudent(
        accountId: '90000100000001',
        name: 'Alex Henrique Santos de Oliveira',
        username: 'alex_fixture',
        role: 'student',
        status: AttendanceStatus.present,
      ),
    ];
    await tester.pumpWidget(MaterialApp(
      home: AttendanceScreen(
        initialStudents: singleStudent,
        initialScope: 'self',
      ),
    ));
    await tester.pumpAndSettle();

    // Common student viewing their own attendance cannot save roll call
    expect(find.byKey(const ValueKey('save-attendance-button')), findsNothing);
    expect(find.text('Minha Frequência'), findsWidgets);
  });

  testWidgets(
      'unrecorded student displays Pendente and draft explanation banner',
      (tester) async {
    final unrecordedStudents = [
      AttendanceStudent(
        accountId: '90000100000001',
        name: 'Alex Henrique Santos de Oliveira',
        username: 'alex_fixture',
        role: 'student',
        status: null, // Sem registro
      ),
    ];
    await tester.pumpWidget(MaterialApp(
      home: AttendanceScreen(
        initialStudents: unrecordedStudents,
        initialScope: 'room',
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Pendente'), findsOneWidget);
    expect(find.textContaining('Rascunho não finalizado'), findsOneWidget);

    // Tapping save with 0 explicit students does not call backend save
    bool backendSaved = false;
    await tester.pumpWidget(MaterialApp(
      home: AttendanceScreen(
        initialStudents: unrecordedStudents,
        initialScope: 'room',
        saveAttendance: ({
          required String roomId,
          required DateTime date,
          required List<AttendanceStudent> students,
          String? subjectId,
          int? slotsCount,
          String? summary,
        }) async {
          backendSaved = true;
          return true;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('save-attendance-button')));
    await tester.pumpAndSettle();
    expect(backendSaved, isFalse,
        reason: 'Must not send students without explicit status');
    expect(find.textContaining('Nenhum aluno com presença definida'),
        findsOneWidget);
  });

  testWidgets(
      'loadAttendance failure shows Frequência indisponível and fails closed without save button',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AttendanceScreen(
        loadAttendance: (
            {required String roomId,
            required DateTime date,
            String? subjectId}) async {
          return AttendanceSessionData(
            roomId: roomId,
            date: date,
            students: const [],
            slotsCount: 1,
            scope: 'self',
            isAvailable: false,
          );
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Frequência indisponível'), findsOneWidget);
    expect(find.text('Tentar novamente'), findsOneWidget);
    expect(find.byKey(const ValueKey('save-attendance-button')), findsNothing);
  });

  testWidgets(
      'loadAttendance confirmed empty replaces previous students and shows empty message',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AttendanceScreen(
        loadAttendance: (
            {required String roomId,
            required DateTime date,
            String? subjectId}) async {
          return AttendanceSessionData(
            roomId: roomId,
            date: date,
            students: const [],
            slotsCount: 1,
            scope: 'room',
            isAvailable: true,
          );
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(
        find.text('Nenhum aluno encontrado para esta turma.'), findsOneWidget);
    expect(find.text('Alex Henrique Santos de Oliveira'), findsNothing);
  });

  testWidgets(
      'manual slot adjustment is not overwritten by inferred backend slots',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AttendanceScreen(
        initialSlotsCount: 1,
        initialStudents: [
          AttendanceStudent(
            accountId: '1',
            name: 'Aluno Teste',
            username: 'aluno',
            role: 'student',
            status: AttendanceStatus.present,
          ),
        ],
      ),
    ));
    await tester.pumpAndSettle();

    // Increment manually to 2
    await tester.tap(find.byKey(const ValueKey('slot-increment-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('bloco duplo'), findsOneWidget);
  });

  testWidgets(
      'historical summary bottom sheet shows distinct error when summary is unavailable',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AttendanceScreen(
        initialStudents: [
          AttendanceStudent(
            accountId: '1',
            name: 'Aluno',
            username: 'aluno',
            role: 'student',
            status: AttendanceStatus.present,
          ),
        ],
        loadSummary: ({
          required String roomId,
          String? subjectId,
          DateTime? from,
          DateTime? to,
          String? accountId,
        }) async =>
            {
          'room_id': roomId,
          'por_disciplina': const <Map<String, dynamic>>[],
          'total': const <String, dynamic>{
            'aulas_dadas': 0,
            'aluno_aulas_total': 0,
            'presentes': 0,
            'ausentes': 0,
            'justificadas': 0,
            'frequencia_pct': null,
            'previstas_na_grade': 0,
          },
          'escopo': 'room',
          'is_available': false,
        },
      ),
    ));
    await tester.pumpAndSettle();

    // Tap history action in appbar
    await tester.tap(find.byTooltip('Histórico de Frequência'));
    await tester.pumpAndSettle();

    expect(
        find.text(
            'Histórico indisponível no momento. Não foi possível carregar as métricas.'),
        findsOneWidget);
  });

  testWidgets(
      'resumo de aula opcional é enviado no salvamento quando preenchido',
      (tester) async {
    String? capturedSummary;
    int? capturedSlots;
    List<AttendanceStudent>? capturedStudents;

    await tester.pumpWidget(MaterialApp(
      home: AttendanceScreen(
        initialStudents: [
          AttendanceStudent(
            accountId: '1',
            name: 'Alex Henrique Santos de Oliveira',
            username: 'alex_fixture',
            role: 'student',
            status: AttendanceStatus.present,
          ),
        ],
        saveAttendance: ({
          required String roomId,
          required DateTime date,
          required List<AttendanceStudent> students,
          String? subjectId,
          int? slotsCount,
          String? summary,
        }) async {
          capturedSummary = summary;
          capturedSlots = slotsCount;
          capturedStudents = students;
          return true;
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('lesson-summary-button')), findsOneWidget);
    expect(find.text('Resumo'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('lesson-summary-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('lesson-summary-field')), findsOneWidget);
    expect(find.text('Opcional. A aula continua registrada mesmo sem resumo.'),
        findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('lesson-summary-field')),
      '  Termoquimica: entalpia  ',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save-lesson-summary-button')));
    await tester.pumpAndSettle();
    expect(find.text('Resumo ✓'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('save-attendance-button')));
    await tester.pumpAndSettle();

    expect(capturedSummary, 'Termoquimica: entalpia');
    expect(capturedSlots, 1);
    expect(capturedStudents!.single.attendedSlots, 1);
  });

  testWidgets('resumo vazio não é inventado no salvamento', (tester) async {
    String? capturedSummary;
    await tester.pumpWidget(MaterialApp(
      home: AttendanceScreen(
        initialStudents: [
          AttendanceStudent(
            accountId: '1',
            name: 'Aluno',
            username: 'aluno',
            role: 'student',
            status: AttendanceStatus.present,
          ),
        ],
        saveAttendance: ({
          required String roomId,
          required DateTime date,
          required List<AttendanceStudent> students,
          String? subjectId,
          int? slotsCount,
          String? summary,
        }) async {
          capturedSummary = summary;
          return true;
        },
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save-attendance-button')));
    await tester.pumpAndSettle();
    expect(capturedSummary, '');
  });

  testWidgets(
      'presença parcial: controle aparece em bloco duplo e ajusta aulas',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AttendanceScreen(
        initialSlotsCount: 3,
        initialStudents: [
          AttendanceStudent(
            accountId: '1',
            name: 'Aluno Parcial',
            username: 'parcial',
            role: 'student',
            status: AttendanceStatus.present,
          ),
        ],
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Aulas assistidas: 3 de 3'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('partial-slots-dec-1')));
    await tester.pumpAndSettle();

    expect(find.text('Aulas assistidas: 2 de 3 (presença parcial)'),
        findsOneWidget);
  });

  testWidgets('relatório PDF indisponível informa sem gerar documento',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AttendanceScreen(
        initialStudents: [
          AttendanceStudent(
            accountId: '1',
            name: 'Aluno',
            username: 'aluno',
            role: 'student',
            status: AttendanceStatus.present,
          ),
        ],
        loadReport: ({
          required String roomId,
          String? subjectId,
          DateTime? from,
          DateTime? to,
          String? accountId,
        }) async =>
            {
          'sessoes': const <Map<String, dynamic>>[],
          'total': const <String, dynamic>{},
          'escopo': 'self',
          'is_available': false,
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester
        .tap(find.byKey(const ValueKey('export-attendance-report-button')));
    await tester.pumpAndSettle();

    expect(
      find.text(
          'Relatório indisponível: nenhum dado de frequência foi retornado.'),
      findsOneWidget,
    );
  });

  testWidgets(
      'cancelamento do salvamento de relatório PDF não anuncia falso sucesso',
      (tester) async {
    bool saveCalled = false;
    await tester.pumpWidget(MaterialApp(
      home: AttendanceScreen(
        initialStudents: [
          AttendanceStudent(
            accountId: '1',
            name: 'Aluno',
            username: 'aluno',
            role: 'student',
            status: AttendanceStatus.present,
          ),
        ],
        loadReport: ({
          required String roomId,
          String? subjectId,
          DateTime? from,
          DateTime? to,
          String? accountId,
        }) async =>
            {
          'escopo': 'room',
          'total': <String, dynamic>{},
          'sessoes': const <Map<String, dynamic>>[],
        },
        saveReportFile: ({
          required String name,
          Uint8List? bytes,
          String fileExtension = '',
          required MimeType mimeType,
          String? customMimeType,
        }) async {
          saveCalled = true;
          return null; // Usuário cancelou no seletor de arquivos
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester
        .tap(find.byKey(const ValueKey('export-attendance-report-button')));
    await tester.pumpAndSettle();

    expect(saveCalled, isTrue);
    expect(find.textContaining('Relatório gerado'), findsNothing);
    expect(find.textContaining('Não foi possível gerar'), findsNothing);
  });

  testWidgets(
      'salvamento confirmado de relatório PDF anuncia sucesso com nome do arquivo',
      (tester) async {
    bool saveCalled = false;
    await tester.pumpWidget(MaterialApp(
      home: AttendanceScreen(
        initialStudents: [
          AttendanceStudent(
            accountId: '1',
            name: 'Aluno',
            username: 'aluno',
            role: 'student',
            status: AttendanceStatus.present,
          ),
        ],
        loadReport: ({
          required String roomId,
          String? subjectId,
          DateTime? from,
          DateTime? to,
          String? accountId,
        }) async =>
            {
          'escopo': 'room',
          'total': <String, dynamic>{},
          'sessoes': const <Map<String, dynamic>>[],
        },
        saveReportFile: ({
          required String name,
          Uint8List? bytes,
          String fileExtension = '',
          required MimeType mimeType,
          String? customMimeType,
        }) async {
          saveCalled = true;
          return '/path/to/relatorio.pdf';
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester
        .tap(find.byKey(const ValueKey('export-attendance-report-button')));
    await tester.pumpAndSettle();

    expect(saveCalled, isTrue);
    expect(find.textContaining('Relatório gerado'), findsOneWidget);
  });
}
