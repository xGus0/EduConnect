import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'academic_activities_catalog.dart';
import 'app_auth.dart';
import 'app_backend.dart';
import 'app_version.dart';
import 'classroom_notices.dart';
import 'quimica_materials_catalog.dart';

enum HomeFeedKind { notice, material, update }

typedef HomeFeedRequest = Future<Map<String, dynamic>> Function(
    String action, Map<String, dynamic> payload);
typedef HomeFeedLoader = Future<List<HomeFeedItem>> Function(List<String> roomIds);

class HomeFeedItem {
  const HomeFeedItem({
    required this.id,
    required this.title,
    required this.body,
    required this.kind,
    this.createdAt,
    this.expiresAt,
    this.roomId,
    this.subjectId,
    this.isPinned = false,
  });

  final String id;
  final String title;
  final String body;
  final HomeFeedKind kind;
  final DateTime? createdAt;
  final DateTime? expiresAt;
  final String? roomId;
  final String? subjectId;
  final bool isPinned;
}

class HomeFeedResult extends ListBase<HomeFeedItem> {
  HomeFeedResult({
    required List<HomeFeedItem> items,
    this.noticesUnavailable = false,
    this.activitiesUnavailable = false,
    this.isFromCache = false,
  }) : _items = List.unmodifiable(items);

  final List<HomeFeedItem> _items;
  final bool noticesUnavailable;
  final bool activitiesUnavailable;
  final bool isFromCache;

  bool get hasPartialFailure => noticesUnavailable || activitiesUnavailable;
  bool get allUnavailable => noticesUnavailable && activitiesUnavailable;

  @override
  int get length => _items.length;

  @override
  set length(int newLength) => throw UnsupportedError('HomeFeedResult is unmodifiable');

  @override
  HomeFeedItem operator [](int index) => _items[index];

  @override
  void operator []=(int index, HomeFeedItem value) =>
      throw UnsupportedError('HomeFeedResult is unmodifiable');
}

class HomeFeed {
  static const _cacheTTL = Duration(hours: 12);

  static DateTime? parseDateStrict(dynamic val) {
    if (val == null) return null;
    if (val is DateTime) return val;
    if (val is! String) return null;
    final s = val.trim();
    if (s.isEmpty) return null;

    final iso = DateTime.tryParse(s);
    if (iso != null) return iso;

    final match = RegExp(r'^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})$').firstMatch(s);
    if (match != null) {
      final day = int.tryParse(match.group(1)!);
      final month = int.tryParse(match.group(2)!);
      final year = int.tryParse(match.group(3)!);
      if (day != null &&
          month != null &&
          year != null &&
          year >= 1970 &&
          year <= 2100 &&
          month >= 1 &&
          month <= 12 &&
          day >= 1 &&
          day <= 31) {
        try {
          final dt = DateTime.utc(year, month, day);
          if (dt.day == day && dt.month == month && dt.year == year) {
            return dt;
          }
        } catch (_) {}
      }
    }
    return null;
  }

  static bool isNoticeActive(Map row, DateTime now) {
    final publishAtVal = row['publish_at'];
    if (publishAtVal != null) {
      final dt = parseDateStrict(publishAtVal)?.toUtc();
      if (dt != null && dt.isAfter(now)) return false;
    }
    final expiresAtVal = row['expires_at'];
    if (expiresAtVal != null) {
      final dt = parseDateStrict(expiresAtVal)?.toUtc();
      if (dt != null && dt.isBefore(now)) return false;
    }
    return true;
  }

  static bool isRecentActivity(DateTime? createdAt, DateTime now,
      {Duration window = const Duration(days: 7)}) {
    if (createdAt == null) return false;
    final diff = now.difference(createdAt);
    if (diff.isNegative && diff.abs() > const Duration(minutes: 10)) {
      return false;
    }
    return !diff.isNegative && diff <= window;
  }

  static HomeFeedItem createAppUpdateItem() {
    final note = AppVersion.currentReleaseNotes.isNotEmpty
        ? AppVersion.currentReleaseNotes.first
        : 'Confira as novidades da versão ${AppVersion.current}.';
    return HomeFeedItem(
      id: 'app_update:${AppVersion.current}',
      title: 'Novidades da Versão ${AppVersion.current}',
      body: note,
      kind: HomeFeedKind.update,
      createdAt: parseDateStrict(AppVersion.releaseDate),
    );
  }

  static List<HomeFeedItem> curateHighlights({
    required List<HomeFeedItem> items,
    DateTime? now,
    Duration recentWindow = const Duration(days: 7),
    int maxItems = 5,
    bool includeAppUpdate = true,
  }) {
    if (items.isEmpty && (!includeAppUpdate || AppVersion.currentReleaseNotes.isEmpty)) {
      return const [];
    }

    final effectiveNow = now ?? DateTime.now();
    final notices = <HomeFeedItem>[];
    final recentActivities = <HomeFeedItem>[];
    final updates = <HomeFeedItem>[];

    final seenIds = <String>{};

    for (final item in items) {
      if (!seenIds.add(item.id)) continue;

      if (item.expiresAt != null && item.expiresAt!.toUtc().isBefore(effectiveNow.toUtc())) {
        continue;
      }

      switch (item.kind) {
        case HomeFeedKind.notice:
          notices.add(item);
          break;
        case HomeFeedKind.material:
          if (isRecentActivity(item.createdAt, effectiveNow, window: recentWindow)) {
            recentActivities.add(item);
          }
          break;
        case HomeFeedKind.update:
          updates.add(item);
          break;
      }
    }

    if (includeAppUpdate && updates.isEmpty && AppVersion.currentReleaseNotes.isNotEmpty) {
      final updateItem = createAppUpdateItem();
      if (seenIds.add(updateItem.id)) {
        updates.add(updateItem);
      }
    }

    notices.sort((a, b) {
      if (a.isPinned != b.isPinned) {
        return a.isPinned ? -1 : 1;
      }
      final dateA = a.createdAt ?? DateTime(1970);
      final dateB = b.createdAt ?? DateTime(1970);
      return dateB.compareTo(dateA);
    });

    recentActivities.sort((a, b) {
      final dateA = a.createdAt ?? DateTime(1970);
      final dateB = b.createdAt ?? DateTime(1970);
      return dateB.compareTo(dateA);
    });

    final curated = <HomeFeedItem>[];
    for (final item in [...notices, ...recentActivities, ...updates]) {
      curated.add(item);
      if (curated.length >= maxItems) break;
    }

    return curated;
  }

  static Future<List<HomeFeedItem>> load(
    List<String> roomIds, {
    HomeFeedRequest? request,
    ClassroomNoticesLoader? noticeLoader,
    DateTime? now,
  }) async {
    if (roomIds.isEmpty) return HomeFeedResult(items: const []);

    final effectiveNowUtc = (now ?? DateTime.now()).toUtc();

    if (request != null) {
      List<HomeFeedItem> noticePages = const [];
      bool noticesUnavailable = false;
      Object? noticeError;
      try {
        final pages = await Future.wait([
          for (final roomId in roomIds.toSet())
            _readSource(request, roomId, HomeFeedKind.notice, effectiveNow: effectiveNowUtc),
        ]);
        noticePages = pages.expand((p) => p).toList();
      } catch (e) {
        noticesUnavailable = true;
        noticeError = e;
      }

      List<HomeFeedItem> materialPages = const [];
      bool activitiesUnavailable = false;
      Object? materialError;
      try {
        final pages = await Future.wait([
          for (final roomId in roomIds.toSet())
            _readSource(request, roomId, HomeFeedKind.material, effectiveNow: effectiveNowUtc),
        ]);
        materialPages = pages.expand((p) => p).toList();
      } catch (e) {
        activitiesUnavailable = true;
        materialError = e;
      }

      if (noticesUnavailable && activitiesUnavailable) {
        if (materialError != null) throw materialError;
        if (noticeError != null) throw noticeError;
      }

      final items = [
        ...noticePages,
        ...materialPages,
      ];
      final seenIds = <String>{};
      final deduped = items.where((item) => seenIds.add(item.id)).toList();
      deduped.sort((a, b) => (b.createdAt ?? DateTime(1970))
          .compareTo(a.createdAt ?? DateTime(1970)));

      return HomeFeedResult(
        items: deduped,
        noticesUnavailable: noticesUnavailable,
        activitiesUnavailable: activitiesUnavailable,
      );
    }

    if (AppAuth.isSignedIn || AppAuth.currentToken != null || AppBackend.initialized) {
      final validRoomIds = roomIds
          .where((id) => id == id.trim() && AcademicActivitiesCatalog.isValidUuid(id))
          .toSet();

      if (validRoomIds.isEmpty) return HomeFeedResult(items: const []);

      final notices = <HomeFeedItem>[];
      bool noticesUnavailable = false;

      for (final roomId in validRoomIds) {
        try {
          final rows = noticeLoader != null
              ? await noticeLoader(roomId)
              : await ClassroomNotices.load(roomId);
          for (final row in rows) {
            if (row['room_id'] != roomId || row['status'] != 'published') continue;
            if (!isNoticeActive(row, effectiveNowUtc)) continue;
            notices.add(HomeFeedItem(
              id: 'notice:${row['id']}',
              title: (row['title'] ?? '').toString(),
              body: (row['body'] ?? '').toString(),
              kind: HomeFeedKind.notice,
              roomId: roomId,
              createdAt: parseDateStrict(row['publish_at'] ?? row['created_at']),
              expiresAt: parseDateStrict(row['expires_at']),
              isPinned: row['pinned'] == true,
            ));
          }
        } catch (_) {
          noticesUnavailable = true;
        }
      }

      bool activitiesUnavailable = false;
      List<HomeFeedItem> activityItems = [];
      bool isFromCache = false;

      try {
        final pages = await Future.wait([
          for (final roomId in validRoomIds)
            _fetchRoomActivities(roomId),
        ]);

        activityItems = pages.expand((page) => page).toList();
        await _writeCache(activityItems, validRoomIds);
      } on AuthOfflineFailure {
        activitiesUnavailable = true;
        final cached = await _readCache(validRoomIds);
        if (cached != null && cached.isNotEmpty) {
          activityItems = cached;
          isFromCache = true;
        }
      } catch (_) {
        activitiesUnavailable = true;
        final cached = await _readCache(validRoomIds);
        if (cached != null && cached.isNotEmpty) {
          activityItems = cached;
          isFromCache = true;
        } else if (AppAuth.isSignedIn || AppAuth.currentToken != null || AppBackend.initialized) {
          final fallback = await _localQuimicaFallback(roomIds);
          if (fallback.isNotEmpty) {
            activityItems = fallback;
          }
        }
      }

      final combined = [...notices, ...activityItems];
      final seenIds = <String>{};
      final deduped = combined.where((item) => seenIds.add(item.id)).toList();

      return HomeFeedResult(
        items: deduped,
        noticesUnavailable: noticesUnavailable,
        activitiesUnavailable: activitiesUnavailable,
        isFromCache: isFromCache,
      );
    }

    return HomeFeedResult(items: await _localQuimicaFallback(roomIds));
  }

  static String? _resolveValidatedAccountId() {
    final studentId = AppAuth.currentAccount?['student_id']?.toString().trim();
    if (studentId != null && studentId.isNotEmpty) return studentId;
    final id = AppAuth.currentAccount?['id']?.toString().trim();
    if (id != null && id.isNotEmpty) return id;
    final currentId = AppAuth.currentId?.trim();
    if (currentId != null && currentId.isNotEmpty) return currentId;
    return null;
  }

  static String? _resolveCacheKey(Set<String> roomIds) {
    final accountId = _resolveValidatedAccountId();
    if (accountId == null) return null;
    if (roomIds.isEmpty) return null;
    final sorted = roomIds.toList()..sort();
    return 'educonnect_home_feed_${accountId}_${sorted.join("_")}';
  }

  static Future<List<HomeFeedItem>?> _readCache(Set<String> roomIds) async {
    final key = _resolveCacheKey(roomIds);
    if (key == null) return null;

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw == null) return null;

      final data = jsonDecode(raw) as List<dynamic>;
      final now = DateTime.now().toUtc();

      final items = <HomeFeedItem>[];
      for (final entry in data) {
        if (entry is! Map) continue;
        final map = Map<String, dynamic>.from(entry);
        final fetched = DateTime.tryParse(map['fetched_at'] as String? ?? '');
        if (fetched == null || now.difference(fetched.toUtc()) > _cacheTTL) continue;

        final roomId = map['room_id'] as String?;
        if (roomId != null && !roomIds.contains(roomId)) continue;

        final kindStr = map['kind'] as String?;
        final kind = HomeFeedKind.values.firstWhere(
          (k) => k.name == kindStr,
          orElse: () => HomeFeedKind.material,
        );
        if (kind != HomeFeedKind.material) continue;

        items.add(HomeFeedItem(
          id: map['id'] as String,
          title: map['title'] as String,
          body: map['body'] as String,
          kind: kind,
          roomId: roomId,
          subjectId: map['subject_id'] as String?,
          createdAt: DateTime.tryParse(map['created_at'] as String? ?? ''),
          isPinned: map['is_pinned'] == true,
        ));
      }

      return items.isEmpty ? null : items;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _writeCache(List<HomeFeedItem> items, Set<String> roomIds) async {
    final key = _resolveCacheKey(roomIds);
    if (key == null) return;

    try {
      final now = DateTime.now().toUtc().toIso8601String();
      final validItems = items.where((i) =>
          i.kind == HomeFeedKind.material &&
          (i.roomId == null || roomIds.contains(i.roomId)));
      final data = validItems.map((item) => {
        'id': item.id,
        'title': item.title,
        'body': item.body,
        'kind': item.kind.name,
        'room_id': item.roomId,
        'subject_id': item.subjectId,
        'created_at': item.createdAt?.toIso8601String(),
        'is_pinned': item.isPinned,
        'fetched_at': now,
      }).toList();

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, jsonEncode(data));
    } catch (_) {}
  }

  @visibleForTesting
  static Future<List<HomeFeedItem>?> readCacheForTesting(Set<String> roomIds) =>
      _readCache(roomIds);

  @visibleForTesting
  static Future<void> writeCacheForTesting(
          List<HomeFeedItem> items, Set<String> roomIds) =>
      _writeCache(items, roomIds);

  static Future<List<HomeFeedItem>> _localQuimicaFallback(List<String> roomIds) async {
    final hasQuimica = roomIds.any((r) =>
        r.trim().toLowerCase() == AcademicActivitiesCatalog.defaultRoomId);

    if (!hasQuimica) return const [];

    final localEntries = QuimicaMaterialsCatalog.catalog.entries;
    final local = <HomeFeedItem>[];
    for (final entry in localEntries) {
      final subjectId =
          AcademicActivitiesCatalog.resolveSubjectId(disciplina: entry.key);
      for (final m in entry.value) {
        local.add(HomeFeedItem(
          id: 'material:${m.id}',
          title: m.title,
          body: 'Postado em ${m.uploadDate}',
          kind: HomeFeedKind.material,
          roomId: AcademicActivitiesCatalog.defaultRoomId,
          subjectId: subjectId,
          createdAt: parseDateStrict(m.uploadDate),
        ));
      }
    }
    if (local.isNotEmpty) {
      await _writeCache(local, {AcademicActivitiesCatalog.defaultRoomId});
      return local;
    }

    return const [];
  }

  static Future<List<HomeFeedItem>> _readSource(
      HomeFeedRequest read, String roomId, HomeFeedKind kind,
      {DateTime? effectiveNow}) async {
    final source = kind == HomeFeedKind.notice ? 'notices' : 'materials';
    final result = await read('list_$source', {
      'room_id': roomId,
      'limit': 8,
      'cursor': null,
      'include_archived': false,
    });

    final dynamic rows = kind == HomeFeedKind.notice
        ? result['notices']
        : (result['materials'] ?? result['atividades'] ?? result['items']);
    if (rows is! List) throw const FormatException('Resposta de materiais inválida');

    if (kind == HomeFeedKind.notice) {
      final nowUtc = effectiveNow ?? DateTime.now().toUtc();
      return [
        for (final row in rows)
          if (row is Map &&
              row['room_id'] == roomId &&
              row['status'] == 'published' &&
              row['id'] is String &&
              row['title'] is String &&
              (row['title'] as String).trim().isNotEmpty &&
              isNoticeActive(row, nowUtc))
            HomeFeedItem(
              id: '$source:${row['id']}',
              title: row['title'] as String,
              body: (row['body'] ?? row['description'] ?? row['text'] ?? '').toString(),
              kind: kind,
              roomId: roomId,
              subjectId: row['subject_id'] is String &&
                      (row['subject_id'] as String).trim().isNotEmpty
                  ? row['subject_id'] as String
                  : null,
              createdAt: parseDateStrict(row['publish_at'] ?? row['created_at']),
              expiresAt: parseDateStrict(row['expires_at']),
            ),
      ].take(8).toList();
    }

    final items = <HomeFeedItem>[];
    for (final r in rows) {
      if (r is! Map) continue;
      final row = Map<String, dynamic>.from(r);
      if (!AcademicActivitiesCatalog.matchesRoom(row, roomId)) continue;
      final item = AcademicActivitiesCatalog.fromRow(
        row,
        defaultRoomId: roomId,
      );
      if (item != null) items.add(item);
    }
    return items.take(8).toList();
  }

  static Future<List<HomeFeedItem>> _fetchRoomActivities(String roomId) async {
    final result = await AppAuth.authenticatedRequest(
      'list_activities',
      {
        'room_id': roomId,
        'limit': 8,
      },
      function: 'educonnect-activities',
    );

    final dynamic rows =
        result['atividades'] ?? result['materials'] ?? result['items'];
    if (rows is! List) {
      throw const FormatException('Resposta de atividades inválida');
    }

    final items = <HomeFeedItem>[];
    final seenIds = <String>{};
    for (final r in rows) {
      if (r is! Map) continue;
      final row = Map<String, dynamic>.from(r);
      if (!AcademicActivitiesCatalog.matchesRoom(row, roomId)) continue;
      final item = AcademicActivitiesCatalog.fromRow(
        row,
        defaultRoomId: roomId,
      );
      if (item != null && seenIds.add(item.id)) {
        items.add(item);
      }
    }
    return items;
  }
}

