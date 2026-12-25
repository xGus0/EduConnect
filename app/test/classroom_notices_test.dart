import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/services/classroom_notices.dart';

void main() {
  test('scheduled and expired notices are not visible', () async {
    final rows = await ClassroomNotices.load('room-a', request: (_, __) async => {
      'notices': [
        {'id':'future', 'room_id':'room-a', 'title':'Futuro', 'body':'Texto', 'status':'published', 'publish_at':'2999-01-01T00:00:00Z'},
        {'id':'expired', 'room_id':'room-a', 'title':'Antigo', 'body':'Texto', 'status':'published', 'expires_at':'2000-01-01T00:00:00Z'},
      ], 'next_cursor':null, 'total_count':2, 'capabilities':{'can_read':true}});
    expect(rows, isEmpty);
  });
  test('confirmed empty is distinct from malformed or unavailable response', () async {
    expect(await ClassroomNotices.load('room-a', request: (_, __) async => {'notices': [], 'next_cursor': null, 'total_count': 0, 'capabilities': {'can_read': true}}), isEmpty);
    await expectLater(ClassroomNotices.load('room-a', request: (_, __) async => {}), throwsA(isA<NoticesUnavailable>()));
  });
  test('follows cursor without mixing pages or silently truncating', () async {
    var calls = 0;
    final rows = await ClassroomNotices.load('room-a', request: (_, payload) async {
      calls++;
      return {'notices': [{'id':'$calls', 'room_id':'room-a', 'title':'Aviso', 'body':'Texto', 'status':'published'}], 'next_cursor': calls == 1 ? 'next' : null, 'total_count': 2, 'capabilities': {'can_read': true}};
    });
    expect(calls, 2);
    expect(rows, hasLength(2));
  });
  test('loads only published notices of exact room through academic contract', () async {
    final rows = await ClassroomNotices.load('room-a', request: (action, payload) async {
      expect(action, 'list_notices');
      expect(payload, {'room_id': 'room-a', 'limit': 50, 'cursor': null, 'include_archived': false});
      return {'notices': [
        {'id':'a', 'room_id':'room-a', 'title':'Comunicado', 'body':'Texto', 'status':'published'},
        {'id':'b', 'room_id':'room-b', 'title':'Outra turma', 'body':'Texto', 'status':'published'},
        {'id':'c', 'room_id':'room-a', 'title':'Rascunho', 'body':'Texto', 'status':'draft'},
      ], 'next_cursor': null, 'total_count': 3, 'capabilities': {'can_read': true}};
    });
    expect(rows.map((e) => e['id']), ['a']);
  });
  test('requires classroom ID before any network request', () async {
    var called = false;
    await expectLater(ClassroomNotices.load('', request: (_, __) async {called = true; return {}; }), throwsArgumentError);
    expect(called, false);
  });
}
