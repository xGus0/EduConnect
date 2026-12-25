import 'package:flutter/material.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:file_selector/file_selector.dart';

import '../models/calendar_event.dart';
import '../models/subject.dart';
import '../services/academic_activities_catalog.dart';
import '../services/academic_calendar_catalog.dart';
import '../services/app_auth.dart';
import '../services/calendar_export.dart';
import '../services/quimica_data.dart';
import '../services/room_catalog.dart';
import '../services/material_files.dart';
import '../services/text_cleaner.dart';
import '../theme/app_colors.dart';
import '../widgets/agenda_event_editor.dart';
import '../widgets/edu_animated_icon.dart';

/// Categories of academic material available for a subject.
enum MaterialKind {
  pdf,
  slide,
  handout,
  exercise,
  other,
}

/// A pedagogical material entry (PDF, slides, handout, exercises).
class SubjectMaterial {
  const SubjectMaterial({
    required this.id,
    required this.title,
    this.kind,
    required this.uploadDate,
    required this.fileSize,
    this.url,
    this.fileRef,
    this.fileSizeBytes,
    this.mimeType,
    this.storagePath,
  });

  final String id;
  final String title;
  final MaterialKind? kind;
  final String uploadDate;
  final String fileSize;
  final String? url;
  final MaterialFileRef? fileRef;
  final int? fileSizeBytes;
  final String? mimeType, storagePath;
}

/// A recurring weekly class session or academic appointment for a subject.
class SubjectScheduleItem {
  const SubjectScheduleItem({
    required this.id,
    required this.title,
    required this.dayOfWeek,
    required this.timeRange,
    required this.room,
    this.calendarEvent,
    this.date,
    this.formattedDate,
  });

  final String id;
  final String title;
  final String dayOfWeek;
  final String timeRange;
  final String room;
  final CalendarEvent? calendarEvent;
  final DateTime? date;
  final String? formattedDate;

  /// Creates a published CalendarEvent from this schedule item for calendar export.
  CalendarEvent toCalendarEvent({
    required String subjectName,
    required String subjectId,
    String? location,
    DateTime? now,
  }) {
    if (calendarEvent != null) {
      return calendarEvent!;
    }

    final times = timeRange.split(RegExp(r'\s*-\s*'));
    DateTime starts;
    DateTime ends;
    tz_data.initializeTimeZones();
    final zone = tz.getLocation('America/Fortaleza');
    now = tz.TZDateTime.from(now ?? DateTime.now(), zone);
    final targetWeekday = _parseWeekday(dayOfWeek);
    int daysUntil = (targetWeekday - now.weekday) % 7;

    final targetDate = date ??
        DateTime(now.year, now.month, now.day).add(Duration(days: daysUntil));

    if (times.length == 2 && times[0].contains(':') && times[1].contains(':')) {
      final startParts =
          times[0].trim().split(':').map((s) => int.tryParse(s) ?? 0).toList();
      final endParts =
          times[1].trim().split(':').map((s) => int.tryParse(s) ?? 0).toList();
      starts = DateTime(targetDate.year, targetDate.month, targetDate.day,
          startParts[0], startParts[1]);
      ends = DateTime(targetDate.year, targetDate.month, targetDate.day,
          endParts[0], endParts[1]);
    } else {
      starts =
          DateTime(targetDate.year, targetDate.month, targetDate.day, 7, 30);
      ends = DateTime(targetDate.year, targetDate.month, targetDate.day, 8, 20);
    }

    starts = tz.TZDateTime(zone, starts.year, starts.month, starts.day,
        starts.hour, starts.minute);
    ends = tz.TZDateTime(
        zone, ends.year, ends.month, ends.day, ends.hour, ends.minute);
    if (date == null && starts.isBefore(now)) {
      starts = starts.add(const Duration(days: 7));
      ends = ends.add(const Duration(days: 7));
    }
    if (!ends.isAfter(starts)) ends = ends.add(const Duration(days: 1));
    return CalendarEvent(
      id: id.isNotEmpty ? id : 'sched-${DateTime.now().millisecondsSinceEpoch}',
      roomId: 'room-main',
      subjectId: subjectId,
      title: title.isNotEmpty ? '$subjectName - $title' : '$subjectName - Aula',
      kind: 'aula',
      allDay: false,
      timezone: 'America/Fortaleza',
      location: (location != null && location.isNotEmpty) ? location : room,
      status: 'published',
      version: 1,
      startsAt: starts,
      endsAt: ends,
    );
  }

  static int _parseWeekday(String day) {
    final lower = day.toLowerCase();
    if (lower.contains('seg')) return DateTime.monday;
    if (lower.contains('ter')) return DateTime.tuesday;
    if (lower.contains('qua')) return DateTime.wednesday;
    if (lower.contains('qui')) return DateTime.thursday;
    if (lower.contains('sex')) return DateTime.friday;
    if (lower.contains('sáb') || lower.contains('sab')) {
      return DateTime.saturday;
    }
    if (lower.contains('dom')) return DateTime.sunday;
    return DateTime.monday;
  }
}

class SubjectDetailScreen extends StatefulWidget {
  const SubjectDetailScreen({
    super.key,
    required this.subjectId,
    this.subject,
    this.materials,
    this.scheduleItems,
    this.teacherContactEmail,
    this.loadSubject,
    this.loadMaterials,
    this.loadSchedule,
    this.onOpenUrl,
    this.onExportIcs,
    this.onDownloadMaterial,
    this.roomId,
    this.resolveRoomId,
    this.canManageMaterials,
    this.calendarCapabilities,
  });

  final String subjectId;
  final String? roomId;
  final Future<String?> Function(String subjectId)? resolveRoomId;
  final Subject? subject;
  final List<SubjectMaterial>? materials;
  final List<SubjectScheduleItem>? scheduleItems;
  final String? teacherContactEmail;
  final Future<Subject?> Function(String subjectId)? loadSubject;
  final Future<List<SubjectMaterial>> Function(String subjectId)? loadMaterials;
  final Future<List<SubjectScheduleItem>> Function(String subjectId)?
      loadSchedule;
  final Future<void> Function(Uri uri)? onOpenUrl;
  final void Function(String icsContent)? onExportIcs;
  final void Function(SubjectMaterial material)? onDownloadMaterial;

  /// Capacidade de gerenciar materiais já conhecida pela tela que embute este
  /// widget. Quando nula, vem de `list_materials` no servidor.
  final bool? canManageMaterials;
  final Map<String, dynamic>? calendarCapabilities;

  @override
  State<SubjectDetailScreen> createState() => _SubjectDetailScreenState();
}

class _SubjectDetailScreenState extends State<SubjectDetailScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  Subject? _subject;
  List<SubjectMaterial>? _materials;
  List<SubjectScheduleItem>? _scheduleItems;
  bool _isLoading = true;
  bool _showPastSchedules = false;
  bool _headerCollapsed = false;
  bool _canUploadDocuments = false;
  String? _roomId;
  Map<String, dynamic>? _calendarCapabilities;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _subject = widget.subject;
    _materials = widget.materials;
    _scheduleItems = widget.scheduleItems;
    _isLoading = widget.loadSubject != null ||
        widget.loadMaterials != null ||
        widget.loadSchedule != null;
    _initData();
  }

  @override
  void didUpdateWidget(covariant SubjectDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.subjectId != oldWidget.subjectId ||
        widget.subject != oldWidget.subject ||
        widget.materials != oldWidget.materials ||
        widget.scheduleItems != oldWidget.scheduleItems) {
      _initData();
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _initData() async {
    try { _roomId = widget.roomId ?? await widget.resolveRoomId?.call(widget.subjectId); }
    catch (_) { _roomId = null; }
    _subject = widget.subject;
    _materials = widget.materials;
    _scheduleItems = widget.scheduleItems;

    // Mesmo com dados pré-carregados, a autorização vem do servidor abaixo.

    if (widget.loadSubject != null) {
      try {
        _subject ??= await widget.loadSubject!(widget.subjectId);
      } catch (_) {}
    } else {
      _subject ??= await _resolveSubject(widget.subjectId);
    }

    if (widget.loadMaterials != null) {
      try {
        _materials ??= await widget.loadMaterials!(widget.subjectId);
      } catch (_) {}
    }
    if (_materials == null && widget.materials == null) {
      try {
        _materials = await RoomCatalog.materials(widget.subjectId, roomId: _roomId);
      } catch (_) {
        _materials = const [];
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Não foi possível carregar os materiais. Tente novamente.')));
        }
      }
    }
    Map<String, dynamic>? materialCaps;
    if (_roomId != null && _roomId!.isNotEmpty) {
      try {
        materialCaps = await MaterialFiles.capabilities(_roomId!, widget.subjectId);
        _canUploadDocuments = materialCaps['can_upload_documents'] == true;
      } catch (_) {
        _canUploadDocuments = false;
        materialCaps = null;
      }
    } else {
      _canUploadDocuments = false;
    }

    if (widget.calendarCapabilities != null) {
      _calendarCapabilities = widget.calendarCapabilities;
    } else if (materialCaps != null &&
        materialCaps.containsKey('can_publish_events') &&
        materialCaps.containsKey('can_publish_notices') &&
        materialCaps.containsKey('room_role') &&
        materialCaps.containsKey('allowed_subject_ids')) {
      _calendarCapabilities = materialCaps;
    } else if (_roomId != null && _roomId!.isNotEmpty) {
      try {
        final calRes = await AcademicCalendarCatalog.loadEvents(
          roomId: _roomId!,
          subjectId: widget.subjectId,
        );
        _calendarCapabilities = calRes.capabilities;
      } catch (_) {
        _calendarCapabilities = null;
      }
    } else {
      _calendarCapabilities = null;
    }

    if (widget.loadSchedule != null) {
      try {
        _scheduleItems ??= await widget.loadSchedule!(widget.subjectId);
      } catch (_) {}
    } else if (widget.scheduleItems == null && _scheduleItems == null) {
      final schedules = QuimicaData.schedulesForSubject(_resolvedSubjectName);
      if (schedules.isNotEmpty) {
        _scheduleItems = schedules;
      }
    }

    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  bool get _canAddCalendarEvent {
    if (_roomId == null || _roomId!.isEmpty) return false;
    final caps = _calendarCapabilities;
    if (caps == null) return false;
    final canPublish = caps['can_publish_events'] == true ||
        caps['can_admin'] == true;
    if (!canPublish) return false;
    final role = caps['room_role']?.toString().toLowerCase();
    if (role == 'teacher') {
      final allowed = caps['allowed_subject_ids'];
      if (allowed is List) {
        final sId = (_subject?.id ?? widget.subjectId).toLowerCase();
        return allowed.map((e) => e.toString().toLowerCase()).contains(sId);
      }
      return false;
    }
    return true;
  }

  Future<void> _openAddCalendarEvent(BuildContext context) async {
    if (_roomId == null) return;
    await AgendaEventEditor.show(
      context: context,
      roomId: _roomId!,
      roomName: _subject?.roomCode.isNotEmpty == true ? _subject!.roomCode : null,
      initialSubjectId: _subject?.id ?? widget.subjectId,
      capabilities: _calendarCapabilities,
      availableSubjects: _subject != null ? [_subject!] : const [],
      onSaved: (_) => _refreshSchedule(),
      onCancelled: (_) => _refreshSchedule(),
    );
  }

  Future<void> _refreshSchedule() async {
    if (widget.loadSchedule != null) {
      try {
        final items = await widget.loadSchedule!(widget.subjectId);
        if (mounted) setState(() => _scheduleItems = items);
      } catch (_) {}
    } else {
      try {
        final items = await AcademicCalendarCatalog.schedulesForSubject(
          _resolvedSubjectName,
          roomId: _roomId,
        );
        if (mounted) setState(() => _scheduleItems = items);
      } catch (_) {}
    }
  }

  static Future<Subject?> _resolveSubject(String id) async {
    try {
      final sub = await RoomCatalog.subject(id);
      if (sub != null) return sub;
      final rooms = await RoomCatalog.rooms();
      for (final room in rooms) {
        final subjects = await RoomCatalog.subjects(room.id);
        for (final s in subjects) {
          if (s.id == id || s.name.toLowerCase() == id.toLowerCase()) {
            return s;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  String get _resolvedSubjectName {
    if (_subject != null && _subject!.name.trim().isNotEmpty) {
      return _subject!.name;
    }
    return _formatSubjectId(widget.subjectId);
  }

  static String _formatSubjectId(String id) {
    final clean = id.trim();
    if (clean.isEmpty) return 'Disciplina';
    final fromDiscipline = AcademicActivitiesCatalog.resolveDisciplineName(clean);
    if (fromDiscipline != null && fromDiscipline.isNotEmpty) {
      return fromDiscipline;
    }
    if (clean.contains('-') || clean.contains('_')) {
      final parts = clean.split(RegExp(r'[-_]'));
      if (parts.length == 5 && parts[0].length == 8) {
        return 'Disciplina';
      }
      return parts
          .where((p) => p.isNotEmpty)
          .map((p) => '${p[0].toUpperCase()}${p.substring(1)}')
          .join(' ');
    }
    return clean;
  }

  Future<void> _handleAddToGoogleCalendar(
    BuildContext context,
    SubjectScheduleItem item,
    String subjectName,
    String roomCode,
  ) async {
    final event = item.toCalendarEvent(
      subjectName: subjectName,
      subjectId: widget.subjectId,
      location: item.room.isNotEmpty ? item.room : roomCode,
    );
    final uri = CalendarExport.createGoogleCalendarUri(event);

    if (widget.onOpenUrl != null) {
      await widget.onOpenUrl!(uri);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            EduAnimatedIcon(
              iconName: 'calendar-twotone',
              size: 20,
              color: Theme.of(ctx).colorScheme.primary,
            ),
            const SizedBox(width: 8),
            const Text('Google Agenda'),
          ],
        ),
        content: const Text(CalendarExport.copyWarning),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton.icon(
            icon: const Icon(LucideIcons.externalLink, size: 16),
            label: const Text('Abrir Google Agenda'),
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      try {
        final launched =
            await launchUrl(uri, mode: LaunchMode.externalApplication);
        if (!launched && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Não foi possível abrir o link: $uri'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Link gerado para o Google Agenda.'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }

  Future<void> _handleExportToGoogle(BuildContext context) async {
    final items = _scheduleItems ?? const <SubjectScheduleItem>[];
    if (items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nenhuma aula agendada para adicionar à agenda.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    await _handleAddToGoogleCalendar(
      context,
      items.first,
      _resolvedSubjectName,
      _subject?.roomCode ?? '',
    );
  }

  void _handleExportIcs(BuildContext context) {
    final items = _scheduleItems ?? const <SubjectScheduleItem>[];
    if (items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nenhuma aula agendada para exportar.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final events = items
        .map((item) => item.toCalendarEvent(
              subjectName: _resolvedSubjectName,
              subjectId: widget.subjectId,
              location:
                  item.room.isNotEmpty ? item.room : (_subject?.roomCode ?? ''),
            ))
        .toList();

    final icsString = CalendarExport.exportIcs(events);
    if (widget.onExportIcs != null) {
      widget.onExportIcs!(icsString);
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Exportação ICS indisponível. Nenhum arquivo foi salvo.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _handleDownloadMaterial(
      BuildContext context, SubjectMaterial material) async {
    try {
      if (widget.onDownloadMaterial != null) {
        widget.onDownloadMaterial!(material);
        return;
      }
      final uri = Uri.tryParse(material.url?.trim() ?? '');
      if (uri == null ||
          !['https', 'http'].contains(uri.scheme) ||
          uri.host.isEmpty) {
        throw StateError('Arquivo indisponível');
      }
      if (widget.onOpenUrl != null) {
        await widget.onOpenUrl!(uri);
      } else if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw StateError('Não foi possível abrir');
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Não foi possível abrir o arquivo original.'),
        ));
      }
    }
  }

  bool get _canManage => widget.canManageMaterials ?? _canUploadDocuments;

  Future<void> _showAddMaterialDialog(BuildContext context) async {
    final titleController = TextEditingController();
    final urlController = TextEditingController();
    MaterialKind selectedKind = MaterialKind.pdf;
    bool isSubmitting = false;
    XFile? selectedFile;
    String? error;
    String phase = 'Salvando...';

    try { await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Row(
              children: [
                EduAnimatedIcon(
                  iconName: 'file-document-plus-filled',
                  color: AppColors.purple,
                  size: 20,
                ),
                SizedBox(width: 8),
                Text('Adicionar Material',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Título do Material',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextField(
                    key: const ValueKey('add-material-title-field'),
                    controller: titleController,
                    decoration: const InputDecoration(
                      hintText: 'Ex: Lista de Exercícios 01',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text('Categoria',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<MaterialKind>(
                    initialValue: selectedKind,
                    decoration:
                        const InputDecoration(border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(
                          value: MaterialKind.pdf,
                          child: Text('Apostila / PDF')),
                      DropdownMenuItem(
                          value: MaterialKind.slide,
                          child: Text('Slides de Aula')),
                      DropdownMenuItem(
                          value: MaterialKind.exercise,
                          child: Text('Lista de Exercícios')),
                      DropdownMenuItem(
                          value: MaterialKind.handout,
                          child: Text('Material Complementar')),
                    ],
                    onChanged: isSubmitting ? null : (val) {
                      if (val != null) setDialogState(() => selectedKind = val);
                    },
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: isSubmitting ? null : () async {
                      try {
                        final picked = await openFile(acceptedTypeGroups: const [
                          XTypeGroup(label: 'PDF e imagens', extensions: ['pdf','png','jpg','jpeg','webp'],
                            mimeTypes: ['application/pdf','image/png','image/jpeg','image/webp']),
                        ]);
                        if (picked == null) return;
                        await MaterialFiles.prepareFile(picked);
                        if (dialogCtx.mounted) setDialogState(() { selectedFile = picked; error = null; });
                      } catch (e) { if (dialogCtx.mounted) setDialogState(() => error = '$e'); }
                    },
                    icon: EduAnimatedIcon(
                      iconName: 'uploading-loop',
                      size: 16,
                      color: Theme.of(dialogCtx).colorScheme.primary,
                    ),
                    label: Text(selectedFile == null ? 'Escolher arquivo' : 'Trocar arquivo'),
                  ),
                  if (selectedFile != null) Text(selectedFile!.name),
                  const SizedBox(height: 14),
                  const Text('Link do Arquivo ou Repositório',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextField(
                    key: const ValueKey('add-material-url-field'),
                    controller: urlController,
                    enabled: !isSubmitting && selectedFile == null,
                    decoration: const InputDecoration(
                      hintText: 'https://exemplo.com/material.pdf',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSubmitting ? null : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancelar'),
              ),
              FilledButton.icon(
                key: const ValueKey('add-material-submit-button'),
                onPressed: isSubmitting
                    ? null
                    : () async {
                        final title = titleController.text.trim();
                        if (title.isEmpty || title.length > 160) {
                          setDialogState(() => error = 'Informe um título de até 160 caracteres.');
                          return;
                        }
                        setDialogState(() { isSubmitting = true; error = null; });
                        try {
                          final saved = await MaterialFiles.create(
                            roomId: _roomId ?? '', subjectId: widget.subjectId,
                            title: title, category: selectedKind.name,
                            file: selectedFile, link: urlController.text,
                            onPhase: (value) {
                              if (dialogCtx.mounted) setDialogState(() => phase = value);
                            },
                          );
                          final newMaterial = RoomCatalog.materialFromRecord(saved);
                          if (!mounted || !dialogCtx.mounted) return;
                          setState(() => _materials = [...?_materials, newMaterial]);
                          Navigator.of(dialogCtx).pop();
                          ScaffoldMessenger.of(this.context).showSnackBar(SnackBar(
                            content: Text('Material "$title" adicionado com sucesso!'),
                          ));
                        } catch (e) {
                          if (dialogCtx.mounted) setDialogState(() { isSubmitting = false; error = '$e'; });
                          if (mounted) {
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              const SnackBar(content: Text('Não foi possível enviar o material. Tente novamente.')));
                          }
                        }
                      },
                icon: const EduAnimatedIcon(
                  iconName: 'confirm-square-twotone',
                  size: 16,
                  color: Colors.white,
                ),
                label: Text(isSubmitting ? phase : 'Adicionar'),
              ),
            ],
          );
        },
      ),
    ); } finally {
      titleController.dispose();
      urlController.dispose();
    }
  }

  /// UUID da disciplina, quando conhecido. Sem ele nenhuma mutação de material
  /// é oferecida — a RPC exige UUID e o app não inventa identificador.
  String? get _materialSubjectId {
    final uuid = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );
    final subject = _subject?.id;
    if (subject != null && uuid.hasMatch(subject)) return subject;
    if (uuid.hasMatch(widget.subjectId)) return widget.subjectId;
    return null;
  }

  /// Editar/substituir/remover é exclusivo de quem pode enviar documentos
  /// (developer, liderança, professor da disciplina) e de material remoto.
  bool _canManageMaterial(SubjectMaterial material) =>
      _canManage &&
      _materialSubjectId != null &&
      (_roomId?.isNotEmpty ?? false);

  void _openMaterial(SubjectMaterial material) {
    context.push('/document', extra: {
      'title': material.title,
      'subjectName': _resolvedSubjectName,
      'kind': _labelForMaterial(material.kind),
      'uploadDate': material.uploadDate,
      'fileSize': material.fileSize,
      'url': material.url,
      'fileRef': material.fileRef,
    });
  }

  void _notifyMaterial(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: error ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }

  Future<void> _refreshMaterials() async {
    final roomId = _roomId;
    if (roomId == null) return;
    try {
      final rows = await RoomCatalog.materials(widget.subjectId, roomId: roomId);
      if (mounted) setState(() => _materials = rows);
    } catch (_) {
      // Mantém a lista atual; a falha já foi reportada pela operação principal.
    }
  }

  Future<void> _handleMaterialAction(
    BuildContext context,
    SubjectMaterial material,
    _MaterialAction action,
  ) async {
    switch (action) {
      case _MaterialAction.download:
        await _handleDownloadMaterial(context, material);
        break;
      case _MaterialAction.rename:
        await _renameMaterial(material);
        break;
      case _MaterialAction.replace:
        await _replaceMaterialFile(material);
        break;
      case _MaterialAction.move:
        await _showMoveMaterialDialog(context, material);
        break;
      case _MaterialAction.remove:
        await _removeMaterial(material);
        break;
    }
  }

  Future<void> _renameMaterial(SubjectMaterial material) async {
    final roomId = _roomId;
    final subjectId = _materialSubjectId;
    final ref = material.fileRef;
    if (roomId == null || subjectId == null || ref == null) {
      _notifyMaterial('Este material não pode ser alterado por aqui.', error: true);
      return;
    }

    final controller = TextEditingController(text: material.title);
    final newTitle = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Renomear material'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 160,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Título'),
          onSubmitted: (value) => Navigator.of(ctx).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    controller.dispose();

    final title = (newTitle ?? '').trim();
    if (title.isEmpty || title == material.title) return;

    try {
      await MaterialFiles.renameLink(
        roomId: roomId,
        subjectId: subjectId,
        materialId: material.id,
        expectedVersion: ref.version,
        title: title,
        category: (material.kind ?? MaterialKind.other).name,
        url: material.url,
      );
      await _refreshMaterials();
      _notifyMaterial('Título atualizado.');
    } on MaterialFileException catch (e) {
      _notifyMaterial(e.message, error: true);
    } catch (_) {
      _notifyMaterial('Não foi possível renomear o material.', error: true);
    }
  }

  Future<void> _replaceMaterialFile(SubjectMaterial material) async {
    final roomId = _roomId;
    final subjectId = _materialSubjectId;
    final ref = material.fileRef;
    if (roomId == null || subjectId == null || ref == null) {
      _notifyMaterial('Este material não pode ser alterado por aqui.', error: true);
      return;
    }

    final picked = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'PDF e imagens',
          extensions: ['pdf', 'png', 'jpg', 'jpeg', 'webp'],
          mimeTypes: ['application/pdf', 'image/png', 'image/jpeg', 'image/webp'],
        ),
      ],
    );
    if (picked == null || !mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Substituir arquivo'),
        content: Text(
          'O arquivo de "${material.title}" será substituído por uma nova versão. '
          'A versão anterior deixa de aparecer na lista. Continuar?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Substituir'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await MaterialFiles.replaceFile(
        roomId: roomId,
        subjectId: subjectId,
        materialId: material.id,
        expectedVersion: ref.version,
        title: material.title,
        category: (material.kind ?? MaterialKind.other).name,
        file: picked,
      );
      await _refreshMaterials();
      _notifyMaterial('Arquivo substituído.');
    } on MaterialFileException catch (e) {
      _notifyMaterial(e.message, error: true);
    } catch (_) {
      _notifyMaterial('Não foi possível substituir o arquivo.', error: true);
    }
  }

  Future<void> _removeMaterial(SubjectMaterial material) async {
    final roomId = _roomId;
    final subjectId = _materialSubjectId;
    final ref = material.fileRef;
    if (roomId == null || subjectId == null || ref == null) {
      _notifyMaterial('Este material não pode ser removido por aqui.', error: true);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remover material'),
        content: Text(
          '"${material.title}" sairá da lista da disciplina. '
          'O histórico fica preservado no servidor. Continuar?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            child: const Text('Remover'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await MaterialFiles.archive(
        roomId: roomId,
        subjectId: subjectId,
        materialId: material.id,
        expectedVersion: ref.version,
      );
      if (mounted) {
        setState(() {
          _materials = _materials?.where((m) => m.id != material.id).toList();
        });
      }
      _notifyMaterial('Material removido da disciplina.');
    } on MaterialFileException catch (e) {
      _notifyMaterial(e.message, error: true);
    } catch (_) {
      _notifyMaterial('Não foi possível remover o material.', error: true);
    }
  }

  Future<void> _showMoveMaterialDialog(
      BuildContext context, SubjectMaterial material) async {
    final roomId =
        _subject?.roomCode ?? 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c';
    final allSubjects = await RoomCatalog.subjects(roomId);
    final targetSubjects = allSubjects
        .where((s) =>
            s.id != widget.subjectId &&
            s.name.toLowerCase() != _resolvedSubjectName.toLowerCase())
        .toList();

    if (targetSubjects.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content:
                Text('Nenhuma outra disciplina disponível para mover.'),
          ),
        );
      }
      return;
    }

    Subject selectedTarget = targetSubjects.first;
    bool isSubmitting = false;

    if (!context.mounted) return;

    await showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Row(
              children: [
                Icon(LucideIcons.arrowRightLeft,
                    color: AppColors.purple, size: 20),
                SizedBox(width: 8),
                Text('Mover Material',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Mover "${material.title}" para outra disciplina:',
                    style: const TextStyle(fontSize: 13)),
                const SizedBox(height: 14),
                const Text('Disciplina de Destino',
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                DropdownButtonFormField<Subject>(
                  initialValue: selectedTarget,
                  isExpanded: true,
                  decoration:
                      const InputDecoration(border: OutlineInputBorder()),
                  items: targetSubjects.map((s) {
                    return DropdownMenuItem(
                      value: s,
                      child: Text(s.name, overflow: TextOverflow.ellipsis),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setDialogState(() => selectedTarget = val);
                    }
                  },
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancelar'),
              ),
              FilledButton.icon(
                key: const ValueKey('confirm-move-material-button'),
                onPressed: isSubmitting
                    ? null
                    : () async {
                        setDialogState(() => isSubmitting = true);
                        var moved = false;
                        try {
                          final response = await AppAuth.authenticatedRequest(
                            'move_material',
                            {
                              'material_id': material.id,
                              'target_subject_id': selectedTarget.id,
                            },
                          );
                          moved = response['material'] is Map;
                        } catch (_) {
                          moved = false;
                        }
                        if (!dialogCtx.mounted) return;
                        Navigator.of(dialogCtx).pop();
                        if (!moved) {
                          // Nada foi movido: recarrega a lista real em vez de
                          // manter a remoção otimista na tela.
                          await _refreshMaterials();
                          _notifyMaterial(
                            'Não foi possível mover o material.',
                            error: true,
                          );
                          return;
                        }
                        if (mounted) {
                          setState(() {
                            _materials = _materials
                                ?.where((m) => m.id != material.id)
                                .toList();
                          });
                        }
                        _notifyMaterial(
                          'Material movido para "${selectedTarget.name}".',
                        );
                      },
                icon: const EduAnimatedIcon(
                  iconName: 'confirm-square-twotone',
                  size: 16,
                  color: Colors.white,
                ),
                label:
                    Text(isSubmitting ? 'Movendo...' : 'Confirmar Mudança'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    if (_isLoading) {
      return Scaffold(
        backgroundColor: scheme.surface,
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(LucideIcons.arrowLeft),
            tooltip: 'Voltar',
            onPressed: () {
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              } else {
                try {
                  context.pop();
                } catch (_) {}
              }
            },
          ),
          title: const Text('Carregando...'),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final teacherName =
        TextCleaner.cleanTeacherName(_subject?.teacherName.trim() ?? '');
    final roomCode = _subject?.roomCode.trim() ?? '';
    final weeklyClasses = _subject?.weeklyClasses ?? 0;

    final materials = _materials ?? const <SubjectMaterial>[];
    final scheduleItems = _scheduleItems ?? const <SubjectScheduleItem>[];

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowLeft),
          tooltip: 'Voltar',
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            } else {
              try {
                context.pop();
              } catch (_) {}
            }
          },
        ),
        title: Text(
          TextCleaner.singleLine(_resolvedSubjectName),
          style: const TextStyle(fontWeight: FontWeight.w700),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            icon: const Icon(LucideIcons.calendarPlus),
            tooltip: 'Adicionar agenda ao Google',
            onPressed: () => _handleExportToGoogle(context),
          ),
          IconButton(
            icon: const Icon(LucideIcons.download),
            tooltip: 'Exportar ICS',
            onPressed: () => _handleExportIcs(context),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            _buildSubjectHeader(scheme, text, teacherName, roomCode, weeklyClasses),

            // Abas: também encolhem quando o cabeçalho recolhe (sem ícones,
            // altura e margem menores) para devolver viewport ao conteúdo.
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              margin: EdgeInsets.symmetric(horizontal: _headerCollapsed ? 8 : 16),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.25),
                  ),
                ),
              ),
              child: TabBar(
                controller: _tabController,
                labelColor: scheme.primary,
                unselectedLabelColor: scheme.onSurfaceVariant,
                indicatorColor: scheme.primary,
                indicatorWeight: _headerCollapsed ? 2 : 3,
                indicatorSize: TabBarIndicatorSize.tab,
                labelStyle: text.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
                unselectedLabelStyle: text.titleSmall?.copyWith(
                  fontWeight: FontWeight.w500,
                  fontSize: 13,
                ),
                tabs: [
                  Tab(
                    height: _headerCollapsed ? 40 : 56,
                    text: 'Materiais',
                    icon: _headerCollapsed
                        ? null
                        : const EduAnimatedIcon(
                            iconName: 'file-document-plus-filled',
                            size: 18,
                          ),
                    iconMargin: const EdgeInsets.only(bottom: 2),
                  ),
                  Tab(
                    height: _headerCollapsed ? 40 : 56,
                    text: 'Agenda',
                    icon: _headerCollapsed
                        ? null
                        : const EduAnimatedIcon(
                            iconName: 'calendar-twotone',
                            size: 18,
                          ),
                    iconMargin: const EdgeInsets.only(bottom: 2),
                  ),
                ],
              ),
            ),

            // Conteúdo das Abas
            Expanded(
              child: NotificationListener<ScrollNotification>(
                onNotification: _handleHeaderScroll,
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildMaterialsTab(scheme, text, materials),
                    _buildScheduleTab(scheme, text, scheduleItems, roomCode),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Recolhe o cabeçalho quando a lista desce, devolvendo viewport ao conteúdo.
  bool _handleHeaderScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    final collapsed = notification.metrics.pixels > 16;
    if (collapsed != _headerCollapsed) {
      setState(() => _headerCollapsed = collapsed);
    }
    return false;
  }

  /// Cabeçalho da disciplina: encolhe ao rolar (ícone e título menores, chips
  /// ocultos). As ações de calendário vivem na AppBar — não se repetem aqui.
  Widget _buildSubjectHeader(
    ColorScheme scheme,
    TextTheme text,
    String teacherName,
    String roomCode,
    int weeklyClasses,
  ) {
    const duration = Duration(milliseconds: 180);
    const curve = Curves.easeOutCubic;
    final collapsed = _headerCollapsed;

    return AnimatedContainer(
      duration: duration,
      curve: curve,
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(16, collapsed ? 6 : 10, 16, collapsed ? 6 : 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(
          bottom: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.25),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AnimatedContainer(
                duration: duration,
                curve: curve,
                width: collapsed ? 32 : 44,
                height: collapsed ? 32 : 44,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(collapsed ? 10 : 12),
                ),
                child: Center(
                  child: Icon(
                    _subject?.icon ?? LucideIcons.bookOpen,
                    color: scheme.primary,
                    size: collapsed ? 17 : 21,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedDefaultTextStyle(
                      duration: duration,
                      curve: curve,
                      style: (text.titleLarge ?? const TextStyle()).copyWith(
                        fontWeight: FontWeight.w800,
                        color: scheme.onSurface,
                        letterSpacing: -0.3,
                        fontSize: collapsed ? 14.5 : 17,
                      ),
                      child: Text(
                        _resolvedSubjectName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (!collapsed) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Técnico em Química • 2 Química',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          AnimatedSize(
            duration: duration,
            curve: curve,
            alignment: Alignment.topCenter,
            child: collapsed
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (teacherName.isNotEmpty)
                          _SubjectChip(
                            iconWidget: EduAnimatedIcon(
                              iconName: 'account',
                              size: 13,
                              color: scheme.primary,
                            ),
                            label: teacherName,
                            tooltip: 'Professor: $teacherName',
                          ),
                        if (roomCode.isNotEmpty)
                          _SubjectChip(
                            icon: LucideIcons.mapPin,
                            label: roomCode,
                            tooltip: 'Sala de aula: $roomCode',
                          ),
                        if (weeklyClasses > 0)
                          _SubjectChip(
                            iconWidget: EduAnimatedIcon(
                              iconName: 'clock',
                              size: 13,
                              color: scheme.secondary,
                            ),
                            label: '$weeklyClasses aulas/sem',
                            tooltip: '$weeklyClasses aulas semanais',
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildMaterialsTab(
    ColorScheme scheme,
    TextTheme text,
    List<SubjectMaterial> materials,
  ) {
    if (materials.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _SubjectEmptyState(
                iconWidget: EduAnimatedIcon(
                  iconName: 'file-document-plus-filled',
                  size: 40,
                ),
                title: 'Nenhum material publicado',
                message:
                    'Os materiais didáticos, apostilas e exercícios desta disciplina aparecerão aqui quando forem disponibilizados pelo professor.',
              ),
              if (_canManage) ...[
                const SizedBox(height: 16),
                FilledButton.icon(
                  key: const ValueKey('add-first-material-button'),
                  onPressed: () => _showAddMaterialDialog(context),
                  icon: const EduAnimatedIcon(
                    iconName: 'file-document-plus-filled',
                    size: 16,
                  ),
                  label: const Text('Adicionar Primeiro Material'),
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      children: [
        if (_canManage) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: OutlinedButton.icon(
              key: const ValueKey('add-material-button'),
              onPressed: () => _showAddMaterialDialog(context),
              icon: const EduAnimatedIcon(
                iconName: 'file-document-plus-filled',
                size: 16,
                color: AppColors.purple,
              ),
              label: const Text('Adicionar Material'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.purple,
                side: const BorderSide(color: AppColors.purple, width: 1.2),
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
        for (final material in materials)
          _buildMaterialCard(scheme, text, material),
      ],
    );
  }

  Widget _buildMaterialCard(
    ColorScheme scheme,
    TextTheme text,
    SubjectMaterial material,
  ) {
    final metadata = [
      _labelForMaterial(material.kind),
      material.fileSize,
      material.uploadDate,
    ].where((value) {
      final normalized = value.trim().toLowerCase();
      return normalized.isNotEmpty &&
          normalized != 'não informado' &&
          normalized != 'não informada';
    }).toList();

    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.5),
          width: 1,
        ),
      ),
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _openMaterial(material),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                      child: Icon(
                        _iconForMaterial(material.kind),
                        color: scheme.primary,
                        size: 21,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          material.title,
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                            letterSpacing: -0.2,
                          ),
                        ),
                        if (metadata.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            metadata.join('  ·  '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: text.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () => _openMaterial(material),
                      icon: const Icon(LucideIcons.bookOpen, size: 16),
                      label: const Text('Ler no App'),
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.primaryContainer,
                        foregroundColor: scheme.onPrimaryContainer,
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  PopupMenuButton<_MaterialAction>(
                    key: ValueKey('material-menu-${material.id}'),
                    tooltip: 'Mais opções',
                    padding: EdgeInsets.zero,
                    position: PopupMenuPosition.under,
                    offset: const Offset(0, 6),
                    color: scheme.surfaceContainerHigh,
                    elevation: 6,
                    constraints: const BoxConstraints(minWidth: 236, maxWidth: 272),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                      side: BorderSide(
                        color: scheme.outlineVariant.withValues(alpha: 0.6),
                      ),
                    ),
                    icon: Icon(
                      LucideIcons.ellipsisVertical,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
                    onSelected: (action) =>
                        _handleMaterialAction(context, material, action),
                    itemBuilder: (ctx) => [
                      const PopupMenuItem(
                        value: _MaterialAction.download,
                        child: _MenuRow(
                          icon: LucideIcons.download,
                          label: 'Baixar arquivo',
                        ),
                      ),
                      if (_canManageMaterial(material)) ...[
                        const PopupMenuDivider(height: 1),
                        if (material.fileRef != null &&
                            material.storagePath == null)
                          const PopupMenuItem(
                            value: _MaterialAction.rename,
                            child: _MenuRow(
                              icon: LucideIcons.squarePen,
                              label: 'Renomear',
                            ),
                          ),
                        if (material.fileRef != null)
                          const PopupMenuItem(
                            value: _MaterialAction.replace,
                            child: _MenuRow(
                              icon: LucideIcons.refreshCw,
                              label: 'Substituir arquivo',
                            ),
                          ),
                        const PopupMenuItem(
                          value: _MaterialAction.move,
                          child: _MenuRow(
                            icon: LucideIcons.arrowRightLeft,
                            label: 'Mover para outra matéria',
                          ),
                        ),
                        if (material.fileRef != null) ...[
                          const PopupMenuDivider(height: 1),
                          PopupMenuItem(
                            value: _MaterialAction.remove,
                            child: _MenuRow(
                              icon: LucideIcons.trash2,
                              label: 'Remover material',
                              color: scheme.error,
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildScheduleTab(
    ColorScheme scheme,
    TextTheme text,
    List<SubjectScheduleItem> scheduleItems,
    String roomCode,
  ) {
    if (scheduleItems.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _SubjectEmptyState(
                icon: LucideIcons.calendarDays,
                title: 'Nenhuma aula agendada',
                message:
                    'Os horários semanais e compromissos desta disciplina aparecerão aqui quando forem divulgados.',
              ),
              if (_canAddCalendarEvent) ...[
                const SizedBox(height: 16),
                FilledButton.icon(
                  key: const ValueKey('add-first-schedule-event-button'),
                  onPressed: () => _openAddCalendarEvent(context),
                  icon: const Icon(LucideIcons.calendarPlus, size: 16),
                  label: const Text('Adicionar Evento / Avaliação'),
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final now = DateTime.now();
    final today = (now.year == 2026)
        ? DateTime(now.year, now.month, now.day)
        : DateTime(2026, 10, 5);

    final hasDatedItems = scheduleItems.any(
        (item) => item.date != null || item.calendarEvent?.startDate != null);

    final futureItems = scheduleItems.where((item) {
      final itemDate = item.date ?? item.calendarEvent?.startDate;
      if (itemDate != null) {
        return !itemDate.isBefore(today);
      }
      if (hasDatedItems) {
        return false;
      }
      return true;
    }).toList();

    final pastItems = scheduleItems.where((item) {
      final itemDate = item.date ?? item.calendarEvent?.startDate;
      if (itemDate != null) {
        return itemDate.isBefore(today);
      }
      return false;
    }).toList();

    final displayedItems = _showPastSchedules ? pastItems : futureItems;

    if (displayedItems.isEmpty) {
      final isPast = _showPastSchedules;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isPast ? LucideIcons.history : LucideIcons.calendarCheck2,
                size: 48,
                color: scheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                isPast
                    ? 'Nenhuma aula passada registrada'
                    : 'Nenhuma aula futura agendada',
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                isPast
                    ? 'As avaliações e aulas anteriores aparecerão aqui.'
                    : 'Para consultar as aulas e eventos passados desta disciplina, acesse o Calendário Acadêmico.',
                textAlign: TextAlign.center,
                style:
                    text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              if (isPast)
                FilledButton.icon(
                  onPressed: () => setState(() => _showPastSchedules = false),
                  icon: const Icon(LucideIcons.calendarCheck, size: 16),
                  label: const Text('Ver Aulas Futuras'),
                )
              else ...[
                if (pastItems.isNotEmpty)
                  FilledButton.tonalIcon(
                    onPressed: () => setState(() => _showPastSchedules = true),
                    icon: const Icon(LucideIcons.history, size: 16),
                    label: Text('Ver Aulas Passadas (${pastItems.length})'),
                  ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () => context.push('/agenda'),
                  icon: const Icon(LucideIcons.calendarDays, size: 16),
                  label: const Text('Ver no Calendário Acadêmico'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      itemCount: displayedItems.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          final isPast = _showPastSchedules;
          final headerTitle = isPast
              ? 'Aulas e Avaliações Passadas'
              : 'Aulas Futuras (${futureItems.length})';
          final headerSubtitle = isPast
              ? 'Exibindo ${pastItems.length} registros das etapas anteriores (N1, N2, N3).'
              : 'Mostrando todas as aulas agendadas até o fim do ano letivo (15/12/2026).';
          final toggleBtnText = isPast
              ? 'Ver Futuras'
              : (pastItems.isNotEmpty ? 'Ver Passadas' : 'Ver Passadas');

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.35),
                    width: 1,
                  ),
                ),
                child: Row(
                  children: [
                    EduAnimatedIcon(
                      iconName: isPast ? 'clock' : 'calendar-twotone',
                      size: 20,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            headerTitle,
                            style: text.labelMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: scheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            headerSubtitle,
                            style: text.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    FilledButton.tonal(
                      onPressed: () {
                        if (isPast) {
                          setState(() => _showPastSchedules = false);
                        } else if (pastItems.isNotEmpty) {
                          setState(() => _showPastSchedules = true);
                        } else {
                          context.push('/agenda');
                        }
                      },
                      style: FilledButton.styleFrom(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        visualDensity: VisualDensity.compact,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: Text(toggleBtnText),
                    ),
                  ],
                ),
              ),
              if (_canAddCalendarEvent)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: OutlinedButton.icon(
                    key: const ValueKey('add-schedule-event-button'),
                    onPressed: () => _openAddCalendarEvent(context),
                    icon: const Icon(LucideIcons.calendarPlus, size: 16),
                    label: const Text('Adicionar Evento / Avaliação'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
            ],
          );
        }

        final item = displayedItems[index - 1];
        final isAssessment = item.calendarEvent?.kind == 'avaliacao' ||
            item.title.toLowerCase().contains('avaliação');

        final cardWidget = Card(
          elevation: 0,
          color: scheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.28),
              width: 1.2,
            ),
          ),
          margin: const EdgeInsets.only(bottom: 8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: isAssessment
                            ? scheme.errorContainer.withValues(alpha: 0.6)
                            : scheme.primaryContainer.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isAssessment
                              ? scheme.error.withValues(alpha: 0.25)
                              : scheme.primary.withValues(alpha: 0.25),
                          width: 1,
                        ),
                      ),
                      child: Center(
                        child: isAssessment
                            ? Icon(LucideIcons.fileText, color: scheme.error, size: 20)
                            : EduAnimatedIcon(
                                iconName: 'calendar-twotone',
                                size: 20,
                                color: scheme.primary,
                              ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.dayOfWeek,
                                  style: text.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onSurface,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                              ),
                              if (isAssessment)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: scheme.errorContainer,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: scheme.error.withValues(alpha: 0.3),
                                      width: 1,
                                    ),
                                  ),
                                  child: Text(
                                    'AVALIAÇÃO',
                                    style: text.labelSmall?.copyWith(
                                      color: scheme.onErrorContainer,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 10,
                                      letterSpacing: 0.4,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          if (item.title.isNotEmpty &&
                              item.title != item.dayOfWeek) ...[
                            const SizedBox(height: 3),
                            Text(
                              item.title,
                              style: text.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 12,
                            runSpacing: 4,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  EduAnimatedIcon(
                                    iconName: 'clock',
                                    size: 13,
                                    color: scheme.primary,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    item.timeRange,
                                    style: text.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                              if (item.room.isNotEmpty)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      LucideIcons.mapPin,
                                      size: 13,
                                      color: scheme.secondary,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      item.room,
                                      style: text.bodySmall?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Divider(
                  height: 1,
                  color: scheme.outlineVariant.withValues(alpha: 0.2),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Compromisso acadêmico',
                        style: text.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      onPressed: () => _handleAddToGoogleCalendar(
                        context,
                        item,
                        _resolvedSubjectName,
                        roomCode,
                      ),
                      icon: const EduAnimatedIcon(
                        iconName: 'calendar-twotone',
                        size: 14,
                      ),
                      label: const Text('Google Agenda'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );

        if (item.calendarEvent != null) {
          return InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => AgendaEventEditor.show(
              context: context,
              roomId: item.calendarEvent!.roomId.isNotEmpty
                  ? item.calendarEvent!.roomId
                  : (_roomId ?? AcademicCalendarCatalog.defaultRoomId),
              roomName: _subject?.roomCode.isNotEmpty == true
                  ? _subject!.roomCode
                  : null,
              initialEvent: item.calendarEvent,
              initialSubjectId: _subject?.id ?? widget.subjectId,
              capabilities: _calendarCapabilities,
              availableSubjects: _subject != null ? [_subject!] : const [],
              onSaved: (_) => _refreshSchedule(),
              onCancelled: (_) => _refreshSchedule(),
            ),
            child: cardWidget,
          );
        }
        return cardWidget;
      },
    );
  }

  static IconData _iconForMaterial(MaterialKind? kind) {
    switch (kind) {
      case MaterialKind.pdf:
        return LucideIcons.fileText;
      case MaterialKind.slide:
        return LucideIcons.fileSpreadsheet;
      case MaterialKind.handout:
        return LucideIcons.bookOpen;
      case MaterialKind.exercise:
        return LucideIcons.fileCheck;
      case MaterialKind.other:
      case null:
        return LucideIcons.fileText;
    }
  }

  static String _labelForMaterial(MaterialKind? kind) {
    switch (kind) {
      case MaterialKind.pdf:
        return 'PDF';
      case MaterialKind.slide:
        return 'SLIDES';
      case MaterialKind.handout:
        return 'APOSTILA';
      case MaterialKind.exercise:
        return 'EXERCÍCIO';
      case MaterialKind.other:
        return 'ARQUIVO';
      case null:
        return '';
    }
  }
}

class _SubjectChip extends StatelessWidget {
  const _SubjectChip({
    this.icon,
    this.iconWidget,
    required this.label,
    required this.tooltip,
  }) : assert(icon != null || iconWidget != null);

  final IconData? icon;
  final Widget? iconWidget;
  final String label;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Tooltip(
      message: tooltip,
      child: Semantics(
        label: tooltip,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.28),
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              iconWidget ?? Icon(icon, size: 14, color: scheme.primary),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SubjectEmptyState extends StatelessWidget {
  const _SubjectEmptyState({
    this.icon,
    this.iconWidget,
    required this.title,
    required this.message,
  }) : assert(icon != null || iconWidget != null);

  final IconData? icon;
  final Widget? iconWidget;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.6),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: scheme.primary.withValues(alpha: 0.2),
                    width: 1,
                  ),
                ),
                child: Center(
                  child: iconWidget ?? Icon(icon, size: 34, color: scheme.primary),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                title,
                textAlign: TextAlign.center,
                style: text.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ações disponíveis no menu de cada material.
enum _MaterialAction { download, rename, replace, move, remove }

/// Linha de menu com ícone e rótulo, no padrão visual do app.
class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.label,
    this.color,
  });

  final IconData icon;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = color ?? scheme.primary;
    final fg = color ?? scheme.onSurface;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Ícone dentro de um quadrado tonal: dá hierarquia e alvo de leitura
        // claro, sem depender de cor de fundo do popup.
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 17, color: accent),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            softWrap: false,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
        ),
      ],
    );
  }
}
