import 'package:flutter/foundation.dart';
import '../models/calendar_event.dart';
import '../screens/subject_detail_screen.dart';
import 'app_auth.dart';
import 'app_backend.dart';
import 'quimica_data.dart';
import 'text_cleaner.dart';

typedef CalendarEventsRequest = Future<Map<String, dynamic>> Function(
  String action,
  Map<String, dynamic> payload,
);

enum CalendarSourceState {
  authoritativeRemote,
  authoritativeEmpty,
  cachedAuthorized,
  offlineFallback,
  error,
}

class CalendarFetchResult {
  const CalendarFetchResult({
    required this.events,
    required this.sourceState,
    this.totalCount = 0,
    this.capabilities,
    this.errorMessage,
    this.isOffline = false,
  });

  final List<CalendarEvent> events;
  final CalendarSourceState sourceState;
  final int totalCount;
  final Map<String, dynamic>? capabilities;
  final String? errorMessage;
  final bool isOffline;

  bool get isAuthoritative =>
      sourceState == CalendarSourceState.authoritativeRemote ||
      sourceState == CalendarSourceState.authoritativeEmpty;

  bool get isAuthoritativeEmpty =>
      sourceState == CalendarSourceState.authoritativeEmpty ||
      (sourceState == CalendarSourceState.authoritativeRemote && events.isEmpty);

  bool get isOfflineFallback =>
      sourceState == CalendarSourceState.offlineFallback;

  bool get isError => sourceState == CalendarSourceState.error;
}

class CalendarMutationResult {
  const CalendarMutationResult({
    required this.isSuccess,
    this.event,
    this.errorMessage,
  });

  final bool isSuccess;
  final CalendarEvent? event;
  final String? errorMessage;

  factory CalendarMutationResult.success(CalendarEvent event) =>
      CalendarMutationResult(isSuccess: true, event: event);

  factory CalendarMutationResult.failure(String message) =>
      CalendarMutationResult(isSuccess: false, errorMessage: message);
}

class AcademicCalendarCatalog {
  AcademicCalendarCatalog._();

  static const String defaultRoomId = 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c';

  static final Map<String, List<CalendarEvent>> _cache = {};

  static void clearCache() {
    _cache.clear();
  }

  /// Checks if an event is active on [day] (checked at midnight date level).
  /// Respects half-open interval [start, end) for all-day events and timed events
  /// in America/Fortaleza timezone (UTC-3).
  static bool isEventOnDay(CalendarEvent event, DateTime day) {
    final target = DateTime(day.year, day.month, day.day);

    if (event.allDay) {
      if (event.startDate == null || event.endDateExclusive == null) {
        return false;
      }
      final s = DateTime(
        event.startDate!.year,
        event.startDate!.month,
        event.startDate!.day,
      );
      final e = DateTime(
        event.endDateExclusive!.year,
        event.endDateExclusive!.month,
        event.endDateExclusive!.day,
      );
      return !target.isBefore(s) && target.isBefore(e);
    }

    if (event.startsAt != null && event.endsAt != null) {
      // America/Fortaleza is UTC-3 year-round (no DST).
      const fortalezaOffset = Duration(hours: -3);
      final fStart = event.startsAt!.toUtc().add(fortalezaOffset);
      final fEnd = event.endsAt!.toUtc().add(fortalezaOffset);

      final dayStart = DateTime(target.year, target.month, target.day);
      final dayEndExclusive = dayStart.add(const Duration(days: 1));

      return fStart.isBefore(dayEndExclusive) && fEnd.isAfter(dayStart);
    }

    return false;
  }

  /// Converts previously approved QuimicaData historical items to CalendarEvents.
  /// Never imports unapproved lot 131.
  static List<CalendarEvent> getHistoricalSnapshot() {
    final items = <CalendarEvent>[];

    for (final evt in QuimicaData.schoolCalendar) {
      final dates = evt.date.split(' - ');
      DateTime parse(String value) {
        final parts = value.split('/').map(int.parse).toList();
        return DateTime(parts.length == 3 ? parts[2] : 2026, parts[1], parts[0]);
      }

      final start = parse(dates.first);
      final end = parse(dates.last).add(const Duration(days: 1));

      items.add(CalendarEvent(
        id: 'hist-school-${evt.category}-${evt.title.hashCode.abs()}',
        roomId: defaultRoomId,
        title: evt.title,
        description: 'Calendário Acadêmico 2026 - Histórico Local Aprovado',
        location: 'IFCE Campus',
        kind: evt.category == 'ferias' ? 'ferias' : (evt.category == 'feriado' ? 'feriado' : 'academico'),
        allDay: true,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 1,
        startDate: start,
        endDateExclusive: end,
        sourceMeta: const {'is_historical_fallback': true},
      ));
    }

    for (final a in QuimicaData.assessments) {
      final iso = RegExp(r'^\d{4}-\d{2}-\d{2}$');
      final parts = iso.hasMatch(a.date)
          ? a.date.split('-').map(int.parse).toList().reversed.toList()
          : a.date.split('/').map(int.parse).toList();
      final year = parts.length == 3 ? parts[2] : 2026;
      final start = DateTime(year, parts[1], parts[0]);

      items.add(CalendarEvent(
        id: 'hist-eval-${a.subjectName}-${a.date.replaceAll('/', '-')}',
        roomId: defaultRoomId,
        subjectId: a.subjectName,
        title: '${a.subjectName}: ${a.description}',
        description: 'Avaliação (${a.type}) de ${a.subjectName} - Turma 2 Química',
        location: QuimicaData.defaultRoom,
        kind: 'avaliacao',
        allDay: true,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 1,
        startDate: start,
        endDateExclusive: start.add(const Duration(days: 1)),
        sourceMeta: const {'is_historical_fallback': true},
      ));
    }

    return items;
  }

  static CalendarFetchResult getInitialFallbackResult() {
    return CalendarFetchResult(
      events: getHistoricalSnapshot(),
      sourceState: CalendarSourceState.offlineFallback,
      isOffline: true,
    );
  }

  /// Loads events remotely with pagination, exact room and status 'published' filtering,
  /// capabilities enforcement, and distinct error/offline handling.
  static Future<CalendarFetchResult> loadEvents({
    required String roomId,
    String? subjectId,
    DateTime? startDate,
    DateTime? endDate,
    bool forceRefresh = false,
    CalendarEventsRequest? request,
  }) async {
    final cleanRoomId = roomId.trim();
    if (cleanRoomId.isEmpty) {
      throw ArgumentError.value(roomId, 'roomId', 'Room ID não pode ser vazio.');
    }

    // Always reauthorize online; never return another account's cached room data.
    final cacheKey = '${AppAuth.currentId}:$cleanRoomId:$subjectId:$startDate:$endDate';

    final CalendarEventsRequest executeRequest = request ??
        (action, payload) => AppAuth.authenticatedRequest(
              action,
              payload,
              function: 'educonnect-academic',
            );

    // If no custom request is injected and backend is offline / unauthenticated,
    // immediately return honest offline fallback.
    if (request == null && (!AppBackend.initialized && !AppAuth.isSignedIn)) {
      return getInitialFallbackResult();
    }

    final anchor = startDate ?? DateTime(DateTime.now().year, DateTime.now().month);
    final rangeEnd = endDate ?? DateTime(anchor.year, anchor.month + 1);
    final accumulatedEvents = <CalendarEvent>[];
    final seenCursors = <String>{};
    String? cursor;
    Map<String, dynamic>? lastCaps;

    try {
      do {
        final payload = <String, dynamic>{
          'room_id': cleanRoomId,
          if (subjectId != null) 'subject_id': subjectId,
          'limit': 50,
          'start_date': '${anchor.year.toString().padLeft(4, '0')}-${anchor.month.toString().padLeft(2, '0')}-${anchor.day.toString().padLeft(2, '0')}',
          'end_date': '${rangeEnd.year.toString().padLeft(4, '0')}-${rangeEnd.month.toString().padLeft(2, '0')}-${rangeEnd.day.toString().padLeft(2, '0')}',
          if (cursor != null) 'cursor': cursor,
          if (startDate != null)
            'start_date':
                '${startDate.year.toString().padLeft(4, '0')}-${startDate.month.toString().padLeft(2, '0')}-${startDate.day.toString().padLeft(2, '0')}',
          if (endDate != null)
            'end_date':
                '${endDate.year.toString().padLeft(4, '0')}-${endDate.month.toString().padLeft(2, '0')}-${endDate.day.toString().padLeft(2, '0')}',
        };

        final response = await executeRequest('list_events', payload);

        final caps = response['capabilities'];
        if (caps is! Map || caps['can_read'] != true) {
          return const CalendarFetchResult(events: [], sourceState: CalendarSourceState.error, errorMessage: 'Sem permissão ou autorização do calendário indisponível.');
        }
        lastCaps = Map<String, dynamic>.from(caps);

        final rawRows = response['events'];
        if (rawRows is! List) {
          throw const FormatException('Formato de resposta inválido para events.');
        }

        for (final item in rawRows) {
          if (item is! Map) continue;
          final map = Map<String, dynamic>.from(item);

          // Exact room filter
          if (map['room_id'] != cleanRoomId) continue;

          // Strict status filter: only 'published' events are exposed
          if (map['status'] != 'published') continue;

          if (subjectId != null && map['subject_id'] != subjectId) continue;

          try {
            accumulatedEvents.add(CalendarEvent.fromJson(map));
          } catch (e) {
            debugPrint('[AcademicCalendarCatalog] Falha ao deserializar evento: $e');
          }
        }

        final next = response['next_cursor'] as String?;
        if (next != null && next.isNotEmpty) {
          if (seenCursors.contains(next)) {
            // Protect against infinite loop if backend repeats cursor
            throw const FormatException('Cursor repetido: calendário incompleto.');
          }
          seenCursors.add(next);
          cursor = next;
        } else {
          cursor = null;
        }
      } while (cursor != null);

      if (accumulatedEvents.isEmpty) {
        _cache[cacheKey] = const [];
        return CalendarFetchResult(
          events: const [],
          sourceState: CalendarSourceState.authoritativeEmpty,
          totalCount: 0,
          capabilities: lastCaps,
        );
      }

      _cache[cacheKey] = List.unmodifiable(accumulatedEvents);
      return CalendarFetchResult(
        events: List.unmodifiable(accumulatedEvents),
        sourceState: CalendarSourceState.authoritativeRemote,
        totalCount: accumulatedEvents.length,
        capabilities: lastCaps,
      );
    } catch (e) {
      final isNetworkOffline = e is AuthOfflineFailure ||
          e.toString().toLowerCase().contains('offline') ||
          e.toString().toLowerCase().contains('network') ||
          e.toString().toLowerCase().contains('socket') ||
          e.toString().toLowerCase().contains('conexão') ||
          e.toString().toLowerCase().contains('unreachable');

      if (isNetworkOffline && _cache.containsKey(cacheKey) && _cache[cacheKey]!.isNotEmpty) {
        return CalendarFetchResult(
          events: _cache[cacheKey]!,
          sourceState: CalendarSourceState.cachedAuthorized,
          isOffline: isNetworkOffline,
          errorMessage: e.toString(),
        );
      }

      final isQuimica = cleanRoomId == defaultRoomId ||
          cleanRoomId.toLowerCase().contains('quimica');
      final fallbackEvents =
          isQuimica ? getHistoricalSnapshot() : const <CalendarEvent>[];

      return CalendarFetchResult(
        events: isNetworkOffline ? fallbackEvents : const [],
        sourceState: isNetworkOffline
            ? CalendarSourceState.offlineFallback
            : CalendarSourceState.error,
        errorMessage: isNetworkOffline
            ? 'Modo offline: exibindo histórico local'
            : 'Erro ao carregar calendário: $e',
        isOffline: isNetworkOffline,
      );
    }
  }

  /// Resolves schedules for a subject, keeping weekly slots and mapping remote
  /// published assessments with real dates.
  static Future<List<SubjectScheduleItem>> schedulesForSubject(
    String subjectQuery, {
    String? roomId,
    DateTime? referenceDate,
    CalendarEventsRequest? request,
  }) async {
    final target = QuimicaData.normalizeName(subjectQuery);
    final slots = QuimicaData.weeklySlots
        .where((s) => QuimicaData.normalizeName(s.subjectName) == target)
        .toList();

    final items = <SubjectScheduleItem>[];

    // 1. Weekly slots base (ALWAYS preserved)
    items.addAll(slots.map((s) {
      final capitalizedDay = s.dayOfWeek.split('-').map((part) =>
        part.isNotEmpty ? '${part[0].toUpperCase()}${part.substring(1)}' : ''
      ).join('-');
      return SubjectScheduleItem(
        id: 'slot-${s.dayOfWeek}-${s.startTime.replaceAll(':', '')}',
        title: 'Aula de ${s.subjectName}',
        dayOfWeek: capitalizedDay,
        timeRange: s.timeRange,
        room: s.room.isNotEmpty ? s.room : QuimicaData.defaultRoom,
      );
    }));

    // 2. Fetch events or fallback
    final rId = roomId ?? defaultRoomId;
    final result = await loadEvents(roomId: rId, request: request);

    if (result.isAuthoritative || result.sourceState == CalendarSourceState.cachedAuthorized) {
      final subjectEvents = result.events.where((e) {
        if (e.kind != 'avaliacao' || e.subjectId == null) return false;
        return e.subjectId == subjectQuery ||
            e.title.toUpperCase().contains(target) ||
            QuimicaData.normalizeName(e.subjectId!) == target;
      }).toList();

      for (final ev in subjectEvents) {
        final dt = ev.startDate ?? ev.startsAt?.toLocal();
        final dateFormatted = dt != null
            ? '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}'
            : '';
        items.add(SubjectScheduleItem(
          id: ev.id,
          title: TextCleaner.cleanAssessmentTitle(
            ev.description.isNotEmpty ? ev.description : ev.title,
          ),
          dayOfWeek: 'Avaliação: $dateFormatted',
          timeRange: 'AVALIAÇÃO',
          room: ev.location.isNotEmpty ? ev.location : QuimicaData.defaultRoom,
          calendarEvent: ev,
          date: dt,
          formattedDate: dateFormatted,
        ));
      }
    } else {
      final evts = QuimicaData.assessmentsForSubject(target);
      for (final ev in evts) {
        DateTime? dt;
        try {
          dt = DateTime.tryParse(ev.date);
        } catch (_) {}
        final dateFormatted = dt != null
            ? '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}'
            : ev.date;
        items.add(SubjectScheduleItem(
          id: 'eval-${target.hashCode}-${ev.date}',
          title: TextCleaner.cleanAssessmentTitle(ev.description),
          dayOfWeek: 'Avaliação: $dateFormatted',
          timeRange: ev.type.toUpperCase(),
          room: QuimicaData.defaultRoom,
          date: dt,
          formattedDate: dateFormatted,
        ));
      }
    }

    return items;
  }

  /// Creates or updates a calendar event through the authoritative edge function.
  /// Never executes mutations while offline or unauthenticated.
  static Future<CalendarMutationResult> upsertEvent({
    required String roomId,
    required CalendarEvent event,
    int? expectedVersion,
    required String requestId,
    bool? publishNotice,
    CalendarEventsRequest? request,
  }) async {
    final cleanRoomId = roomId.trim();
    if (cleanRoomId.isEmpty) {
      return CalendarMutationResult.failure('ID da turma não pode ser vazio.');
    }

    if (request == null && (!AppBackend.initialized && !AppAuth.isSignedIn)) {
      return CalendarMutationResult.failure('Sem conexão para salvar evento.');
    }

    final CalendarEventsRequest executeRequest = request ??
        (action, payload) => AppAuth.authenticatedRequest(
              action,
              payload,
              function: 'educonnect-academic',
            );

    try {
      final payload = CalendarEvent.buildUpsertEnvelope(
        roomId: cleanRoomId,
        event: event.toBackendEventPayload(),
        expectedVersion: expectedVersion,
        requestId: requestId,
        publishNotice: publishNotice,
      );

      final response = await executeRequest('upsert_event', payload);
      final rawEvent = response['event'];
      if (rawEvent is! Map) {
        return CalendarMutationResult.failure(
          'Resposta inválida do servidor ao salvar evento.',
        );
      }

      final saved = CalendarEvent.fromJson(
        Map<String, dynamic>.from(rawEvent),
      );
      clearCache();
      return CalendarMutationResult.success(saved);
    } catch (e) {
      return CalendarMutationResult.failure('Falha ao salvar evento: $e');
    }
  }

  /// Cancels an existing calendar event through the authoritative edge function.
  /// Never executes mutations while offline or unauthenticated.
  static Future<CalendarMutationResult> cancelEvent({
    required String roomId,
    required String eventId,
    String? subjectId,
    required int expectedVersion,
    required String requestId,
    CalendarEventsRequest? request,
  }) async {
    final cleanRoomId = roomId.trim();
    final cleanEventId = eventId.trim();
    if (cleanRoomId.isEmpty || cleanEventId.isEmpty) {
      return CalendarMutationResult.failure(
        'Identificadores inválidos para cancelamento.',
      );
    }

    if (request == null && (!AppBackend.initialized && !AppAuth.isSignedIn)) {
      return CalendarMutationResult.failure('Sem conexão para cancelar evento.');
    }

    final CalendarEventsRequest executeRequest = request ??
        (action, payload) => AppAuth.authenticatedRequest(
              action,
              payload,
              function: 'educonnect-academic',
            );

    try {
      final payload = CalendarEvent.buildCancelEnvelope(
        roomId: cleanRoomId,
        eventId: cleanEventId,
        subjectId: subjectId,
        expectedVersion: expectedVersion,
        requestId: requestId,
      );

      final response = await executeRequest('cancel_event', payload);
      final rawEvent = response['event'];
      if (rawEvent is! Map) {
        return CalendarMutationResult.failure(
          'Resposta inválida do servidor ao cancelar evento.',
        );
      }

      final cancelled = CalendarEvent.fromJson(
        Map<String, dynamic>.from(rawEvent),
      );
      clearCache();
      return CalendarMutationResult.success(cancelled);
    } catch (e) {
      return CalendarMutationResult.failure('Falha ao cancelar evento: $e');
    }
  }
}
