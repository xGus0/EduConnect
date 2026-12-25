import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../models/calendar_event.dart';
import '../models/subject.dart';
import '../services/academic_calendar_catalog.dart';
import '../services/app_auth.dart';

/// Modal/screen editor for creating, editing, and cancelling calendar events.
/// Strictly enforces capability roles, subject constraints for teachers,
/// preview before publishing, and read-only protection for imported items.
class AgendaEventEditor extends StatefulWidget {
  const AgendaEventEditor({
    super.key,
    required this.roomId,
    this.roomName,
    this.initialEvent,
    this.initialSubjectId,
    this.initialDate,
    this.capabilities,
    this.availableSubjects = const [],
    this.request,
    this.aiRequest,
    this.textImprovementHandler,
    this.onSaved,
    this.onCancelled,
  });

  final String roomId;
  final String? roomName;
  final CalendarEvent? initialEvent;
  final String? initialSubjectId;
  final DateTime? initialDate;
  final Map<String, dynamic>? capabilities;
  final List<Subject> availableSubjects;
  final CalendarEventsRequest? request;
  final CalendarEventsRequest? aiRequest;
  final Future<String> Function(String text)? textImprovementHandler;
  final ValueChanged<CalendarEvent>? onSaved;
  final ValueChanged<CalendarEvent>? onCancelled;

  static Future<void> show({
    required BuildContext context,
    required String roomId,
    String? roomName,
    CalendarEvent? initialEvent,
    String? initialSubjectId,
    DateTime? initialDate,
    Map<String, dynamic>? capabilities,
    List<Subject> availableSubjects = const [],
    CalendarEventsRequest? request,
    CalendarEventsRequest? aiRequest,
    Future<String> Function(String text)? textImprovementHandler,
    ValueChanged<CalendarEvent>? onSaved,
    ValueChanged<CalendarEvent>? onCancelled,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: AgendaEventEditor(
            roomId: roomId,
            roomName: roomName,
            initialEvent: initialEvent,
            initialSubjectId: initialSubjectId,
            initialDate: initialDate,
            capabilities: capabilities,
            availableSubjects: availableSubjects,
            request: request,
            aiRequest: aiRequest,
            textImprovementHandler: textImprovementHandler,
            onSaved: (ev) {
              Navigator.of(ctx).pop();
              onSaved?.call(ev);
            },
            onCancelled: (ev) {
              Navigator.of(ctx).pop();
              onCancelled?.call(ev);
            },
          ),
        ),
      ),
    );
  }

  @override
  State<AgendaEventEditor> createState() => _AgendaEventEditorState();
}

class _AgendaEventEditorState extends State<AgendaEventEditor> {
  static final tz.Location _fortalezaLocation = (() {
    tz_data.initializeTimeZones();
    return tz.getLocation('America/Fortaleza');
  })();

  final _formKey = GlobalKey<FormState>();

  late String _requestId;
  Map<String, dynamic>? _lastSubmittedPayload;
  late TextEditingController _titleController;
  late TextEditingController _descriptionController;
  late TextEditingController _locationController;

  late String _backendKind;
  late bool _keepNotice;
  late bool _publishNotice;
  late bool _allDay;
  late bool _showDetails;

  String? _selectedSubjectId;
  late DateTime _startDate;
  late DateTime _endDateExclusive;
  TimeOfDay _startTime = const TimeOfDay(hour: 8, minute: 0);
  TimeOfDay _endTime = const TimeOfDay(hour: 9, minute: 30);

  bool _isSubmitting = false;
  String? _errorMessage;

  // AI text improvement state
  bool _isAiBusy = false;
  String? _aiOriginalText;
  String? _aiSuggestedText;
  String? _aiErrorMessage;

  bool get _isImported => widget.initialEvent?.isImported ?? false;
  bool get _isEditing => widget.initialEvent != null;

  String get _roomRole =>
      widget.capabilities?['room_role']?.toString().toLowerCase() ?? 'student';
  bool get _isTeacher => _roomRole == 'teacher';

  bool get _canPublishEvents =>
      widget.capabilities?['can_publish_events'] == true ||
      widget.capabilities?['can_admin'] == true;

  bool get _canPublishNotices {
    if (widget.capabilities == null) return false;
    if (widget.capabilities!.containsKey('can_publish_notices')) {
      return widget.capabilities!['can_publish_notices'] == true ||
          widget.capabilities!['can_admin'] == true;
    }
    final role = _roomRole;
    return role == 'leader' || role == 'admin' || role == 'vice';
  }

  List<String> get _allowedSubjectIds {
    final raw = widget.capabilities?['allowed_subject_ids'];
    if (raw is List) {
      return raw.map((e) => e.toString().toLowerCase()).toList();
    }
    return const [];
  }

  bool get _isTeacherOutsideSubject {
    if (!_isTeacher || !_isEditing) return false;
    final subId = widget.initialEvent?.subjectId?.toLowerCase();
    if (subId == null || subId.isEmpty) return true;
    return !_allowedSubjectIds.contains(subId);
  }

  bool get _canMutate {
    if (_isImported) return false;
    if (!_canPublishEvents) return false;
    if (_isTeacherOutsideSubject) return false;
    return true;
  }

  bool get _isReadOnly => !_canMutate;

  List<Subject> get _filteredSubjects {
    if (_isTeacher) {
      return widget.availableSubjects.where((s) {
        final id = s.id.toLowerCase();
        return _allowedSubjectIds.contains(id);
      }).toList();
    }
    return widget.availableSubjects;
  }

  @override
  void initState() {
    super.initState();
    _requestId =
        'req-${DateTime.now().millisecondsSinceEpoch}-${widget.roomId.hashCode.abs() % 10000}';

    final ev = widget.initialEvent;
    _titleController = TextEditingController(text: ev?.title ?? '');
    _descriptionController = TextEditingController(text: ev?.description ?? '');
    _locationController = TextEditingController(text: ev?.location ?? '');

    if (ev != null) {
      // Preserve existing kind exactly on edit
      _backendKind = ev.kind;
      _allDay = ev.allDay;
      if (ev.startDate != null) {
        _startDate = ev.startDate!;
      } else if (ev.startsAt != null) {
        final fStart = tz.TZDateTime.from(ev.startsAt!, _fortalezaLocation);
        _startDate = DateTime(fStart.year, fStart.month, fStart.day);
      } else {
        _startDate = DateTime.now();
      }
      _endDateExclusive =
          ev.endDateExclusive ?? _startDate.add(const Duration(days: 1));
      if (!_allDay && ev.startsAt != null && ev.endsAt != null) {
        final fStart = tz.TZDateTime.from(ev.startsAt!, _fortalezaLocation);
        final fEnd = tz.TZDateTime.from(ev.endsAt!, _fortalezaLocation);
        _startTime = TimeOfDay(hour: fStart.hour, minute: fStart.minute);
        _endTime = TimeOfDay(hour: fEnd.hour, minute: fEnd.minute);
      }
      _selectedSubjectId = ev.subjectId;
      _keepNotice = true;
      _publishNotice = false;
      // Show details if existing event has description, location, or is timed
      _showDetails =
          ev.description.isNotEmpty || ev.location.isNotEmpty || !_allDay;
    } else {
      // Generic kind 'evento' for new creations
      _backendKind = 'evento';
      _keepNotice = false;
      _publishNotice = false; // Explicitly opt-in: default false
      _allDay = true;
      _showDetails = false;
      final anchor = widget.initialDate ?? DateTime.now();
      _startDate = DateTime(anchor.year, anchor.month, anchor.day);
      _endDateExclusive = _startDate.add(const Duration(days: 1));
      _selectedSubjectId = widget.initialSubjectId;
      if (_isTeacher && _filteredSubjects.isNotEmpty) {
        _selectedSubjectId ??= _filteredSubjects.first.id;
      }
    }
    for (final subject in _filteredSubjects) {
      if (subject.id.toLowerCase() == _selectedSubjectId?.toLowerCase()) {
        _selectedSubjectId = subject.id;
        break;
      }
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    if (_isReadOnly) return;
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime(2025),
      lastDate: DateTime(2028),
    );
    if (mounted && picked != null) {
      setState(() {
        _startDate = DateTime(picked.year, picked.month, picked.day);
        _endDateExclusive = _startDate.add(const Duration(days: 1));
      });
    }
  }

  Future<void> _improveDescriptionWithAi() async {
    if (_isReadOnly || _isAiBusy) return;

    final original = _descriptionController.text;
    final originalTrimmed = original.trim();
    if (originalTrimmed.isEmpty) return;

    // Disclose sending selected text to external AI before request
    final consent = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Melhorar texto com IA?'),
        content: const Text(
          'O texto da descrição será enviado para um serviço externo de inteligência artificial '
          'para correção ortográfica e aprimoramento da clareza. Nenhuma alteração será aplicada '
          'sem a sua confirmação.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Continuar'),
          ),
        ],
      ),
    );

    if (!mounted || consent != true) return;

    setState(() {
      _isAiBusy = true;
      _aiErrorMessage = null;
      _aiSuggestedText = null;
      _aiOriginalText = null;
    });

    try {
      final String suggested;
      if (widget.textImprovementHandler != null) {
        suggested = await widget.textImprovementHandler!(originalTrimmed);
      } else if (widget.aiRequest != null) {
        final res = await widget.aiRequest!(
          'correct_calendar',
          {
            'room_id': widget.roomId,
            'purpose': 'calendar',
            if (_selectedSubjectId != null) 'subject_id': _selectedSubjectId,
            'text': originalTrimmed,
          },
        );
        suggested = (res['text'] as String?)?.trim() ?? '';
      } else {
        final res = await AppAuth.authenticatedRequest(
          'correct_calendar',
          {
            'room_id': widget.roomId,
            'purpose': 'calendar',
            if (_selectedSubjectId != null) 'subject_id': _selectedSubjectId,
            'text': originalTrimmed,
          },
          function: 'educonnect-ai',
        );
        suggested = (res['text'] as String?)?.trim() ?? '';
      }

      if (!mounted) return;

      // Guard against stale edit: if user modified text while async call was running
      if (_descriptionController.text != original) {
        setState(() {
          _isAiBusy = false;
          _aiErrorMessage =
              'O texto foi alterado durante a consulta. A sugestão foi descartada.';
        });
        return;
      }

      // Validate bounded nonempty response
      if (suggested.isEmpty || suggested.length > 8000) {
        setState(() {
          _isAiBusy = false;
          _aiErrorMessage = 'O assistente não retornou uma sugestão válida.';
        });
        return;
      }

      setState(() {
        _isAiBusy = false;
        _aiOriginalText = originalTrimmed;
        _aiSuggestedText = suggested;
      });
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      setState(() {
        _isAiBusy = false;
        _aiErrorMessage =
            'Não foi possível melhorar o texto no momento ($msg). O formulário pode ser preenchido normalmente.';
      });
    }
  }

  Future<void> _submit() async {
    if (_isReadOnly) return;
    if (!_formKey.currentState!.validate()) return;

    if (_isTeacher &&
        (_selectedSubjectId == null || _selectedSubjectId!.isEmpty)) {
      setState(() {
        _errorMessage = 'Professores devem selecionar uma matéria atribuída.';
      });
      return;
    }

    DateTime? startsAt;
    DateTime? endsAt;
    if (!_allDay) {
      final fStart = tz.TZDateTime(
        _fortalezaLocation,
        _startDate.year,
        _startDate.month,
        _startDate.day,
        _startTime.hour,
        _startTime.minute,
      );
      final fEnd = tz.TZDateTime(
        _fortalezaLocation,
        _startDate.year,
        _startDate.month,
        _startDate.day,
        _endTime.hour,
        _endTime.minute,
      );
      if (!fEnd.isAfter(fStart)) {
        setState(() {
          _errorMessage =
              'O horário de término deve ser posterior ao horário de início.';
        });
        return;
      }
      startsAt = fStart;
      endsAt = fEnd;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final title = _titleController.text.trim();

      final eventToSave = CalendarEvent(
        id: widget.initialEvent?.id ?? '',
        roomId: widget.roomId,
        subjectId: _selectedSubjectId,
        title: title,
        description: _descriptionController.text.trim(),
        kind: _backendKind,
        allDay: _allDay,
        timezone: 'America/Fortaleza',
        location: _locationController.text.trim(),
        status: 'published',
        version: widget.initialEvent?.version ?? 1,
        startDate: _allDay ? _startDate : null,
        endDateExclusive: _allDay ? _endDateExclusive : null,
        startsAt: _allDay ? null : startsAt,
        endsAt: _allDay ? null : endsAt,
      );

      final bool? effectivePublishNotice;
      if (!_isEditing) {
        effectivePublishNotice = _canPublishNotices ? _publishNotice : false;
      } else if (!_keepNotice && _canPublishNotices) {
        effectivePublishNotice = _publishNotice;
      } else {
        effectivePublishNotice = null;
      }

      final currentPayload = <String, dynamic>{
        ...eventToSave.toBackendEventPayload(),
        'publish_notice': effectivePublishNotice,
      };
      if (_lastSubmittedPayload != null &&
          !mapEquals(_lastSubmittedPayload, currentPayload)) {
        _requestId =
            'req-${DateTime.now().microsecondsSinceEpoch}-${widget.roomId.hashCode.abs() % 10000}';
      }
      _lastSubmittedPayload = currentPayload;

      final result = await AcademicCalendarCatalog.upsertEvent(
        roomId: widget.roomId,
        event: eventToSave,
        expectedVersion: widget.initialEvent?.version,
        requestId: _requestId,
        publishNotice: effectivePublishNotice,
        request: widget.request,
      );

      if (!result.isSuccess || result.event == null) {
        setState(() {
          _errorMessage =
              result.errorMessage ?? 'Não foi possível salvar o evento.';
        });
        return;
      }

      widget.onSaved?.call(result.event!);
    } catch (e) {
      final msg = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      setState(() {
        _errorMessage = 'Falha ao salvar evento: $msg';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  Future<void> _cancelEvent() async {
    final ev = widget.initialEvent;
    if (ev == null || _isReadOnly) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancelar este evento?'),
        content: const Text(
          'O evento será marcado como cancelado na Agenda e o aviso vinculado será arquivado.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Voltar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Sim, cancelar'),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final result = await AcademicCalendarCatalog.cancelEvent(
        roomId: widget.roomId,
        eventId: ev.id,
        subjectId: ev.subjectId,
        expectedVersion: ev.version,
        requestId: _requestId,
        request: widget.request,
      );

      if (!result.isSuccess || result.event == null) {
        setState(() {
          _errorMessage =
              result.errorMessage ?? 'Não foi possível cancelar o evento.';
        });
        return;
      }

      widget.onCancelled?.call(result.event!);
    } catch (e) {
      setState(() {
        _errorMessage = 'Falha ao cancelar evento: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  String _formatDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  String _formatTime(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  String get _subjectDisplayName {
    if (_selectedSubjectId == null || _selectedSubjectId!.isEmpty) {
      return 'Geral / Nenhuma disciplina';
    }
    final match = widget.availableSubjects
        .where((s) => s.id.toLowerCase() == _selectedSubjectId!.toLowerCase())
        .firstOrNull;
    return match?.name ?? _selectedSubjectId!;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle bar
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Header
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isReadOnly
                            ? 'Detalhes do evento na Agenda'
                            : (_isEditing
                                ? 'Editar publicação na Agenda'
                                : 'Nova publicação na Agenda'),
                        style: text.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        widget.roomName ?? widget.roomId,
                        style: text.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(LucideIcons.x, size: 20),
                  onPressed: () => Navigator.of(context).maybePop(),
                  tooltip: 'Fechar',
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Read-only banner for imported events or unauthorized users
            if (_isReadOnly)
              Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: Row(
                  children: [
                    Icon(LucideIcons.lock, size: 16, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _isImported
                            ? 'Evento importado (somente leitura). Alterações devem ser feitas na origem.'
                            : (_isTeacherOutsideSubject
                                ? 'Somente leitura: você não leciona esta disciplina.'
                                : 'Modo somente leitura. Você não tem permissão para alterar eventos na Agenda.'),
                        style: text.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Error message banner
            if (_errorMessage != null)
              Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(LucideIcons.alertCircle,
                        size: 18, color: scheme.error),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: text.bodySmall?.copyWith(
                          color: scheme.onErrorContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Title input: free text 'O que vai acontecer?'
            if (_isImported)
              SelectableText(_titleController.text, style: text.titleLarge)
            else
              TextFormField(
                key: const Key('agenda_editor_title_input'),
                controller: _titleController,
                enabled: !_isReadOnly,
                maxLength: 160,
                decoration: const InputDecoration(
                  labelText: 'O que vai acontecer?',
                  hintText: 'Ex.: Prova Bimestral, Reunião de Turma',
                  border: OutlineInputBorder(),
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) {
                    return 'Informe o título do evento.';
                  }
                  return null;
                },
                onChanged: (_) => setState(() {}),
              ),
            const SizedBox(height: 14),

            // Subject selector
            DropdownButtonFormField<String?>(
              key: const Key('agenda_editor_subject_dropdown'),
              initialValue: _selectedSubjectId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText:
                    _isTeacher ? 'Disciplina (Obrigatória)' : 'Disciplina',
                border: const OutlineInputBorder(),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
              items: [
                if (!_isTeacher)
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Geral / Nenhuma disciplina'),
                  )
                else if (_selectedSubjectId == null)
                  const DropdownMenuItem<String?>(
                    value: null,
                    enabled: false,
                    child: Text('Selecione uma disciplina'),
                  ),
                for (final sub in _filteredSubjects)
                  DropdownMenuItem<String?>(
                    value: sub.id,
                    child: Text(sub.name, overflow: TextOverflow.ellipsis),
                  ),
                if (_selectedSubjectId != null &&
                    !_filteredSubjects.any((s) =>
                        s.id.toLowerCase() ==
                        _selectedSubjectId!.toLowerCase()))
                  DropdownMenuItem<String?>(
                    value: _selectedSubjectId,
                    enabled: false,
                    child: Text(_subjectDisplayName,
                        overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: _isReadOnly
                  ? null
                  : (val) {
                      setState(() {
                        _selectedSubjectId = val;
                      });
                    },
              validator: (val) {
                if (!_isReadOnly &&
                    _isTeacher &&
                    (val == null || val.isEmpty)) {
                  return 'Selecione uma disciplina atribuída.';
                }
                return null;
              },
            ),
            const SizedBox(height: 14),

            // Date picker
            OutlinedButton.icon(
              onPressed: _isReadOnly ? null : _pickDate,
              icon: const Icon(LucideIcons.calendar, size: 16),
              label: Text(_formatDate(_startDate)),
              style: OutlinedButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                alignment: Alignment.centerLeft,
              ),
            ),
            const SizedBox(height: 14),

            // Notice publication controls (opt-in)
            if (_isEditing) ...[
              SwitchListTile(
                key: const Key('agenda_editor_keep_notice_switch'),
                value: _keepNotice,
                contentPadding: EdgeInsets.zero,
                title: const Text('Manter publicação atual'),
                subtitle: Text(
                  !_canPublishNotices
                      ? 'Sem permissão para alterar avisos da turma.'
                      : (_keepNotice
                          ? 'Preserva a publicação existente em Avisos da turma.'
                          : 'Alterar destino da publicação em Avisos da turma.'),
                  style:
                      text.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
                onChanged: (_isReadOnly || !_canPublishNotices)
                    ? null
                    : (val) {
                        setState(() {
                          _keepNotice = val;
                        });
                      },
              ),
              if (!_keepNotice) ...[
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: CheckboxListTile(
                    key: const Key('agenda_editor_notice_checkbox'),
                    value: _publishNotice,
                    enabled: !_isReadOnly && _canPublishNotices,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Publicar também em Avisos da turma'),
                    subtitle: Text(
                      !_canPublishNotices
                          ? 'Sem permissão para publicar avisos da turma.'
                          : (_publishNotice
                              ? 'Cria ou sincroniza aviso vinculado na aba de Avisos da turma.'
                              : 'Aparece exclusivamente no Calendário e na Semana (arquiva aviso existente).'),
                      style: text.labelSmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    onChanged: (_isReadOnly || !_canPublishNotices)
                        ? null
                        : (v) {
                            if (v != null) setState(() => _publishNotice = v);
                          },
                  ),
                ),
              ],
            ] else ...[
              CheckboxListTile(
                key: const Key('agenda_editor_notice_checkbox'),
                value: _publishNotice,
                enabled: !_isReadOnly && _canPublishNotices,
                contentPadding: EdgeInsets.zero,
                title: const Text('Publicar também em Avisos da turma'),
                subtitle: Text(
                  !_canPublishNotices
                      ? 'Sem permissão para publicar avisos da turma.'
                      : (_publishNotice
                          ? 'Cria um aviso vinculado na aba de Avisos da turma.'
                          : 'Aparece exclusivamente no Calendário e na Semana.'),
                  style:
                      text.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
                onChanged: (_isReadOnly || !_canPublishNotices)
                    ? null
                    : (v) {
                        if (v != null) setState(() => _publishNotice = v);
                      },
              ),
            ],
            const SizedBox(height: 10),

            // Optional details toggle button
            OutlinedButton.icon(
              key: const Key('agenda_editor_details_toggle'),
              onPressed: () {
                setState(() {
                  _showDetails = !_showDetails;
                });
              },
              icon: Icon(
                _showDetails
                    ? LucideIcons.chevronUp
                    : LucideIcons.slidersHorizontal,
                size: 16,
              ),
              label: Text(
                  _showDetails ? 'Ocultar detalhes' : 'Adicionar detalhes'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
            const SizedBox(height: 14),

            // Optional details section (description, location, hours, all-day toggle)
            if (_showDetails) ...[
              // Description input
              if (_isImported)
                SelectableText(_descriptionController.text,
                    style: text.bodyMedium)
              else
                TextFormField(
                  key: const Key('agenda_editor_description_input'),
                  controller: _descriptionController,
                  enabled: !_isReadOnly,
                  maxLines: 2,
                  maxLength: 8000,
                  decoration: const InputDecoration(
                    labelText: 'Descrição (opcional)',
                    hintText: 'Detalhes, capítulos ou orientações',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) {
                    setState(() {
                      if (_aiSuggestedText != null) {
                        _aiSuggestedText = null;
                        _aiOriginalText = null;
                      }
                    });
                  },
                ),
              const SizedBox(height: 6),

              // AI text improvement button
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  key: const Key('agenda_editor_ai_improve_button'),
                  onPressed: (!_isReadOnly &&
                          !_isAiBusy &&
                          _descriptionController.text.trim().isNotEmpty)
                      ? _improveDescriptionWithAi
                      : null,
                  icon: _isAiBusy
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(LucideIcons.sparkles, size: 14),
                  label: Text(
                      _isAiBusy ? 'Melhorando texto...' : 'Melhorar texto'),
                  style: OutlinedButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ),

              // AI suggestion preview card (with Accept/Discard)
              if (_aiSuggestedText != null) ...[
                Container(
                  key: const Key('agenda_editor_ai_preview_card'),
                  margin: const EdgeInsets.only(top: 8, bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: scheme.primary.withValues(alpha: 0.4)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(LucideIcons.sparkles,
                              size: 16, color: scheme.primary),
                          const SizedBox(width: 6),
                          Text(
                            'Sugestão do assistente',
                            style: text.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: scheme.primary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Original:',
                        style: text.labelSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        _aiOriginalText ?? '',
                        style: text.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Sugestão:',
                        style: text.labelSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      Text(
                        _aiSuggestedText!,
                        style: text.bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            key: const Key('agenda_editor_ai_discard_button'),
                            onPressed: () {
                              setState(() {
                                _aiSuggestedText = null;
                                _aiOriginalText = null;
                              });
                            },
                            child: const Text('Descartar'),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            key: const Key('agenda_editor_ai_accept_button'),
                            onPressed: () {
                              setState(() {
                                _descriptionController.text = _aiSuggestedText!;
                                _aiSuggestedText = null;
                                _aiOriginalText = null;
                              });
                            },
                            child: const Text('Aceitar sugestão'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],

              // AI error message
              if (_aiErrorMessage != null) ...[
                Container(
                  margin: const EdgeInsets.only(top: 6, bottom: 6),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(LucideIcons.info,
                          size: 14, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _aiErrorMessage!,
                          style: text.labelSmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 8),

              // Location input
              TextFormField(
                key: const Key('agenda_editor_location_input'),
                controller: _locationController,
                enabled: !_isReadOnly,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'Local (opcional)',
                  hintText: 'Ex.: Sala 11, Laboratório 2, Auditório',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),

              // All-day switch & Time range
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Dia inteiro'),
                  Switch(
                    key: const Key('agenda_editor_allday_switch'),
                    value: _allDay,
                    onChanged: _isReadOnly
                        ? null
                        : (val) {
                            setState(() {
                              _allDay = val;
                            });
                          },
                  ),
                ],
              ),
              if (!_allDay) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _isReadOnly
                            ? null
                            : () async {
                                final t = await showTimePicker(
                                  context: context,
                                  initialTime: _startTime,
                                );
                                if (t != null) setState(() => _startTime = t);
                              },
                        child: Text('Início: ${_formatTime(_startTime)}'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _isReadOnly
                            ? null
                            : () async {
                                final t = await showTimePicker(
                                  context: context,
                                  initialTime: _endTime,
                                );
                                if (t != null) setState(() => _endTime = t);
                              },
                        child: Text('Fim: ${_formatTime(_endTime)}'),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
            ],

            // Live preview card
            Container(
              key: const Key('agenda_editor_preview_card'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(LucideIcons.eye, size: 16, color: scheme.primary),
                      const SizedBox(width: 8),
                      Text(
                        'Prévia da publicação',
                        style: text.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 18),
                  Text(
                    _titleController.text.trim().isEmpty
                        ? 'Título não preenchido'
                        : _titleController.text.trim(),
                    style:
                        text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Disciplina: $_subjectDisplayName',
                    style: text.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  Text(
                    'Turma: ${widget.roomName ?? widget.roomId}',
                    style: text.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  Text(
                    _allDay
                        ? 'Data: ${_formatDate(_startDate)} (Dia inteiro)'
                        : 'Data: ${_formatDate(_startDate)}, ${_formatTime(_startTime)} às ${_formatTime(_endTime)}',
                    style: text.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _isEditing && _keepNotice
                        ? 'Destinos: Manter publicação atual'
                        : (_publishNotice
                            ? 'Destinos: Agenda e Avisos da turma'
                            : 'Destinos: Apenas Agenda (Calendário e Semana)'),
                    style: text.labelSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Actions
            if (!_isReadOnly) ...[
              FilledButton.icon(
                key: const Key('agenda_editor_submit_button'),
                onPressed: _isSubmitting ? null : _submit,
                icon: _isSubmitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.check, size: 18),
                label: Text(
                  _isSubmitting
                      ? 'Salvando...'
                      : (_isEditing ? 'Salvar alterações' : 'Publicar evento'),
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
              if (_isEditing) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  key: const Key('agenda_editor_cancel_button'),
                  onPressed: _isSubmitting ? null : _cancelEvent,
                  icon: Icon(LucideIcons.trash2, size: 16, color: scheme.error),
                  label: Text(
                    'Cancelar evento',
                    style: TextStyle(color: scheme.error),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    side:
                        BorderSide(color: scheme.error.withValues(alpha: 0.5)),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
