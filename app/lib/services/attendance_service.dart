import 'app_auth.dart';

enum AttendanceStatus { present, absent, justified }

class AttendanceStudent {
  final String accountId;
  final String name;
  final String username;
  final String? email;
  final String role;
  AttendanceStatus? status;
  String? notes;

  /// Quantidade de aulas efetivamente assistidas dentro do bloco de
  /// [AttendanceSessionData.slotsCount]. `null` significa "bloco inteiro"
  /// (compatível com registros anteriores à presença parcial).
  int? attendedSlots;

  AttendanceStudent({
    required this.accountId,
    required this.name,
    required this.username,
    this.email,
    required this.role,
    this.status,
    this.notes,
    this.attendedSlots,
  });

  factory AttendanceStudent.fromJson(Map<String, dynamic> json) {
    AttendanceStatus? parsedStatus;
    switch (json['status']) {
      case 'present':
        parsedStatus = AttendanceStatus.present;
        break;
      case 'justified':
        parsedStatus = AttendanceStatus.justified;
        break;
      case 'absent':
        parsedStatus = AttendanceStatus.absent;
        break;
      default:
        parsedStatus = null;
        break;
    }
    return AttendanceStudent(
      accountId: json['account_id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      username: json['username']?.toString() ?? '',
      email: json['email']?.toString(),
      role: json['role']?.toString() ?? 'student',
      status: parsedStatus,
      notes: json['notes']?.toString(),
      attendedSlots: (json['attended_slots'] as num?)?.toInt(),
    );
  }

  /// Aulas assistidas sob o contrato de presença parcial.
  ///
  /// Pendente (sem status) devolve 0 e NÃO é falta; ausente devolve 0;
  /// justificado conta o bloco inteiro; presente usa [attendedSlots] quando
  /// informado, senão o bloco inteiro.
  int attendedFor(int slotsCount) {
    switch (status) {
      case AttendanceStatus.present:
        final value = attendedSlots;
        if (value == null) return slotsCount;
        return value.clamp(0, slotsCount);
      case AttendanceStatus.justified:
        return slotsCount;
      case AttendanceStatus.absent:
      case null:
        return 0;
    }
  }

  Map<String, dynamic> toJson() => {
        'account_id': accountId,
        if (status != null) 'status': status!.name,
        if (notes != null && notes!.isNotEmpty) 'notes': notes,
        if (attendedSlots != null) 'attended_slots': attendedSlots,
      };
}

/// Canonical contract (Specs 34 & 42) - Aulas x Aluno-Aulas:
/// - Ocorrência lecionada: data / disciplina / horários (slotsCount entre 1 e 6).
/// - Escopo da sala ('room'):
///   * 'aulas_dadas': aulas físicas únicas lecionadas (soma dos slots_count das sessões).
///   * 'aluno_aulas_total': denominador agregado de oportunidades de presença (soma dos registros * slots_count).
/// - Escopo individual do aluno ('self'):
///   * 'aulas_dadas' e 'aluno_aulas_total' coincidem com a carga individual de slots do estudante.
/// - Presença parcial por aluno:
///   * Quantidade de slots assistida pelo aluno, não o bloco inteiro unificado.
class AttendanceSessionData {
  final String roomId;
  final DateTime date;
  final String? sessionId;
  final List<AttendanceStudent> students;
  final int slotsCount;
  final String scope;
  final bool isAvailable;

  /// Resumo/assunto da aula. Opcional por definição: a ocorrência existe
  /// mesmo quando o campo está vazio.
  final String? summary;

  const AttendanceSessionData({
    required this.roomId,
    required this.date,
    this.sessionId,
    required this.students,
    this.slotsCount = 1,
    this.scope = 'self',
    this.isAvailable = true,
    this.summary,
  });

  int get presentCount =>
      students.where((s) => s.status == AttendanceStatus.present).length;
  int get absentCount =>
      students.where((s) => s.status == AttendanceStatus.absent).length;
  int get justifiedCount =>
      students.where((s) => s.status == AttendanceStatus.justified).length;
  int get unrecordedCount =>
      students.where((s) => s.status == null).length;
  int get totalCount => students.length;
  int get recordedCount => presentCount + absentCount + justifiedCount;

  double get presencePercentage =>
      recordedCount == 0 ? 0.0 : (presentCount / recordedCount) * 100.0;
}

class AttendanceService {
  AttendanceService._();

  static String _formatDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static Future<AttendanceSessionData> loadAttendance({
    required String roomId,
    required DateTime date,
    String? subjectId,
  }) async {
    final dateStr = _formatDate(date);
    try {
      final response = await AppAuth.authenticatedRequest(
        'get_attendance',
        {
          'room_id': roomId,
          'date': dateStr,
          if (subjectId != null) 'subject_id': subjectId,
        },
        function: 'educonnect-academic',
      );

      final rawStudents = response['students'];
      final List<AttendanceStudent> studentsList = [];
      if (rawStudents is List) {
        for (final item in rawStudents) {
          if (item is Map<String, dynamic>) {
            studentsList.add(AttendanceStudent.fromJson(item));
          } else if (item is Map) {
            studentsList.add(AttendanceStudent.fromJson(
                Map<String, dynamic>.from(item)));
          }
        }
      }

      final slotsCount = (response['slots_count'] as num?)?.toInt() ?? 1;
      final rawScope = response['escopo']?.toString();
      final scope = (rawScope == 'room') ? 'room' : 'self';
      final rawSummary = response['summary']?.toString();

      return AttendanceSessionData(
        roomId: roomId,
        date: date,
        sessionId: response['session_id']?.toString(),
        students: studentsList,
        slotsCount: slotsCount,
        scope: scope,
        isAvailable: true,
        summary: (rawSummary == null || rawSummary.trim().isEmpty)
            ? null
            : rawSummary,
      );
    } catch (_) {
      // Return fail-closed unavailable session on network failure or authorization rejection
      return AttendanceSessionData(
        roomId: roomId,
        date: date,
        students: const [],
        slotsCount: 1,
        scope: 'self',
        isAvailable: false,
      );
    }
  }

  static Future<bool> saveAttendance({
    required String roomId,
    required DateTime date,
    required List<AttendanceStudent> students,
    String? subjectId,
    int? slotsCount,
    String? summary,
  }) async {
    final explicitStudents = students.where((s) => s.status != null).toList();
    if (explicitStudents.isEmpty) {
      return false;
    }
    final dateStr = _formatDate(date);
    final recordsPayload = explicitStudents.map((s) => s.toJson()).toList();
    final trimmedSummary = summary?.trim();
    try {
      final response = await AppAuth.authenticatedRequest(
        'save_attendance',
        {
          'room_id': roomId,
          'date': dateStr,
          'records': recordsPayload,
          if (subjectId != null) 'subject_id': subjectId,
          if (slotsCount != null) 'slots_count': slotsCount,
          if (trimmedSummary != null && trimmedSummary.isNotEmpty)
            'summary': trimmedSummary,
        },
        function: 'educonnect-academic',
      );
      return response['total_recorded'] != null;
    } catch (_) {
      return false;
    }
  }

  /// Retorna o resumo acumulado de frequência da sala ou do aluno logado
  static Future<Map<String, dynamic>> loadSummary({
    required String roomId,
    String? subjectId,
    DateTime? from,
    DateTime? to,
    String? accountId,
  }) async {
    try {
      final response = await AppAuth.authenticatedRequest(
        'attendance_summary',
        {
          'room_id': roomId,
          if (subjectId != null) 'subject_id': subjectId,
          if (from != null) 'from': _formatDate(from),
          if (to != null) 'to': _formatDate(to),
          if (accountId != null) 'account_id': accountId,
        },
        function: 'educonnect-academic',
      );
      if (response['total'] != null) {
        return {
          ...Map<String, dynamic>.from(response),
          'is_available': true,
        };
      }
    } catch (_) {}
    return {
      'room_id': roomId,
      'por_disciplina': const <Map<String, dynamic>>[],
      'total': const <String, dynamic>{
        'frequencia_pct': null,
        'presentes': 0,
        'ausentes': 0,
        'justificadas': 0,
        'aulas_dadas': 0,
        'aluno_aulas_total': 0,
        'previstas_na_grade': 0,
      },
      'escopo': 'self',
      'is_available': false,
    };
  }

  /// Relatório detalhado por data/disciplina/aluno, usado no PDF de frequência.
  ///
  /// Devolve `is_available: false` quando o backend recusa ou está
  /// indisponível — nunca inventa registros para preencher o relatório.
  static Future<Map<String, dynamic>> loadReport({
    required String roomId,
    String? subjectId,
    DateTime? from,
    DateTime? to,
    String? accountId,
  }) async {
    try {
      final response = await AppAuth.authenticatedRequest(
        'attendance_report',
        {
          'room_id': roomId,
          if (subjectId != null) 'subject_id': subjectId,
          if (from != null) 'from': _formatDate(from),
          if (to != null) 'to': _formatDate(to),
          if (accountId != null) 'account_id': accountId,
        },
        function: 'educonnect-academic',
      );
      if (response['total'] != null || response['sessoes'] != null) {
        return {
          ...Map<String, dynamic>.from(response),
          'is_available': true,
        };
      }
    } catch (_) {}
    return {
      'room_id': roomId,
      'sessoes': const <Map<String, dynamic>>[],
      'total': const <String, dynamic>{
        'frequencia_pct': null,
        'presentes': 0,
        'ausentes': 0,
        'justificadas': 0,
        'aulas_dadas': 0,
        'aluno_aulas_total': 0,
        'previstas_na_grade': 0,
        'parciais': 0,
        'pendentes_na_grade': 0,
      },
      'escopo': 'self',
      'is_available': false,
    };
  }
}
