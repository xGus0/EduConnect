import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../models/calendar_event.dart';
import '../models/subject.dart';
import '../widgets/agenda_month_calendar.dart';
import '../widgets/agenda_event_editor.dart';
import '../widgets/edu_animated_icon.dart';
import '../services/academic_calendar_catalog.dart';
import '../services/calendar_export.dart';
import '../services/quimica_data.dart';
import '../services/room_catalog.dart';
import '../widgets/agenda_event_presentation.dart';

/// Converts the official agenda records to the calendar export contract.
class AgendaEventBuilder {
  AgendaEventBuilder._();

  static final tz.Location _location = (() {
    tz_data.initializeTimeZones();
    return tz.getLocation('America/Fortaleza');
  })();

  static DateTime _nextDateForDay(
      String dayOfWeek, String timeStr, DateTime now) {
    final parts = timeStr.split(':');
    final hour = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 8 : 8;
    final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;

    int targetWeekday;
    final d = dayOfWeek.toLowerCase();
    if (d.contains('segunda')) {
      targetWeekday = DateTime.monday;
    } else if (d.contains('terça') || d.contains('terca')) {
      targetWeekday = DateTime.tuesday;
    } else if (d.contains('quarta')) {
      targetWeekday = DateTime.wednesday;
    } else if (d.contains('quinta')) {
      targetWeekday = DateTime.thursday;
    } else if (d.contains('sexta')) {
      targetWeekday = DateTime.friday;
    } else {
      targetWeekday = DateTime.monday;
    }

    final localNow = tz.TZDateTime.from(now, _location);
    final daysUntil = (targetWeekday - localNow.weekday) % 7;
    var start = tz.TZDateTime(_location, localNow.year, localNow.month,
        localNow.day + daysUntil, hour, minute);
    if (start.isBefore(now)) {
      start = tz.TZDateTime(
          _location, start.year, start.month, start.day + 7, hour, minute);
    }
    return start;
  }

  static CalendarEvent slot(ClassSlot slot, {required DateTime now}) {
    final start = _nextDateForDay(slot.dayOfWeek, slot.startTime, now);
    final endParts = slot.endTime.split(':').map(int.parse).toList();
    var end = tz.TZDateTime(_location, start.year, start.month, start.day,
        endParts[0], endParts[1]);
    if (!end.isAfter(start)) {
      end = tz.TZDateTime(_location, start.year, start.month, start.day + 1,
          endParts[0], endParts[1]);
    }
    return CalendarEvent(
      id: 'slot-${slot.dayOfWeek}-${slot.startTime.replaceAll(':', '')}',
      roomId: 'quimica-2026',
      title: 'Aula: ${slot.subjectName}',
      description:
          'Aula de ${slot.subjectName} com Prof. ${slot.teacherName} (Turma 2 Química)',
      location: slot.room.isNotEmpty ? slot.room : QuimicaData.defaultRoom,
      kind: 'aula',
      allDay: false,
      timezone: 'America/Fortaleza',
      status: 'published',
      version: 1,
      startsAt: start.toUtc(),
      endsAt: end.toUtc(),
    );
  }

  static int _minutesOf(String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length != 2) return -1;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return -1;
    return h * 60 + m;
  }

  /// Junta aulas consecutivas da mesma disciplina num bloco só. A grade real
  /// da turma tem 1 minuto entre períodos (08:39 -> 08:40), então "encostado"
  /// é 0 ou 1 minuto de intervalo — nada de igualdade exata.
  static List<List<ClassSlot>> mergeConsecutive(List<ClassSlot> slots) {
    final groups = <List<ClassSlot>>[];
    for (final slot in slots) {
      if (groups.isNotEmpty) {
        final last = groups.last.last;
        final gap = _minutesOf(slot.startTime) - _minutesOf(last.endTime);
        if (last.subjectName == slot.subjectName &&
            _minutesOf(slot.startTime) >= 0 &&
            _minutesOf(last.endTime) >= 0 &&
            (gap == 0 || gap == 1)) {
          groups.last.add(slot);
          continue;
        }
      }
      groups.add(<ClassSlot>[slot]);
    }
    return groups;
  }

  static List<ClassSlot> classesOn(DateTime day) {
    final date = DateTime(day.year, day.month, day.day);
    final start = school(QuimicaData.schoolCalendar
        .firstWhere((e) => e.title == 'Início do Ano Letivo 2026')).startDate!;
    final end = school(QuimicaData.schoolCalendar
            .firstWhere((e) => e.title == 'Término das Aulas Regulares 2026'))
        .endDateExclusive!;
    if (date.isBefore(start) || !date.isBefore(end)) return [];
    final events = QuimicaData.schoolCalendar.where((source) {
      final event = school(source);
      return !date.isBefore(event.startDate!) &&
          date.isBefore(event.endDateExclusive!);
    });
    if (events.any((e) => e.category == 'feriado' || e.category == 'ferias')) {
      return [];
    }
    var weekday = day.weekday;
    for (final event in events) {
      if (event.title == 'Sábado Letivo (Horário de Quinta)') {
        weekday = DateTime.thursday;
      }
      if (event.title == 'Sábado Letivo (Horário de Sexta)') {
        weekday = DateTime.friday;
      }
    }
    const days = [
      'segunda-feira',
      'terça-feira',
      'quarta-feira',
      'quinta-feira',
      'sexta-feira'
    ];
    if (weekday > 5) return [];
    return QuimicaData.weeklySlots
        .where((s) => !s.isFree && s.dayOfWeek == days[weekday - 1])
        .toList();
  }

  /// Count periods, not subjects; ongoing periods have already started.
  static int remainingToday(DateTime instant) {
    final now = tz.TZDateTime.from(instant, _location);
    return classesOn(now).where((s) {
      final parts = s.startTime.split(':').map(int.parse).toList();
      return !tz.TZDateTime(
              _location, now.year, now.month, now.day, parts[0], parts[1])
          .isBefore(now);
    }).length;
  }

  static DateTime parseDate(String value) {
    final iso = RegExp(r'^\d{4}-\d{2}-\d{2}$');
    final parts = iso.hasMatch(value)
        ? value.split('-').map(int.parse).toList().reversed.toList()
        : value.split('/').map(int.parse).toList();
    if (parts.length < 2 || parts.length > 3) {
      throw FormatException('Data inválida', value);
    }
    final year = parts.length == 3 ? parts[2] : 2026;
    final date = DateTime(year, parts[1], parts[0]);
    if (date.year != year || date.month != parts[1] || date.day != parts[0]) {
      throw FormatException('Data inválida', value);
    }
    return date;
  }

  static CalendarEvent assessment(AcademicAssessment assessment) {
    final start = parseDate(assessment.date);
    return CalendarEvent(
      id: 'eval-${assessment.subjectName}-${assessment.date.replaceAll('/', '-')}',
      roomId: 'quimica-2026',
      title: '${assessment.subjectName}: ${assessment.description}',
      description:
          'Avaliação (${assessment.type}) de ${assessment.subjectName} - Turma 2 Química',
      location: QuimicaData.defaultRoom,
      kind: 'avaliacao',
      allDay: true,
      timezone: 'America/Fortaleza',
      status: 'published',
      version: 1,
      startDate: start,
      endDateExclusive: start.add(const Duration(days: 1)),
    );
  }

  static CalendarEvent school(SchoolCalendarEvent evt) {
    // Yearless ranges belong to the explicitly displayed academic year 2026.
    final dates = evt.date.split(' - ');
    DateTime parse(String value) {
      final parts = value.split('/').map(int.parse).toList();
      return DateTime(parts.length == 3 ? parts[2] : 2026, parts[1], parts[0]);
    }

    final start = parse(dates.first);
    final end = parse(dates.last).add(const Duration(days: 1));
    return CalendarEvent(
      id: 'cal-${evt.category}-${evt.title.hashCode.abs()}',
      roomId: 'quimica-2026',
      title: evt.title,
      description: 'Calendário Acadêmico 2026 - 2 Química IFCE',
      location: 'IFCE Campus',
      kind: 'calendario',
      allDay: true,
      timezone: 'America/Fortaleza',
      status: 'published',
      version: 1,
      startDate: start,
      endDateExclusive: end,
    );
  }
}

class AgendaScreen extends StatefulWidget {
  const AgendaScreen({
    super.key,
    this.now,
    this.roomId = AcademicCalendarCatalog.defaultRoomId,
    this.roomName,
    this.eventsLoader,
  });
  final DateTime Function()? now;
  final String roomId;
  final String? roomName;
  final Future<CalendarFetchResult> Function(String roomId)? eventsLoader;

  @override
  State<AgendaScreen> createState() => _AgendaScreenState();
}

class _AgendaScreenState extends State<AgendaScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  late DateTime _date;
  late DateTime _month;
  CalendarFetchResult? _calendarResult;
  late DateTime _weekAnchor;
  DateTime? _loadedStart;
  DateTime? _loadedEnd;
  String? _roomName;
  DateTime get _now => tz.TZDateTime.from(
      widget.now?.call() ?? DateTime.now(), AgendaEventBuilder._location);

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    final now = _now;
    _date = DateTime(now.year, now.month, now.day);
    _month = DateTime(now.year, now.month);
    _weekAnchor = _weekStartOf(_date);
    _roomName = widget.roomName ??
        (widget.roomId == AcademicCalendarCatalog.defaultRoomId
            ? '2 Química'
            : null);
    _calendarResult = AcademicCalendarCatalog.getInitialFallbackResult();
    _resolveRoomName();
    _loadRemoteCalendar();
  }

  Future<void> _resolveRoomName() async {
    if (_roomName != null && _roomName!.isNotEmpty) return;
    try {
      final rooms = await RoomCatalog.rooms();
      final match = rooms.where((r) => r.id == widget.roomId).firstOrNull;
      if (match != null && mounted) {
        setState(() => _roomName = match.name);
      }
    } catch (_) {}
  }

  Future<void> _loadRemoteCalendar() async {
    DateTime start;
    DateTime end;
    if (_tabController.index == 1) {
      start = _weekAnchor;
      end = _weekAnchor.add(const Duration(days: 7));
      if (_loadedStart != null &&
          _loadedEnd != null &&
          !start.isBefore(_loadedStart!) &&
          !end.isAfter(_loadedEnd!)) {
        start = _loadedStart!;
        end = _loadedEnd!;
      }
    } else {
      start = DateTime(_month.year, _month.month);
      end = DateTime(_month.year, _month.month + 1);
    }
    await _loadRange(start, end);
  }

  /// Carrega uma janela de calendário e a mantém em cache até sair do intervalo.
  Future<void> _loadRange(DateTime start, DateTime end) async {
    try {
      final result = widget.eventsLoader != null
          ? await widget.eventsLoader!(widget.roomId)
          : await AcademicCalendarCatalog.loadEvents(
              roomId: widget.roomId,
              startDate: start,
              endDate: end,
              forceRefresh: true,
            );
      if (mounted) {
        setState(() {
          _calendarResult = result;
          _loadedStart = start;
          _loadedEnd = end;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _calendarResult = CalendarFetchResult(
            events: AcademicCalendarCatalog.getHistoricalSnapshot(),
            sourceState: CalendarSourceState.error,
            isOffline: true,
            errorMessage: e.toString(),
          );
        });
      }
    }
  }

  void _shiftWeek(int delta) {
    _goToWeek(_weekAnchor.add(Duration(days: 7 * delta)));
  }

  void _goToWeek(DateTime monday) {
    final start = _weekStartOf(monday);
    setState(() {
      _weekAnchor = start;
    });
    final end = start.add(const Duration(days: 7));
    final covered = _loadedStart != null &&
        _loadedEnd != null &&
        !start.isBefore(_loadedStart!) &&
        !end.isAfter(_loadedEnd!);
    if (!covered) {
      _loadRange(start.subtract(const Duration(days: 7)), end);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _addToGoogleCalendar(CalendarEvent event) async {
    final uri = CalendarExport.createGoogleCalendarUri(event);
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível abrir o Google Agenda'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    }
  }

  Future<void> _openAddEventEditor() async {
    List<Subject> subjects = const [];
    try {
      subjects = await RoomCatalog.subjects(widget.roomId);
    } catch (_) {}
    if (!mounted) return;
    await AgendaEventEditor.show(
      context: context,
      roomId: widget.roomId,
      roomName: _roomName ??
          widget.roomName ??
          (widget.roomId == AcademicCalendarCatalog.defaultRoomId
              ? '2 Química'
              : widget.roomId),
      initialDate: _date,
      capabilities: _calendarResult?.capabilities,
      availableSubjects: subjects,
      onSaved: (_) => _loadRemoteCalendar(),
    );
  }

  Future<void> _openEditEventEditor(CalendarEvent event) async {
    List<Subject> subjects = const [];
    try {
      subjects = await RoomCatalog.subjects(widget.roomId);
    } catch (_) {}
    if (!mounted) return;
    await AgendaEventEditor.show(
      context: context,
      roomId: widget.roomId,
      roomName: _roomName ??
          widget.roomName ??
          (widget.roomId == AcademicCalendarCatalog.defaultRoomId
              ? '2 Química'
              : widget.roomId),
      initialEvent: event,
      capabilities: _calendarResult?.capabilities,
      availableSubjects: subjects,
      onSaved: (_) => _loadRemoteCalendar(),
      onCancelled: (_) => _loadRemoteCalendar(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final canPublish =
        _calendarResult?.capabilities?['can_publish_events'] == true ||
            _calendarResult?.capabilities?['can_admin'] == true;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Agenda',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
            ),
            Text(
              _roomName ??
                  (widget.roomId == AcademicCalendarCatalog.defaultRoomId
                      ? '2 Química'
                      : widget.roomId),
              style: TextStyle(
                fontSize: 12,
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        actions: [
          if (canPublish)
            IconButton(
              key: const Key('agenda_add_event_action'),
              tooltip: 'Adicionar evento',
              icon: const Icon(LucideIcons.plus),
              onPressed: _openAddEventEditor,
            ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: scheme.primary,
          labelColor: scheme.primary,
          unselectedLabelColor: scheme.onSurfaceVariant,
          dividerColor: Colors.transparent,
          labelStyle: const TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
          unselectedLabelStyle: const TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
          tabs: const [
            Tab(
              icon: EduAnimatedIcon(iconName: 'calendar-twotone', size: 18),
              text: 'Calendário',
            ),
            Tab(
              icon: EduAnimatedIcon(iconName: 'clock', size: 18),
              text: 'Semana',
            ),
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        child: TabBarView(
          controller: _tabController,
          children: [
            _buildSchoolCalendarTab(scheme, text),
            _buildWeekTab(scheme, text),
          ],
        ),
      ),
    );
  }

  // ───────────────────────── Aba Semana ─────────────────────────
  // Formato da agenda que a liderança envia no WhatsApp: um bloco por dia,
  // marcadores curtos, tipos visíveis (aula/prova/seminário/feriado) e resumo
  // calculado. Nenhum texto é inventado: o que não existe na fonte não aparece.

  DateTime _weekStartOf(DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    return d.subtract(Duration(days: d.weekday - 1));
  }

  bool _isHolidayEvent(CalendarEvent event) {
    final t = event.title.toLowerCase();
    return t.contains('feriado') ||
        t.contains('recesso') ||
        t.contains('férias') ||
        t.contains('ferias') ||
        t.contains('não letivo') ||
        t.contains('nao letivo');
  }

  AgendaEventPresentation _assessmentDisplay(CalendarEvent event) =>
      AgendaEventPresentation.assessment(
        event,
        subjects: widget.roomId == AcademicCalendarCatalog.defaultRoomId
            ? QuimicaData.weeklySlots.map((s) => s.subjectName).toSet()
            : const <String>[],
        roomName: _roomName,
      );

  List<_AgendaEntry> _entriesFor(DateTime day) {
    final entries = <_AgendaEntry>[];
    final events = _eventsOn(day);
    final hasHoliday = events.any(_isHolidayEvent);

    for (final event in events) {
      final t = event.title.toLowerCase();
      if (_isHolidayEvent(event)) {
        entries.add(_AgendaEntry(
            kind: _AgendaKind.holiday, title: event.title, event: event));
        continue;
      }
      final isAssessment = event.kind == 'avaliacao' ||
          t.contains('avaliação') ||
          t.contains('avaliacao') ||
          t.contains('prova');
      if (isAssessment) {
        final isSeminar = t.contains('seminário') || t.contains('seminario');
        final display = _assessmentDisplay(event);
        entries.add(_AgendaEntry(
          kind: isSeminar ? _AgendaKind.seminar : _AgendaKind.exam,
          title: display.title,
          detail: display.subject,
          event: event,
        ));
      } else {
        entries.add(_AgendaEntry(
            kind: _AgendaKind.event, title: event.title, event: event));
      }
    }

    // Feriado/recesso substitui a grade do dia (proposta P10).
    if (!hasHoliday) {
      for (final group in AgendaEventBuilder.mergeConsecutive(
          AgendaEventBuilder.classesOn(day))) {
        entries.add(_AgendaEntry(
          kind: _AgendaKind.lesson,
          title: group.first.subjectName,
          detail: '${group.first.startTime} - ${group.last.endTime}',
        ));
      }
    }
    return entries;
  }

  Widget _buildWeekTab(ColorScheme scheme, TextTheme text) {
    final start = _weekAnchor;
    final days = List<DateTime>.generate(
      6,
      (i) => start.add(Duration(days: i)),
    );
    final end = start.add(const Duration(days: 5));
    final today = DateTime(_now.year, _now.month, _now.day);

    var exams = 0;
    var seminars = 0;
    var holidays = 0;
    var emptyDays = 0;
    final perDay = <DateTime, List<_AgendaEntry>>{};
    for (final day in days) {
      final entries = _entriesFor(day);
      perDay[day] = entries;
      exams += entries.where((e) => e.kind == _AgendaKind.exam).length;
      seminars += entries.where((e) => e.kind == _AgendaKind.seminar).length;
      if (entries.any((e) => e.kind == _AgendaKind.holiday)) holidays++;
      if (entries.isEmpty && day.weekday < DateTime.saturday) emptyDays++;
    }

    String two(int v) => v.toString().padLeft(2, '0');
    final isSundayAtAnchor =
        today.weekday == DateTime.sunday && _weekAnchor == _weekStartOf(today);
    final summaryParts = <String>[
      if (exams > 0) '$exams ${exams == 1 ? 'prova' : 'provas'}',
      if (seminars > 0)
        '$seminars ${seminars == 1 ? 'seminário' : 'seminários'}',
      if (holidays > 0) '$holidays ${holidays == 1 ? 'feriado' : 'feriados'}',
      if (emptyDays > 0)
        '$emptyDays ${emptyDays == 1 ? 'dia sem aula' : 'dias sem aula'}',
    ];
    final isOffline = _calendarResult?.isOffline == true;

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            border: Border(
              bottom: BorderSide(color: scheme.outlineVariant, width: 0.6),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Semana anterior',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(LucideIcons.chevronLeft, size: 20),
                    onPressed: () => _shiftWeek(-1),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          'Semana de ${two(start.day)}/${two(start.month)} a ${two(end.day)}/${two(end.month)}',
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        Text(
                          isSundayAtAnchor && summaryParts.isEmpty
                              ? 'Semana encerrada'
                              : isSundayAtAnchor
                                  ? 'Semana encerrada · ${summaryParts.join(' · ')}'
                                  : summaryParts.isEmpty
                                      ? 'Semana sem provas, seminários ou feriados'
                                      : summaryParts.join(' · '),
                          style: text.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Próxima semana',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(LucideIcons.chevronRight, size: 20),
                    onPressed: () => _shiftWeek(1),
                  ),
                ],
              ),
              if (_weekAnchor != _weekStartOf(today))
                Align(
                  alignment: Alignment.center,
                  child: TextButton.icon(
                    onPressed: () => _goToWeek(_weekStartOf(today)),
                    icon: const Icon(LucideIcons.calendarClock, size: 16),
                    label: const Text('Voltar para hoje'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (isOffline)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(14, 10, 14, 0),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.wifiOff,
                    size: 14, color: scheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Calendário remoto indisponível: exibindo apenas a grade local',
                    style: text.labelSmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
            itemCount: days.length,
            itemBuilder: (context, index) {
              final day = days[index];
              return _buildDayAgendaCard(
                day,
                perDay[day] ?? const <_AgendaEntry>[],
                day == today,
                scheme,
                text,
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildDayAgendaCard(
    DateTime day,
    List<_AgendaEntry> entries,
    bool isToday,
    ColorScheme scheme,
    TextTheme text,
  ) {
    const weekdays = [
      'Segunda',
      'Terça',
      'Quarta',
      'Quinta',
      'Sexta',
      'Sábado',
      'Domingo',
    ];
    final kinds = <_AgendaKind>{for (final e in entries) e.kind};
    final isHoliday = kinds.contains(_AgendaKind.holiday);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isToday
              ? scheme.primary.withValues(alpha: 0.55)
              : scheme.outlineVariant.withValues(alpha: 0.45),
          width: isToday ? 1.4 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  weekdays[day.weekday - 1],
                  style: text.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: isToday ? scheme.primary : scheme.onSurface,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '${day.day.toString().padLeft(2, '0')}/${day.month.toString().padLeft(2, '0')}',
                  style: text.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                if (isToday)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'hoje',
                      style: text.labelSmall?.copyWith(
                        color: scheme.onPrimaryContainer,
                        fontWeight: FontWeight.w700,
                        fontSize: 10,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (entries.isEmpty)
              Row(
                children: [
                  Icon(LucideIcons.calendarOff,
                      size: 14, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Flexible(
                      child: Text(
                    isHoliday ? 'Sem aula' : 'Sem informações para este dia',
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontStyle: FontStyle.italic,
                    ),
                  )),
                ],
              )
            else ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final kind in _AgendaKind.values)
                    if (kinds.contains(kind)) _kindChip(kind, scheme, text),
                ],
              ),
              const SizedBox(height: 8),
              for (final entry in entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: entry.event != null
                        ? () => _openEditEventEditor(entry.event!)
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                color: _kindColor(entry.kind, scheme),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: RichText(
                              text: TextSpan(
                                style: text.bodySmall?.copyWith(
                                  color: scheme.onSurface,
                                  height: 1.35,
                                ),
                                children: [
                                  TextSpan(
                                    text: entry.title,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600),
                                  ),
                                  if (entry.detail != null)
                                    TextSpan(
                                      text: '  ·  ${entry.detail}',
                                      style: TextStyle(
                                        color: scheme.onSurfaceVariant,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _kindChip(_AgendaKind kind, ColorScheme scheme, TextTheme text) {
    final (bg, fg, label) = switch (kind) {
      _AgendaKind.lesson => (
          scheme.surfaceContainerHighest,
          scheme.onSurfaceVariant,
          'Aula',
        ),
      _AgendaKind.exam => (
          scheme.primaryContainer,
          scheme.onPrimaryContainer,
          'Prova',
        ),
      _AgendaKind.seminar => (
          scheme.tertiaryContainer,
          scheme.onTertiaryContainer,
          'Seminário',
        ),
      _AgendaKind.holiday => (
          scheme.errorContainer,
          scheme.onErrorContainer,
          'Feriado',
        ),
      _AgendaKind.event => (
          scheme.secondaryContainer,
          scheme.onSecondaryContainer,
          'Evento',
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: text.labelSmall?.copyWith(
          color: fg,
          fontWeight: FontWeight.w700,
          fontSize: 10,
        ),
      ),
    );
  }

  Color _kindColor(_AgendaKind kind, ColorScheme scheme) => switch (kind) {
        _AgendaKind.lesson => scheme.primary,
        _AgendaKind.exam => scheme.primary,
        _AgendaKind.seminar => scheme.tertiary,
        _AgendaKind.holiday => scheme.error,
        _AgendaKind.event => scheme.secondary,
      };

  List<CalendarEvent> _eventsOn(DateTime day) {
    final result = _calendarResult;
    if (result == null) return const [];
    return result.events
        .where((event) => AcademicCalendarCatalog.isEventOnDay(event, day))
        .toList();
  }

  Widget _buildSchoolCalendarTab(ColorScheme scheme, TextTheme text) {
    final events = _eventsOn(_date);
    final slots = AgendaEventBuilder.classesOn(_date);
    final remaining = AgendaEventBuilder.remainingToday(_now);
    final isOffline = _calendarResult?.isOffline == true;

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      children: [
        if (isOffline) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.wifiOff,
                    size: 14, color: scheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(
                  'Modo offline: exibindo histórico local',
                  style:
                      text.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                )),
              ],
            ),
          ),
        ],
        Text(
            '$remaining ${remaining == 1 ? 'aula restante' : 'aulas restantes'} hoje',
            style: text.titleMedium),
        const SizedBox(height: 4),
        Text(
            'Horários ainda não iniciados em Fortaleza. Cada período conta como uma aula; horários livres não contam.',
            style: text.bodySmall),
        const SizedBox(height: 12),
        AgendaMonthCalendar(
          month: _month,
          selected: _date,
          today: _now,
          hasEvent: (day) => _eventsOn(day).isNotEmpty,
          onMonth: (delta) => setState(() {
            _month = DateTime(_month.year, _month.month + delta);
            _date = _month;
            _loadRemoteCalendar();
          }),
          onToday: () => setState(() {
            final now = _now;
            _date = DateTime(now.year, now.month, now.day);
            _month = DateTime(now.year, now.month);
          }),
          onSelect: (day) => setState(() => _date = day),
        ),
        const SizedBox(height: 20),
        Text(
            '${_date.day.toString().padLeft(2, '0')}/${_date.month.toString().padLeft(2, '0')}/${_date.year}',
            style: text.titleLarge),
        const SizedBox(height: 12),
        for (final event in events)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(event.kind == 'avaliacao'
                ? _assessmentDisplay(event).title
                : event.title),
            subtitle: Text(event.kind == 'avaliacao'
                ? [
                    'Avaliação',
                    if (_assessmentDisplay(event).subject != null)
                      _assessmentDisplay(event).subject!
                  ].join(' · ')
                : 'Calendário acadêmico'),
            onTap: () => _openEditEventEditor(event),
            trailing: IconButton(
                tooltip: 'Adicionar ao Google Agenda',
                icon: const EduAnimatedIcon(
                  iconName: 'calendar-twotone',
                  size: 20,
                ),
                onPressed: () => _addToGoogleCalendar(event)),
          ),
        if (events.isEmpty)
          const Text('Nenhum evento registrado para este dia.'),
        const SizedBox(height: 8),
        Text('${slots.length} aulas previstas', style: text.titleMedium),
        Text(
            'Grade semanal + calendário de 2026. Considera apenas feriados, recessos e sábados letivos registrados; alterações não informadas não são previstas.',
            style: text.bodySmall),
        if (slots.isEmpty)
          const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Nenhuma aula prevista na base disponível.')),
        for (final group in AgendaEventBuilder.mergeConsecutive(slots))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(group.first.subjectName),
            subtitle: Text(group.length > 1
                ? '${group.first.startTime} - ${group.last.endTime} '
                    '· ${group.length} aulas • ${group.first.room}\n'
                    '${group.first.teacherName}'
                : '${group.first.timeRange} • ${group.first.room}\n'
                    '${group.first.teacherName}'),
            isThreeLine: true,
          ),
      ],
    );
  }
}

enum _AgendaKind { lesson, exam, seminar, holiday, event }

class _AgendaEntry {
  const _AgendaEntry({
    required this.kind,
    required this.title,
    this.detail,
    this.event,
  });
  final _AgendaKind kind;
  final String title;
  final String? detail;
  final CalendarEvent? event;
}
