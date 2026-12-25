import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:educonnect/services/home_feed.dart';
import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/services/academic_activities_catalog.dart';

void main() {
  const testToken =
      '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

  setUp(() {
    AppAuth.setSessionForTesting(
      token: testToken,
      account: {'id': 'test-account-id', 'role': 'student', 'name': 'Aluno Teste'},
    );
  });

  tearDown(() {
    AppAuth.httpClient = null;
    AppAuth.setSessionForTesting(token: null, account: null);
  });

  test('production default path calls educonnect-activities with Bearer session token and strict payload', () async {
    http.Request? capturedRequest;
    AppAuth.httpClient = MockClient((request) async {
      capturedRequest = request;
      return http.Response(
        jsonEncode({
          'atividades': [
            {
              'id': 'act-1',
              'subject_id': 'ab0bdcdd-5fd0-4291-b1bf-2b3c6881b661',
              'disciplina': 'LÍNGUA PORTUGUESA II',
              'titulo': 'Atividade Crase',
              'data': '24/10/2026',
              'caminho':
                  '${AcademicActivitiesCatalog.defaultRoomId}/ab0bdcdd-5fd0-4291-b1bf-2b3c6881b661/crase.pdf',
              'created_at': '2026-10-24T12:00:00Z',
            }
          ]
        }),
        200,
      );
    });

    final feed = await HomeFeed.load([AcademicActivitiesCatalog.defaultRoomId]);

    expect(capturedRequest, isNotNull);
    expect(capturedRequest!.url.path, contains('educonnect-activities'));
    expect(capturedRequest!.headers['authorization'], 'Bearer $testToken');
    final body = jsonDecode(capturedRequest!.body) as Map<String, dynamic>;
    expect(body, {
      'action': 'list_activities',
      'room_id': AcademicActivitiesCatalog.defaultRoomId,
      'limit': 8,
    });
    expect(feed, hasLength(1));
    expect(feed.single.title, 'Atividade Crase');
    expect(feed.single.body, 'LÍNGUA PORTUGUESA II • 24/10/2026');
    expect(feed.single.roomId, AcademicActivitiesCatalog.defaultRoomId);
    expect(feed.single.subjectId, 'ab0bdcdd-5fd0-4291-b1bf-2b3c6881b661');
  });

  test('authoritative empty result for default room returns [] without resurrecting local chemistry fallback', () async {
    AppAuth.httpClient = MockClient((request) async {
      return http.Response(jsonEncode({'atividades': []}), 200);
    });

    final feed = await HomeFeed.load([AcademicActivitiesCatalog.defaultRoomId]);
    expect(feed, isEmpty);
  });

  test('401 invalid_session falls back to local chemistry catalog instead of crashing', () async {
    AppAuth.httpClient = MockClient((request) async {
      return http.Response(jsonEncode({'error': 'invalid_session'}), 401);
    });

    final feed = await HomeFeed.load([AcademicActivitiesCatalog.defaultRoomId]);
    expect(feed, isNotEmpty);
    expect(feed.first.roomId, AcademicActivitiesCatalog.defaultRoomId);
  });

  test('403 denied falls back to local chemistry catalog instead of masking as empty', () async {
    AppAuth.httpClient = MockClient((request) async {
      return http.Response(jsonEncode({'error': 'denied'}), 403);
    });

    final feed = await HomeFeed.load([AcademicActivitiesCatalog.defaultRoomId]);
    expect(feed, isNotEmpty);
    expect(feed.first.roomId, AcademicActivitiesCatalog.defaultRoomId);
  });

  test('404 unreleased backend falls back to local chemistry catalog instead of crashing', () async {
    AppAuth.httpClient = MockClient((request) async {
      return http.Response(jsonEncode({'error': 'Function not found'}), 404);
    });

    final feed = await HomeFeed.load([AcademicActivitiesCatalog.defaultRoomId]);
    expect(feed, isNotEmpty);
    expect(feed.first.roomId, AcademicActivitiesCatalog.defaultRoomId);
  });

  test('network socket/client exception returns empty list when offline without cache', () async {
    AppAuth.httpClient = MockClient((request) async {
      throw http.ClientException('Falha de conexão');
    });

    final feed = await HomeFeed.load([AcademicActivitiesCatalog.defaultRoomId]);
    expect(feed, isEmpty);
  });

  test('malformed room id does not call backend and returns empty without fallback', () async {
    var called = false;
    AppAuth.httpClient = MockClient((request) async {
      called = true;
      return http.Response(jsonEncode({'atividades': []}), 200);
    });

    final feed = await HomeFeed.load([
      'malformed-not-a-uuid', '1234',
      ' ${AcademicActivitiesCatalog.defaultRoomId} ',
    ]);
    expect(called, isFalse);
    expect(feed, isEmpty);
  });

  test('offline and unauthenticated fallback works only for exact default room ID', () async {
    AppAuth.setSessionForTesting(token: null, account: null);
    final feed = await HomeFeed.load([AcademicActivitiesCatalog.defaultRoomId]);
    expect(feed, isNotEmpty);
    expect(feed.first.roomId, AcademicActivitiesCatalog.defaultRoomId);

    final otherFeed = await HomeFeed.load(['other-room']);
    expect(otherFeed, isEmpty);
  });
}
