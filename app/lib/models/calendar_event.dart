/// A shared agenda record. Date-only events are never converted to UTC midnight.
class CalendarEvent {
  const CalendarEvent({
    required this.id,
    required this.roomId,
    required this.title,
    required this.kind,
    required this.allDay,
    required this.timezone,
    required this.status,
    required this.version,
    this.subjectId,
    this.description = '',
    this.location = '',
    this.startDate,
    this.endDateExclusive,
    this.startsAt,
    this.endsAt,
    this.sourceKey,
    this.sourceMeta = const {},
  });

  final String id;
  final String roomId;
  final String? subjectId;
  final String title;
  final String description;
  final String kind;
  final bool allDay;
  final String timezone;
  final String location;
  final String status;
  final int version;
  final DateTime? startDate;
  final DateTime? endDateExclusive;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final String? sourceKey;
  final Map<String, dynamic> sourceMeta;

  factory CalendarEvent.fromJson(Map<String, dynamic> value) {
    return CalendarEvent(
      id: value['id'] as String,
      roomId: value['room_id'] as String,
      subjectId: value['subject_id'] as String?,
      title: value['title'] as String,
      description: value['description'] as String? ?? '',
      kind: value['kind'] as String,
      allDay: value['all_day'] as bool,
      timezone: value['timezone'] as String? ?? 'America/Fortaleza',
      location: value['location'] as String? ?? '',
      status: value['status'] as String? ?? 'published',
      version: (value['version'] as num?)?.toInt() ?? 1,
      startDate: _optionalDate(value['start_date']),
      endDateExclusive: _optionalDate(value['end_date_exclusive']),
      startsAt: _optionalInstant(value['starts_at']),
      endsAt: _optionalInstant(value['ends_at']),
      sourceKey: value['source_key'] as String?,
      sourceMeta: value['source_meta'] is Map
          ? Map<String, dynamic>.from(value['source_meta'] as Map)
          : const {},
    );
  }

  bool get isImported =>
      (sourceKey != null && sourceKey!.isNotEmpty) ||
      (sourceMeta.isNotEmpty &&
          (sourceMeta['source'] != null ||
              sourceMeta['source_key'] != null ||
              sourceMeta['is_historical_fallback'] == true ||
              sourceMeta['classroom_item_id'] != null ||
              sourceMeta['imported'] == true));

  /// Generates the exact backend event payload accepted by educonnect-academic.
  /// Strict validation: rejects extra keys and rejects the alternative temporal branch.
  Map<String, dynamic> toBackendEventPayload() => <String, dynamic>{
        if (id.isNotEmpty) 'id': id,
        'subject_id': subjectId,
        'title': title,
        'description': description,
        'kind': kind,
        'all_day': allDay,
        'timezone': timezone.isNotEmpty ? timezone : 'America/Fortaleza',
        'location': location,
        'status': status.isNotEmpty ? status : 'published',
        if (allDay) ...{
          'start_date': dateString(startDate!),
          'end_date_exclusive': dateString(endDateExclusive!),
        } else ...{
          'starts_at': startsAt!.toUtc().toIso8601String(),
          'ends_at': endsAt!.toUtc().toIso8601String(),
        },
      };

  Map<String, dynamic> toUpsertJson() => toBackendEventPayload();

  static Map<String, dynamic> buildUpsertEnvelope({
    required String roomId,
    required Map<String, dynamic> event,
    int? expectedVersion,
    required String requestId,
    bool? publishNotice,
  }) =>
      <String, dynamic>{
        'action': 'upsert_event',
        'room_id': roomId,
        'event': event,
        'expected_version': expectedVersion,
        'request_id': requestId,
        if (publishNotice != null) 'publish_notice': publishNotice,
      };

  static Map<String, dynamic> buildCancelEnvelope({
    required String roomId,
    required String eventId,
    String? subjectId,
    required int expectedVersion,
    required String requestId,
  }) =>
      <String, dynamic>{
        'action': 'cancel_event',
        'room_id': roomId,
        'event_id': eventId,
        if (subjectId != null) 'subject_id': subjectId,
        'expected_version': expectedVersion,
        'request_id': requestId,
      };

  static String dateString(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  static DateTime? _optionalDate(dynamic value) =>
      value is String && value.isNotEmpty ? DateTime.parse(value) : null;
  static DateTime? _optionalInstant(dynamic value) =>
      value is String && value.isNotEmpty
          ? DateTime.parse(value).toUtc()
          : null;
}
