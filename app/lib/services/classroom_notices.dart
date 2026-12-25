import 'app_auth.dart';

typedef NoticesRequest = Future<Map<String, dynamic>> Function(String action, Map<String, dynamic> payload);
typedef ClassroomNoticesLoader = Future<List<Map<String, dynamic>>> Function(String classroomId);
class NoticesUnavailable implements Exception {}
class ClassroomNotices {
  static Future<List<Map<String, dynamic>>> load(String classroomId, {NoticesRequest? request}) async {
    if (classroomId.trim().isEmpty) throw ArgumentError.value(classroomId, 'classroomId');
    final read = request ?? (action, payload) => AppAuth.authenticatedRequest(action, payload, function: 'educonnect-academic');
    final items = <Map<String, dynamic>>[];
    final cursors = <String>{};
    String? cursor;
    do {
      final result = await read('list_notices', {'room_id': classroomId, 'limit': 50, 'cursor': cursor, 'include_archived': false});
      final rows = result['notices'];
      final total = result['total_count'];
      final next = result['next_cursor'];
      final caps = result['capabilities'];
      if (rows is! List || total is! int || total < rows.length || caps is! Map || caps['can_read'] != true ||
          (next != null && (next is! String || next.isEmpty))) {
        throw NoticesUnavailable();
      }
      final now = DateTime.now().toUtc();
      for (final row in rows) {
        if (row is! Map) {
          throw NoticesUnavailable();
        }
        if (row['room_id'] != classroomId || row['status'] != 'published') continue;
        if (row['id'] is! String || row['title'] is! String || row['body'] is! String) {
          throw NoticesUnavailable();
        }
        final publishAtStr = row['publish_at'];
        if (publishAtStr is String) {
          final dt = DateTime.tryParse(publishAtStr)?.toUtc();
          if (dt != null && dt.isAfter(now)) continue;
        }
        final expiresAtStr = row['expires_at'];
        if (expiresAtStr is String) {
          final dt = DateTime.tryParse(expiresAtStr)?.toUtc();
          if (dt != null && dt.isBefore(now)) continue;
        }
        items.add(Map<String, dynamic>.from(row));
      }
      cursor = next as String?;
      if (cursor != null && !cursors.add(cursor)) {
        throw NoticesUnavailable();
      }
    } while (cursor != null);
    return items;
  }

  static Future<bool> publishNotice({
    required String classroomId,
    required String title,
    required String body,
    bool pinned = false,
  }) async {
    try {
      final res = await AppAuth.authenticatedRequest(
        'upsert_notice',
        {
          'room_id': classroomId,
          'title': title,
          'body': body,
          'status': 'published',
          'pinned': pinned,
        },
        function: 'educonnect-academic',
      );
      return res['id'] != null;
    } catch (_) {
      return false;
    }
  }
}
