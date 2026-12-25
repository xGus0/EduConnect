/// Composição do relatório de frequência exportado em PDF.
///
/// Regras herdadas da especificação (nota 42 do acervo do projeto):
/// - pendência (aula sem chamada registrada) nunca vira falta;
/// - presença parcial é exibida como "2 de 3 aulas", nunca arredondada;
/// - resumo de aula é opcional: ausência do texto é dita explicitamente;
/// - o documento é identificado como controle interno do EduConnect,
///   não como documento oficial do IFCE/Q-Acadêmico;
/// - nada é inventado: campos ausentes aparecem como "não informado" ou
///   "sem registros".
library;

class AttendanceReportData {
  final String fileName;
  final String title;
  final List<String> lines;

  const AttendanceReportData({
    required this.fileName,
    required this.title,
    required this.lines,
  });
}

class AttendanceReport {
  AttendanceReport._();

  static const String disclaimer =
      'Documento auxiliar de controle interno do EduConnect. Nao substitui nem '
      'representa o registro oficial do IFCE ou do Q-Academico.';

  static const String noSummaryLabel = 'Sem resumo registrado';

  static const List<String> _weekdays = <String>[
    'segunda-feira',
    'terca-feira',
    'quarta-feira',
    'quinta-feira',
    'sexta-feira',
    'sabado',
    'domingo',
  ];

  /// Monta o relatório a partir do payload de `attendance_report`.
  static AttendanceReportData build({
    required Map<String, dynamic> payload,
    required String roomName,
    required DateTime generatedAt,
    String? subjectName,
  }) {
    final escopo = payload['escopo']?.toString() == 'room'
        ? 'Turma inteira'
        : 'Proprio aluno';
    final janela = payload['janela'];
    final de = janela is Map ? _formatIsoDate(janela['de']) : null;
    final ate = janela is Map ? _formatIsoDate(janela['ate']) : null;
    final periodo = (de == null && ate == null)
        ? 'nao informado'
        : '${de ?? 'inicio'} a ${ate ?? 'hoje'}';

    final lines = <String>[
      'EduConnect - Relatorio de Frequencia',
      disclaimer,
      '',
      'Turma: $roomName',
      'Disciplina: ${subjectName ?? 'Todas as disciplinas'}',
      'Periodo: $periodo',
      'Escopo: $escopo',
      'Gerado em: ${_formatDateTime(generatedAt)}',
      '',
    ];

    final total = payload['total'];
    final totalMap =
        total is Map ? Map<String, dynamic>.from(total) : <String, dynamic>{};
    lines.addAll(_totalLines(totalMap));
    lines.add('');

    final porDisciplina = payload['por_disciplina'];
    if (porDisciplina is List && porDisciplina.isNotEmpty) {
      lines.add('RESUMO POR DISCIPLINA');
      for (final raw in porDisciplina) {
        if (raw is! Map) continue;
        final item = Map<String, dynamic>.from(raw);
        final nome = item['subject_name']?.toString() ?? 'Geral';
        final aulas = _int(item['aulas_dadas']);
        final presentes = _int(item['presentes']);
        final ausentes = _int(item['ausentes']);
        final justificadas = _int(item['justificadas']);
        final pct = _percentText(item['frequencia_pct']);
        lines.add('- $nome: $presentes presencas, $ausentes faltas, '
            '$justificadas justificadas em $aulas aulas ($pct)');
      }
      lines.add('');
    }

    final sessoes = payload['sessoes'];
    lines.add('DETALHAMENTO POR DATA');
    if (sessoes is! List || sessoes.isEmpty) {
      lines.add('Nenhum registro de chamada no periodo. Pendencias nao sao '
          'contabilizadas como falta.');
    } else {
      for (final rawSessao in sessoes) {
        if (rawSessao is! Map) continue;
        final sessao = Map<String, dynamic>.from(rawSessao);
        final data = _formatIsoDate(sessao['date']) ?? 'data nao informada';
        final disciplina =
            sessao['subject_name']?.toString() ?? 'Geral';
        final slots = _int(sessao['slots_count'], fallback: 1);
        final resumo = _text(sessao['summary']);
        final weekday = _weekdayOf(sessao['date']);
        lines.add('');
        lines.add('$data${weekday == null ? '' : ' ($weekday)'} - '
            '$disciplina ($slots ${slots == 1 ? 'aula' : 'aulas'})');
        lines.add('  Resumo da aula: ${resumo ?? noSummaryLabel}');
        final alunos = sessao['alunos'];
        if (alunos is List && alunos.isNotEmpty) {
          for (final rawAluno in alunos) {
            if (rawAluno is! Map) continue;
            final aluno = Map<String, dynamic>.from(rawAluno);
            final nome = aluno['name']?.toString() ?? 'Aluno sem nome';
            lines.add('  - $nome: ${_studentStatus(aluno, slots)}');
          }
        } else {
          lines.add('  Nenhum aluno registrado nesta chamada.');
        }
      }
    }

    return AttendanceReportData(
      fileName: fileNameFor(roomName: roomName, generatedAt: generatedAt),
      title: 'Frequencia - $roomName',
      lines: lines,
    );
  }

  static String fileNameFor({
    required String roomName,
    required DateTime generatedAt,
  }) {
    final safeRoom = roomName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final y = generatedAt.year.toString().padLeft(4, '0');
    final m = generatedAt.month.toString().padLeft(2, '0');
    final d = generatedAt.day.toString().padLeft(2, '0');
    return 'frequencia-${safeRoom.isEmpty ? 'turma' : safeRoom}-$y-$m-$d.pdf';
  }

  static List<String> _totalLines(Map<String, dynamic> total) {
    final aulas = _int(total['aulas_dadas']);
    final alunoAulas = _int(total['aluno_aulas_total']);
    final presentes = _int(total['presentes']);
    final ausentes = _int(total['ausentes']);
    final justificadas = _int(total['justificadas']);
    final parciais = _int(total['parciais']);
    final previstas = _int(total['previstas_na_grade']);
    final pendentes = _int(total['pendentes_na_grade']);
    final pct = _percentText(total['frequencia_pct']);
    return <String>[
      'RESUMO',
      'Aulas dadas: $aulas | Aluno-aulas registradas: $alunoAulas',
      'Presencas: $presentes | Faltas: $ausentes | Justificadas: $justificadas'
          '${parciais > 0 ? ' | Presencas parciais: $parciais' : ''}',
      'Frequencia: $pct',
      'Aulas previstas na grade: $previstas | Pendentes de chamada: $pendentes',
      pendentes > 0
          ? 'Pendencias nao entram no calculo como falta.'
          : 'Sem pendencias de chamada no periodo.',
    ];
  }

  static String _studentStatus(Map<String, dynamic> aluno, int slots) {
    final status = aluno['status']?.toString();
    final attended = (aluno['attended_slots'] as num?)?.toInt();
    final notes = _text(aluno['notes']);
    final suffix = notes == null ? '' : ' (obs.: $notes)';
    switch (status) {
      case 'present':
        if (attended == null || attended >= slots) {
          return 'presente$suffix';
        }
        if (attended <= 0) return 'ausente (0 de $slots aulas)$suffix';
        return 'presente em $attended de $slots aulas$suffix';
      case 'justified':
        return 'falta justificada$suffix';
      case 'absent':
        return 'ausente$suffix';
      default:
        return 'pendente (sem registro)$suffix';
    }
  }

  static String? _weekdayOf(Object? isoDate) {
    final parsed = DateTime.tryParse(isoDate?.toString() ?? '');
    if (parsed == null) return null;
    final index = parsed.weekday - 1;
    if (index < 0 || index >= _weekdays.length) return null;
    return _weekdays[index];
  }

  static String? _formatIsoDate(Object? value) {
    final raw = value?.toString();
    if (raw == null || raw.isEmpty) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    return '${parsed.day.toString().padLeft(2, '0')}/'
        '${parsed.month.toString().padLeft(2, '0')}/${parsed.year}';
  }

  static String _formatDateTime(DateTime value) {
    final d = value.day.toString().padLeft(2, '0');
    final m = value.month.toString().padLeft(2, '0');
    final h = value.hour.toString().padLeft(2, '0');
    final min = value.minute.toString().padLeft(2, '0');
    return '$d/$m/${value.year} $h:$min';
  }

  static String _percentText(Object? value) {
    if (value is num) return '${value.toStringAsFixed(1)}%';
    return 'sem base de calculo';
  }

  static int _int(Object? value, {int fallback = 0}) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? fallback;
    return fallback;
  }

  static String? _text(Object? value) {
    final raw = value?.toString().trim();
    if (raw == null || raw.isEmpty) return null;
    return raw;
  }
}
