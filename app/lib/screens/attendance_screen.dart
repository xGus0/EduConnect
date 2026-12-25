import 'dart:typed_data';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../models/subject.dart';
import '../services/app_auth.dart';
import '../services/attendance_report.dart';
import '../services/attendance_service.dart';
import '../services/quimica_data.dart';
import '../services/room_catalog.dart';
import '../theme/app_colors.dart';
import '../utils/pdf_generator.dart';
import '../widgets/edu_animated_icon.dart';
import '../widgets/edu_button.dart';

const _defaultRoomId = 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c';
const _defaultRoomName = '2 Química';

const _colorPresent = Color(0xFF10B981);
const _colorAbsent = Color(0xFFEF4444);
const _colorJustified = Color(0xFFF59E0B);

typedef AttendanceDataLoader = Future<AttendanceSessionData> Function({
  required String roomId,
  required DateTime date,
  String? subjectId,
});

typedef AttendanceDataSaver = Future<bool> Function({
  required String roomId,
  required DateTime date,
  required List<AttendanceStudent> students,
  String? subjectId,
  int? slotsCount,
  String? summary,
});

typedef AttendanceReportLoader = Future<Map<String, dynamic>> Function({
  required String roomId,
  String? subjectId,
  DateTime? from,
  DateTime? to,
  String? accountId,
});

typedef AttendanceHistoricalSummaryLoader = Future<Map<String, dynamic>>
    Function({
  required String roomId,
  String? subjectId,
  DateTime? from,
  DateTime? to,
  String? accountId,
});

typedef AttendanceReportFileSaver = Future<String?> Function({
  required String name,
  Uint8List? bytes,
  String fileExtension,
  required MimeType mimeType,
  String? customMimeType,
});

class AttendanceScreen extends StatefulWidget {
  final bool isModal;
  final VoidCallback? onBackWithoutHistory;
  final String roomId;
  final String roomName;
  final List<AttendanceStudent>? initialStudents;
  final String initialScope;
  final int initialSlotsCount;
  final String? initialSubjectId;
  final AttendanceDataLoader? loadAttendance;
  final AttendanceDataSaver? saveAttendance;
  final AttendanceHistoricalSummaryLoader? loadSummary;
  final AttendanceReportLoader? loadReport;
  final AttendanceReportFileSaver? saveReportFile;

  const AttendanceScreen({
    super.key,
    this.isModal = false,
    this.onBackWithoutHistory,
    this.roomId = _defaultRoomId,
    this.roomName = _defaultRoomName,
    this.initialStudents,
    this.initialScope = 'room',
    this.initialSlotsCount = 1,
    this.initialSubjectId,
    this.loadAttendance,
    this.saveAttendance,
    this.loadSummary,
    this.loadReport,
    this.saveReportFile,
  });

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  late DateTime _selectedDate;
  late List<AttendanceStudent> _students;
  late int _slotsCount;
  late String _scope;
  String? _selectedSubjectId;
  String? _selectedSubjectName;
  List<Subject> _subjects = [];
  bool _loading = false;
  bool _loadError = false;
  bool _saving = false;
  bool _reportBusy = false;
  bool _hasManualSlotAdjustment = false;
  late final TextEditingController _summaryController;

  @override
  void initState() {
    super.initState();
    _summaryController = TextEditingController();
    _selectedDate = DateTime.now();
    _slotsCount = widget.initialSlotsCount;
    _scope = widget.initialScope;
    _selectedSubjectId = widget.initialSubjectId;

    if (widget.initialStudents != null) {
      _students = List.from(widget.initialStudents!);
    } else if (widget.loadAttendance != null || AppAuth.isSignedIn) {
      _students = [];
      _loadFromBackend();
    } else {
      _students = [];
    }
    _loadSubjects();
  }

  @override
  void dispose() {
    _summaryController.dispose();
    super.dispose();
  }

  Future<void> _loadSubjects() async {
    try {
      final subs = await RoomCatalog.subjects(widget.roomId);
      if (!mounted) return;
      setState(() {
        _subjects = subs;
        if (_selectedSubjectId != null) {
          final match = subs.where((s) => s.id == _selectedSubjectId);
          if (match.isNotEmpty) {
            _selectedSubjectName = match.first.name;
          }
        }
      });
      _inferSlotsCount();
    } catch (_) {}
  }

  void _inferSlotsCount() {
    if (_selectedSubjectName == null || _selectedSubjectName!.isEmpty) return;
    const weekdayNames = {
      DateTime.monday: 'segunda-feira',
      DateTime.tuesday: 'terça-feira',
      DateTime.wednesday: 'quarta-feira',
      DateTime.thursday: 'quinta-feira',
      DateTime.friday: 'sexta-feira',
      DateTime.saturday: 'sábado',
      DateTime.sunday: 'domingo',
    };
    final dayStr = weekdayNames[_selectedDate.weekday];
    if (dayStr == null) return;
    final normalized = QuimicaData.normalizeName(_selectedSubjectName!);
    final matching = QuimicaData.weeklySlots
        .where((s) =>
            s.dayOfWeek.toLowerCase() == dayStr &&
            QuimicaData.normalizeName(s.subjectName) == normalized)
        .length;
    if (matching > 0) {
      setState(() => _slotsCount = matching.clamp(1, 6));
    }
  }

  String _blockDescription(int slots) {
    switch (slots) {
      case 1:
        return 'Chamada referente a 1 aula (aula simples)';
      case 2:
        return 'Chamada referente a 2 aulas (bloco duplo)';
      case 3:
        return 'Chamada referente a 3 aulas (bloco triplo)';
      case 4:
        return 'Chamada referente a 4 aulas (bloco quádruplo)';
      case 5:
        return 'Chamada referente a 5 aulas (bloco quíntuplo)';
      case 6:
        return 'Chamada referente a 6 aulas (bloco sêxtuplo)';
      default:
        return 'Chamada referente a $slots aulas';
    }
  }

  /// Rótulo curto do bloco, para caber na faixa de chips.
  String _blockShort(int slots) {
    switch (slots) {
      case 1:
        return 'aula simples';
      case 2:
        return 'bloco duplo';
      case 3:
        return 'bloco triplo';
      case 4:
        return 'bloco quádruplo';
      case 5:
        return 'bloco quíntuplo';
      default:
        return 'bloco sêxtuplo';
    }
  }

  Future<void> _loadFromBackend() async {
    setState(() {
      _loading = true;
      _loadError = false;
    });
    final loader = widget.loadAttendance ?? AttendanceService.loadAttendance;
    final sessionData = await loader(
      roomId: widget.roomId,
      date: _selectedDate,
      subjectId: _selectedSubjectId,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (!sessionData.isAvailable) {
        _loadError = true;
        _students = [];
        _scope = 'self';
        return;
      }
      _loadError = false;
      _students = sessionData.students;
      _scope = sessionData.scope;
      final loadedSummary = sessionData.summary;
      _summaryController.text = loadedSummary ?? '';
      if (sessionData.sessionId != null) {
        _slotsCount = sessionData.slotsCount.clamp(1, 6);
      } else if (!_hasManualSlotAdjustment) {
        _slotsCount = sessionData.slotsCount.clamp(1, 6);
      }
    });
  }

  Future<void> _handleSave() async {
    if (_saving) return;
    final explicitStudents = _students.where((s) => s.status != null).toList();
    if (explicitStudents.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nenhum aluno com presença definida para salvar.'),
          backgroundColor: AppColors.purple,
        ),
      );
      return;
    }
    setState(() => _saving = true);
    // Normaliza a presença parcial antes de enviar: presente exige 1..N,
    // ausente 0 e justificado o bloco inteiro. Valores fora da faixa nunca
    // são enviados ao backend.
    for (final s in explicitStudents) {
      if (s.status == AttendanceStatus.present) {
        final value = s.attendedSlots ?? _slotsCount;
        s.attendedSlots = value.clamp(1, _slotsCount);
      } else if (s.status == AttendanceStatus.absent) {
        s.attendedSlots = 0;
      } else if (s.status == AttendanceStatus.justified) {
        s.attendedSlots = _slotsCount;
      }
    }
    final saver = widget.saveAttendance ?? AttendanceService.saveAttendance;
    final success = await saver(
      roomId: widget.roomId,
      date: _selectedDate,
      students: explicitStudents,
      subjectId: _selectedSubjectId,
      slotsCount: _slotsCount,
      summary: _summaryController.text.trim(),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text(success
            ? 'Chamada salva com sucesso no servidor!'
            : 'Não foi possível salvar a chamada. Tente novamente.'),
        backgroundColor: success ? _colorPresent : AppColors.purple,
      ),
    );
  }

  void _markAllPresent() {
    setState(() {
      for (final s in _students) {
        s.status = AttendanceStatus.present;
        s.attendedSlots = _slotsCount;
      }
    });
  }

  /// Mantém a presença parcial dentro do bloco atual (1..N).
  void _clampAttendedSlots() {
    for (final s in _students) {
      final value = s.attendedSlots;
      if (value == null) continue;
      s.attendedSlots = value.clamp(1, _slotsCount);
    }
  }

  Future<void> _selectDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2026, 1, 1),
      lastDate: DateTime(2026, 12, 31),
    );
    if (picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = picked;
        _hasManualSlotAdjustment = false;
      });
      _inferSlotsCount();
      await _loadFromBackend();
    }
  }

  /// Abre a edição do resumo/assunto da aula. Campo opcional: fechar sem
  /// escrever mantém a ocorrência registrada normalmente.
  Future<void> _editLessonSummary() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        return Container(
          padding:
              EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Resumo da aula',
                    style: Theme.of(ctx)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Opcional. A aula continua registrada mesmo sem resumo.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('lesson-summary-field'),
                    controller: _summaryController,
                    autofocus: true,
                    maxLength: 300,
                    minLines: 2,
                    maxLines: 4,
                    decoration: InputDecoration(
                      hintText: 'Assunto tratado na aula',
                      counterText: '',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    key: const ValueKey('save-lesson-summary-button'),
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Concluir'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (mounted) setState(() {});
  }

  /// Gera e exporta o relatório de frequência em PDF.
  ///
  /// Usa o backend (`attendance_report`) como fonte; se o backend recusar ou
  /// estiver indisponível, informa a indisponibilidade e NÃO gera documento
  /// com dados inventados.
  Future<void> _exportReportPdf() async {
    if (_reportBusy) return;
    setState(() => _reportBusy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final loader = widget.loadReport ?? AttendanceService.loadReport;
      final payload = await loader(
        roomId: widget.roomId,
        subjectId: _selectedSubjectId,
      );
      if (!mounted) return;
      if (payload['is_available'] == false) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
                'Relatório indisponível: nenhum dado de frequência foi retornado.'),
          ),
        );
        return;
      }
      final report = AttendanceReport.build(
        payload: payload,
        roomName: widget.roomName,
        generatedAt: DateTime.now(),
        subjectName: _selectedSubjectName,
      );
      final bytes = PdfGenerator.generatePaginated(
        report.title,
        report.lines,
        footerLabel: 'EduConnect - controle interno',
      );
      final saver = widget.saveReportFile ?? FileSaver.instance.saveAs;
      final savedPath = await saver(
        name: report.fileName.replaceAll(RegExp(r'\.pdf$'), ''),
        bytes: bytes,
        fileExtension: 'pdf',
        mimeType: MimeType.custom,
        customMimeType: 'application/pdf',
      );
      if (savedPath == null || savedPath.trim().isEmpty) {
        return;
      }
      messenger.showSnackBar(
        SnackBar(content: Text('Relatório gerado: ${report.fileName}')),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
            content: Text('Não foi possível gerar o relatório PDF.')),
      );
    } finally {
      if (mounted) setState(() => _reportBusy = false);
    }
  }

  Future<void> _showHistoricalSummary(BuildContext context) async {
    final loader = widget.loadSummary ?? AttendanceService.loadSummary;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final scheme = theme.colorScheme;
        return FutureBuilder<Map<String, dynamic>>(
          future: loader(
            roomId: widget.roomId,
            subjectId: _selectedSubjectId,
          ),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return Container(
                padding: const EdgeInsets.all(32),
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: const Center(
                  child: EduAnimatedIcon(
                    iconName: 'blocks-shuffle-loading',
                    size: 36,
                  ),
                ),
              );
            }
            final summary = snapshot.data;
            final isAvailable = summary != null &&
                summary['is_available'] != false &&
                !snapshot.hasError;

            if (!isAvailable) {
              return Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: SafeArea(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color:
                                scheme.onSurfaceVariant.withValues(alpha: 0.3),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Histórico de Frequência Ponderada',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: scheme.errorContainer.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: scheme.error.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(LucideIcons.alertCircle,
                                color: scheme.error, size: 20),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Histórico indisponível no momento. Não foi possível carregar as métricas.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onErrorContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: const Text('Fechar'),
                      ),
                    ],
                  ),
                ),
              );
            }

            final total = summary['total'] as Map<String, dynamic>?;
            final aulas = (total?['aulas_dadas'] as num?)?.toInt() ?? 0;
            final presentes = (total?['presentes'] as num?)?.toInt() ?? 0;
            final ausentes = (total?['ausentes'] as num?)?.toInt() ?? 0;
            final justificadas = (total?['justificadas'] as num?)?.toInt() ?? 0;
            final pct = total?['frequencia_pct'] as num?;
            final pctText = pct != null ? '${pct.toStringAsFixed(1)}%' : '--';

            return Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: SafeArea(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: scheme.onSurfaceVariant.withValues(alpha: 0.3),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Histórico de Frequência Ponderada',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Métricas acumuladas calculadas com peso por aula (slots).',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _buildKpiItem('Aulas dadas', '$aulas', scheme.primary),
                        _buildKpiItem('Presentes', '$presentes', _colorPresent),
                        _buildKpiItem('Faltas', '$ausentes', _colorAbsent),
                        _buildKpiItem(
                            'Justificadas', '$justificadas', _colorJustified),
                        _buildKpiItem('Presença', pctText, scheme.tertiary),
                      ],
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('Fechar'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  int get _presentCount =>
      _students.where((s) => s.status == AttendanceStatus.present).length;
  int get _absentCount =>
      _students.where((s) => s.status == AttendanceStatus.absent).length;
  int get _justifiedCount =>
      _students.where((s) => s.status == AttendanceStatus.justified).length;
  int get _recordedCount => _presentCount + _absentCount + _justifiedCount;
  int get _totalCount => _students.length;
  double get _presenceRate =>
      _recordedCount == 0 ? 0.0 : (_presentCount / _recordedCount) * 100.0;
  bool get _hasUnrecordedStudents => _students.any((s) => s.status == null);

  Widget _buildDraftNotice(ColorScheme scheme) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: scheme.tertiary.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.info, size: 16, color: scheme.tertiary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Rascunho não finalizado: sem registro = pendente. Use \'Todos Presentes\' ou marque aluno por aluno.',
              style: TextStyle(
                fontSize: 11,
                color: scheme.onTertiaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = scheme.brightness == Brightness.dark;

    final dateFormatted =
        '${_selectedDate.day.toString().padLeft(2, '0')}/${_selectedDate.month.toString().padLeft(2, '0')}/${_selectedDate.year}';
    final registered = _students.where((s) => s.status != null).length;
    final pending = _students.length - registered;

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        leading: widget.onBackWithoutHistory != null &&
                !Navigator.of(context).canPop()
            ? BackButton(onPressed: widget.onBackWithoutHistory)
            : null,
        title: const Text('Frequência',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
        actions: [
          IconButton(
            tooltip: 'Histórico de Frequência',
            icon: const EduAnimatedIcon(
              iconName: 'confirm-square-twotone',
              size: 20,
            ),
            onPressed: () => _showHistoricalSummary(context),
          ),
          IconButton(
            key: const ValueKey('export-attendance-report-button'),
            tooltip: 'Relatório de frequência em PDF',
            icon: const Icon(LucideIcons.fileDown, size: 20),
            onPressed: _reportBusy ? null : _exportReportPdf,
          ),
          IconButton(
            tooltip: 'Alterar data da chamada',
            icon: const EduAnimatedIcon(
              iconName: 'calendar-twotone',
              size: 20,
            ),
            onPressed: _selectDate,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(widget.roomName, style: theme.textTheme.titleSmall),
              ),
            ),
            // ── Contexto: disciplina + data ──────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: LayoutBuilder(builder: (context, constraints) {
                final narrow = constraints.maxWidth <
                    MediaQuery.textScalerOf(context).scale(330);
                final subject = PopupMenuButton<String?>(
                  tooltip: 'Escolher disciplina',
                  onSelected: (val) {
                    setState(() {
                      _selectedSubjectId = val;
                      _hasManualSlotAdjustment = false;
                      if (val == null) {
                        _selectedSubjectName = null;
                      } else {
                        final match = _subjects.where((s) => s.id == val);
                        _selectedSubjectName =
                            match.isNotEmpty ? match.first.name : null;
                      }
                    });
                    _inferSlotsCount();
                    _loadFromBackend();
                  },
                  constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                  itemBuilder: (context) => [
                    const PopupMenuItem<String?>(
                      value: null,
                      child: Text('Geral (todas as disciplinas)'),
                    ),
                    ..._subjects.map(
                      (sub) => PopupMenuItem<String?>(
                        value: sub.id,
                        child: Text(sub.name),
                      ),
                    ),
                  ],
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 11),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(LucideIcons.bookOpen, size: 15),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _selectedSubjectName ??
                                'Geral (todas as disciplinas)',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Icon(LucideIcons.chevronDown,
                            size: 14, color: scheme.onSurfaceVariant),
                      ],
                    ),
                  ),
                );
                final date = InkWell(
                  onTap: _selectDate,
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 12),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(LucideIcons.calendarDays,
                            size: 14, color: scheme.onPrimaryContainer),
                        const SizedBox(width: 6),
                        Text(
                          dateFormatted,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
                if (narrow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [subject, const SizedBox(height: 8), date],
                  );
                }
                return Row(children: [
                  Expanded(child: subject),
                  const SizedBox(width: 8),
                  date
                ]);
              }),
            ),

            // ── Faixa de chips: bloco, resumo e ações rápidas ────────────
            SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                children: [
                  _chip(
                    scheme,
                    icon: LucideIcons.clock,
                    label:
                        '$_slotsCount ${_slotsCount == 1 ? 'aula' : 'aulas'} · ${_blockShort(_slotsCount)}',
                    tooltip: _blockDescription(_slotsCount),
                  ),
                  if (_scope == 'room') ...[
                    const SizedBox(width: 4),
                    IconButton(
                      key: const ValueKey('slot-decrement-btn'),
                      tooltip: 'Menos uma aula no bloco',
                      icon: const Icon(LucideIcons.minus, size: 14),
                      visualDensity: VisualDensity.compact,
                      onPressed: _slotsCount > 1
                          ? () => setState(() {
                                _hasManualSlotAdjustment = true;
                                _slotsCount--;
                                _clampAttendedSlots();
                              })
                          : null,
                    ),
                    IconButton(
                      key: const ValueKey('slot-increment-btn'),
                      tooltip: 'Mais uma aula no bloco',
                      icon: const Icon(LucideIcons.plus, size: 14),
                      visualDensity: VisualDensity.compact,
                      onPressed: _slotsCount < 6
                          ? () => setState(() {
                                _hasManualSlotAdjustment = true;
                                _slotsCount++;
                                _clampAttendedSlots();
                              })
                          : null,
                    ),
                    const SizedBox(width: 8),
                    _chip(
                      scheme,
                      key: const ValueKey('lesson-summary-button'),
                      icon: LucideIcons.notebookPen,
                      label: _summaryController.text.trim().isEmpty
                          ? 'Resumo'
                          : 'Resumo ✓',
                      tooltip: _summaryController.text.trim().isEmpty
                          ? 'Resumo da aula: não informado (opcional)'
                          : 'Resumo da aula: preenchido',
                      onTap: _editLessonSummary,
                    ),
                    const SizedBox(width: 8),
                    _chip(
                      scheme,
                      key: const ValueKey('mark-all-present-button'),
                      icon: LucideIcons.checkCheck,
                      label: 'Todos Presentes',
                      color: _colorPresent,
                      onTap: _markAllPresent,
                    ),
                  ],
                  if (_scope == 'self')
                    _chip(
                      scheme,
                      icon: LucideIcons.user,
                      label: 'Minha Frequência',
                    ),
                ],
              ),
            ),

            // ── Resumo em uma linha (substitui o banner de 5 KPIs) ──────
            Container(
              key: const ValueKey('attendance-summary-strip'),
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(LucideIcons.chartColumn,
                      size: 14, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '$registered de $_totalCount registrados · $pending '
                      '${pending == 1 ? 'pendente' : 'pendentes'} · '
                      '${_presenceRate.toStringAsFixed(0)}% de presença',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Students Attendance List
            Expanded(
              child: _loading
                  ? const Center(
                      child: EduAnimatedIcon(
                        iconName: 'blocks-shuffle-loading',
                        size: 36,
                      ),
                    )
                  : _loadError
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(LucideIcons.alertCircle,
                                    size: 36, color: scheme.error),
                                const SizedBox(height: 12),
                                Text(
                                  'Frequência indisponível',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Chamada indisponível. Não foi possível carregar os dados desta turma e data.',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                FilledButton.icon(
                                  onPressed: _loadFromBackend,
                                  icon: const Icon(LucideIcons.refreshCw,
                                      size: 14),
                                  label: const Text('Tentar novamente'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : _students.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(LucideIcons.users,
                                        size: 36,
                                        color: scheme.onSurfaceVariant),
                                    const SizedBox(height: 12),
                                    Text(
                                      'Nenhum aluno encontrado para esta turma.',
                                      textAlign: TextAlign.center,
                                      style:
                                          theme.textTheme.bodyMedium?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                              itemCount: _students.length +
                                  (_hasUnrecordedStudents ? 1 : 0),
                              itemBuilder: (context, index) {
                                if (_hasUnrecordedStudents && index == 0) {
                                  return _buildDraftNotice(scheme);
                                }
                                final studentIndex =
                                    _hasUnrecordedStudents ? index - 1 : index;
                                final student = _students[studentIndex];
                                return _buildStudentCard(student);
                              },
                            ),
            ),

            // Bottom Save Action
            if (_scope == 'room')
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF141724) : Colors.white,
                  border: Border(
                    top: BorderSide(
                      color: isDark
                          ? const Color(0xFF2E344E)
                          : const Color(0xFFE2E4EB),
                    ),
                  ),
                ),
                child: EduButton(
                  key: const ValueKey('save-attendance-button'),
                  label: _saving
                      ? 'Salvando no servidor...'
                      : 'Finalizar e Salvar Chamada',
                  iconWidget: const EduAnimatedIcon(
                    iconName: 'confirm-square-twotone',
                    size: 20,
                    color: Colors.white,
                  ),
                  isLoading: _saving,
                  onPressed: _saving ? null : _handleSave,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Item compacto de KPI usado no diálogo de histórico.
  Widget _buildKpiItem(String label, String value, Color color) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w500),
        ),
      ],
    );
  }

  /// Chip compacto de contexto/ação usado na faixa superior da tela.
  Widget _chip(
    ColorScheme scheme, {
    Key? key,
    required IconData icon,
    required String label,
    String? tooltip,
    Color? color,
    VoidCallback? onTap,
  }) {
    final fg = color ?? scheme.onSurface;
    final bg = color == null
        ? scheme.surfaceContainerHigh
        : Color.alphaBlend(color.withValues(alpha: 0.14), scheme.surface);
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
    final wrapped = onTap == null
        ? content
        : InkWell(
            key: key,
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: content,
          );
    if (tooltip == null) return wrapped;
    return Tooltip(message: tooltip, child: wrapped);
  }

  Widget _buildStudentCard(AttendanceStudent student) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    Color badgeBg;
    Color badgeText;
    String statusLabel;

    switch (student.status) {
      case AttendanceStatus.present:
        badgeBg = _colorPresent.withValues(alpha: 0.15);
        badgeText = _colorPresent;
        statusLabel = 'Presente';
        break;
      case AttendanceStatus.justified:
        badgeBg = _colorJustified.withValues(alpha: 0.15);
        badgeText = _colorJustified;
        statusLabel = 'Justificado';
        break;
      case AttendanceStatus.absent:
        badgeBg = _colorAbsent.withValues(alpha: 0.15);
        badgeText = _colorAbsent;
        statusLabel = 'Ausente';
        break;
      case null:
        badgeBg =
            isDark ? Colors.white12 : Colors.black.withValues(alpha: 0.08);
        badgeText = isDark ? Colors.white70 : AppColors.muted;
        statusLabel = 'Pendente';
        break;
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: isDark ? const Color(0xFF1E2235) : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isDark ? const Color(0xFF2E344E) : const Color(0xFFE2E4EB),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 15,
                  backgroundColor: AppColors.purple.withValues(alpha: 0.15),
                  child: Text(
                    student.name.isNotEmpty
                        ? student.name.substring(0, 1).toUpperCase()
                        : 'A',
                    style: const TextStyle(
                        color: AppColors.purple, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(student.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                              height: 1.15)),
                      Row(
                        children: [
                          Expanded(
                            child: Text('ID ${student.accountId}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 11, color: AppColors.muted)),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: badgeBg,
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(statusLabel,
                                style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: badgeText)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _buildStatusButton(
                    student: student,
                    targetStatus: AttendanceStatus.present,
                    label: 'Presente',
                    svgIconName: 'confirm-square-twotone',
                    activeColor: _colorPresent,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _buildStatusButton(
                    student: student,
                    targetStatus: AttendanceStatus.absent,
                    label: 'Ausente',
                    svgIconName: 'close-square-twotone',
                    activeColor: _colorAbsent,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _buildStatusButton(
                    student: student,
                    targetStatus: AttendanceStatus.justified,
                    label: 'Justificar',
                    svgIconName: 'hazard-lights-off-loop',
                    activeColor: _colorJustified,
                  ),
                ),
              ],
            ),
            if (student.status == AttendanceStatus.present &&
                _slotsCount > 1) ...[
              const SizedBox(height: 6),
              _buildPartialSlotsControl(student),
            ],
          ],
        ),
      ),
    );
  }

  /// Controle de presença parcial: quantas das N aulas do bloco o aluno
  /// assistiu. Só aparece em blocos com mais de uma aula e para alunos
  /// marcados como presentes — pendente nunca vira presença nem falta.
  Widget _buildPartialSlotsControl(AttendanceStudent student) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final attended = student.attendedFor(_slotsCount);
    final isPartial = attended > 0 && attended < _slotsCount;
    final accent = isPartial ? _colorJustified : _colorPresent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.clock, size: 14, color: accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Aulas assistidas: $attended de $_slotsCount'
              '${isPartial ? ' (presença parcial)' : ''}',
              style:
                  const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
            ),
          ),
          IconButton(
            key: ValueKey('partial-slots-dec-${student.accountId}'),
            icon: const Icon(LucideIcons.minus, size: 14),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            onPressed: attended > 1
                ? () => setState(() {
                      student.attendedSlots = attended - 1;
                    })
                : null,
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '$attended',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: scheme.onSurface,
              ),
            ),
          ),
          IconButton(
            key: ValueKey('partial-slots-inc-${student.accountId}'),
            icon: const Icon(LucideIcons.plus, size: 14),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            onPressed: attended < _slotsCount
                ? () => setState(() {
                      student.attendedSlots = attended + 1;
                    })
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildStatusButton({
    required AttendanceStudent student,
    required AttendanceStatus targetStatus,
    required String label,
    required String svgIconName,
    required Color activeColor,
  }) {
    final isSelected = student.status == targetStatus;
    final iconColor = isSelected ? Colors.white : activeColor;
    return OutlinedButton.icon(
      key: ValueKey('status-btn-${student.accountId}-${targetStatus.name}'),
      onPressed: () {
        setState(() {
          student.status = targetStatus;
          switch (targetStatus) {
            case AttendanceStatus.present:
              final current = student.attendedSlots ?? _slotsCount;
              student.attendedSlots = current.clamp(1, _slotsCount);
              break;
            case AttendanceStatus.absent:
              student.attendedSlots = 0;
              break;
            case AttendanceStatus.justified:
              student.attendedSlots = _slotsCount;
              break;
          }
        });
      },
      icon: EduAnimatedIcon(
        iconName: svgIconName,
        size: 14,
        color: iconColor,
      ),
      label: Text(label,
          style: TextStyle(
              fontSize: 11, fontWeight: FontWeight.w700, color: iconColor)),
      style: OutlinedButton.styleFrom(
        backgroundColor: isSelected ? activeColor : Colors.transparent,
        side: BorderSide(color: activeColor.withValues(alpha: 0.5)),
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }
}
