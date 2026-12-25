import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/services/attendance_report.dart';

void main() {
  final generatedAt = DateTime(2026, 10, 26, 15, 32);

  Map<String, dynamic> payloadCompleto() => <String, dynamic>{
        'room_id': 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c',
        'janela': {'de': '2026-08-01', 'ate': '2026-10-26'},
        'escopo': 'room',
        'total': {
          'aulas_dadas': 6,
          'aluno_aulas_total': 18,
          'presentes': 12,
          'ausentes': 3,
          'justificadas': 2,
          'parciais': 1,
          'frequencia_pct': 77.8,
          'previstas_na_grade': 10,
          'pendentes_na_grade': 4,
        },
        'por_disciplina': [
          {
            'subject_id': 'sub-1',
            'subject_name': 'Fisico-Quimica',
            'aulas_dadas': 6,
            'presentes': 12,
            'ausentes': 3,
            'justificadas': 2,
            'frequencia_pct': 77.8,
          }
        ],
        'sessoes': [
          {
            'date': '2026-10-22',
            'subject_name': 'Fisico-Quimica',
            'slots_count': 3,
            'summary': 'Termoquimica: entalpia e exercicios',
            'alunos': [
              {
                'account_id': '20261041001',
                'name': 'Alex Henrique Santos de Oliveira',
                'status': 'present',
                'attended_slots': 2,
              },
              {
                'account_id': '20261041002',
                'name': 'Marina Ribeiro Almeida',
                'status': 'justified',
                'attended_slots': 3,
              },
            ],
          },
          {
            'date': '2026-10-23',
            'subject_name': 'Fisico-Quimica',
            'slots_count': 3,
            'summary': null,
            'alunos': [
              {
                'account_id': '20261041001',
                'name': 'Alex Henrique Santos de Oliveira',
                'status': 'absent',
                'attended_slots': 0,
              },
              {
                'account_id': '20261041003',
                'name': 'Aluno Exemplo',
                'status': null,
              },
            ],
          },
        ],
      };

  test('monta cabecalho com identificacao e aviso de controle interno', () {
    final report = AttendanceReport.build(
      payload: payloadCompleto(),
      roomName: '2 Quimica',
      generatedAt: generatedAt,
    );
    expect(report.lines.first, contains('Relatorio de Frequencia'));
    expect(report.lines.join('\n'), contains(AttendanceReport.disclaimer));
    expect(report.lines.join('\n'), contains('Turma: 2 Quimica'));
    expect(report.lines.join('\n'), contains('Periodo: 01/08/2026 a 26/10/2026'));
    expect(report.lines.join('\n'), contains('Escopo: Turma inteira'));
    expect(report.fileName, 'frequencia-2-quimica-2026-10-26.pdf');
  });

  test('presenca parcial aparece como X de N aulas, sem arredondar', () {
    final report = AttendanceReport.build(
      payload: payloadCompleto(),
      roomName: '2 Quimica',
      generatedAt: generatedAt,
    );
    final text = report.lines.join('\n');
    expect(text, contains('Alex Henrique Santos de Oliveira: presente em 2 de 3 aulas'));
    expect(text, contains('Marina Ribeiro Almeida: falta justificada'));
    expect(text, contains('Alex Henrique Santos de Oliveira: ausente'));
  });

  test('resumo ausente e dito explicitamente em vez de inventado', () {
    final report = AttendanceReport.build(
      payload: payloadCompleto(),
      roomName: '2 Quimica',
      generatedAt: generatedAt,
    );
    final text = report.lines.join('\n');
    expect(text, contains('Termoquimica: entalpia e exercicios'));
    expect(text, contains(AttendanceReport.noSummaryLabel));
  });

  test('pendencia nao e contabilizada como falta', () {
    final report = AttendanceReport.build(
      payload: payloadCompleto(),
      roomName: '2 Quimica',
      generatedAt: generatedAt,
    );
    final text = report.lines.join('\n');
    expect(text, contains('Pendentes de chamada: 4'));
    expect(text, contains('Pendencias nao entram no calculo como falta.'));
    // O aluno sem status aparece como pendente, nunca como ausente.
    expect(text, contains('Aluno Exemplo: pendente (sem registro)'));
  });

  test('escopo proprio do aluno nao se apresenta como relatorio da turma', () {
    final payload = payloadCompleto()..['escopo'] = 'self';
    final report = AttendanceReport.build(
      payload: payload,
      roomName: '2 Quimica',
      generatedAt: generatedAt,
    );
    expect(report.lines.join('\n'), contains('Escopo: Proprio aluno'));
  });

  test('sem sessoes informa ausencia de registros sem criar dados', () {
    final payload = <String, dynamic>{
      'escopo': 'room',
      'janela': <String, dynamic>{},
      'total': <String, dynamic>{},
      'sessoes': const <Map<String, dynamic>>[],
    };
    final report = AttendanceReport.build(
      payload: payload,
      roomName: 'Turma sem nome',
      generatedAt: generatedAt,
      subjectName: 'Historia',
    );
    final text = report.lines.join('\n');
    expect(text, contains('Disciplina: Historia'));
    expect(text, contains('Periodo: nao informado'));
    expect(text, contains('Nenhum registro de chamada no periodo.'));
    expect(text, contains('Frequencia: sem base de calculo'));
    expect(report.fileName, 'frequencia-turma-sem-nome-2026-10-26.pdf');
  });

  test('nome de arquivo e sanitizado e nunca herda caminho', () {
    final file = AttendanceReport.fileNameFor(
      roomName: '2 Química / ../etc',
      generatedAt: generatedAt,
    );
    expect(file, startsWith('frequencia-'));
    expect(file.contains('..'), isFalse);
    expect(file.contains('/'), isFalse);
    expect(file.endsWith('.pdf'), isTrue);
  });
}
