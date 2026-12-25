import 'dart:convert';
import 'dart:io';

import 'package:educonnect/models/subject.dart';
import 'package:educonnect/screens/subject_detail_screen.dart';
import 'package:educonnect/services/app_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _roomId = 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c';
const _subjectId = '550e8400-e29b-41d4-a716-446655440000';

void main() {
  setUp(() {
    AppAuth.setSessionForTesting(token: 'test-token', account: {
      'id': '90000100000001',
      'username': 'alex_fixture',
      'role': 'student',
      'is_developer': true,
    });
  });
  tearDown(() {
    AppAuth.httpClient = null;
    AppAuth.resetForTesting();
  });

  final testMaterials = [
    const SubjectMaterial(
      id: 'mat-test-1',
      title: 'Apostila 01 - Química Geral',
      kind: MaterialKind.pdf,
      uploadDate: '01/10/2026',
      fileSize: '2.4 MB',
    ),
  ];

  Future<void> openSubject(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: SubjectDetailScreen(
        roomId: _roomId,
        subjectId: _subjectId,
        subject: const Subject(
          id: _subjectId,
          name: 'Química Geral',
          teacherName: 'Prof. Teste',
          progress: 0.5,
          color: Colors.blue,
          icon: Icons.science,
          roomCode: _roomId,
        ),
        materials: testMaterials,
        scheduleItems: const [],
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('server capability grants add and move material actions', (tester) async {
    var requests = 0;
    AppAuth.httpClient = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/functions/v1/educonnect-academic');
      expect(request.headers['authorization'], 'Bearer test-token');
      final payload = jsonDecode(request.body) as Map<String, dynamic>;
      expect(payload['action'], 'list_materials');
      expect(payload['room_id'], _roomId);
      expect(payload['subject_id'], _subjectId);
      requests++;
      return http.Response(
        jsonEncode({
          'capabilities': {
            'can_read': true,
            'can_admin': false,
            'can_upload_documents': true,
            'can_publish_events': true,
            'can_publish_notices': true,
            'room_role': 'teacher',
            'allowed_subject_ids': [_subjectId],
          }
        }),
        200,
      );
    });
    await openSubject(tester);
    expect(requests, 1);
    expect(find.byKey(const ValueKey('add-material-button')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('material-menu-mat-test-1')));
    await tester.pumpAndSettle();
    expect(find.text('Mover para outra matéria'), findsOneWidget);
    // Fecha o menu antes de interagir com o resto da tela.
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('add-material-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('add-material-title-field')), findsOneWidget);
    expect(find.byKey(const ValueKey('add-material-submit-button')), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('add-material-title-field')), findsNothing);
  });

  testWidgets('server denial hides actions even for local developer account', (tester) async {
    var requests = 0;
    AppAuth.httpClient = MockClient((request) async {
      final payload = jsonDecode(request.body) as Map<String, dynamic>;
      expect(payload['action'], 'list_materials');
      requests++;
      return http.Response(
        jsonEncode({
          'capabilities': {
            'can_read': true,
            'can_admin': false,
            'can_upload_documents': false,
            'can_publish_events': false,
            'can_publish_notices': false,
            'room_role': 'student',
            'allowed_subject_ids': [],
          }
        }),
        200,
      );
    });
    await openSubject(tester);
    expect(requests, 1);
    expect(find.text('Apostila 01 - Química Geral'), findsOneWidget);
    expect(find.byKey(const ValueKey('add-material-button')), findsNothing);
    expect(find.text('Mover para outra matéria'), findsNothing);
  });

  testWidgets('unavailable capabilities fail closed after mocked request', (tester) async {
    final recordedRequests = <Map<String, dynamic>>[];
    AppAuth.httpClient = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/functions/v1/educonnect-academic');
      expect(request.headers['authorization'], 'Bearer test-token');
      final payload = jsonDecode(request.body) as Map<String, dynamic>;
      recordedRequests.add(payload);
      throw const SocketException('offline test fixture');
    });
    await openSubject(tester);
    expect(recordedRequests.length, 2);
    expect(recordedRequests[0]['action'], 'list_materials');
    expect(recordedRequests[0]['room_id'], _roomId);
    expect(recordedRequests[0]['subject_id'], _subjectId);
    expect(recordedRequests[1]['action'], 'list_events');
    expect(recordedRequests[1]['room_id'], _roomId);
    expect(recordedRequests[1]['subject_id'], _subjectId);

    // Fail-closed das capacidades de materiais
    expect(find.text('Apostila 01 - Química Geral'), findsOneWidget);
    expect(find.byKey(const ValueKey('add-material-button')), findsNothing);
    expect(find.text('Mover para outra matéria'), findsNothing);

    // Fail-closed das capacidades de agenda (nenhuma liberação offline)
    expect(find.byKey(const ValueKey('add-schedule-event-button')), findsNothing);
    expect(find.byKey(const ValueKey('add-first-schedule-event-button')), findsNothing);

    await tester.tap(find.text('Agenda'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('add-schedule-event-button')), findsNothing);
    expect(find.byKey(const ValueKey('add-first-schedule-event-button')), findsNothing);
  });

  testWidgets('missing capability field fails closed', (tester) async {
    final recordedActions = <String>[];
    AppAuth.httpClient = MockClient((request) async {
      final payload = jsonDecode(request.body) as Map<String, dynamic>;
      recordedActions.add(payload['action'] as String);
      return http.Response('{}', 200);
    });
    await openSubject(tester);
    expect(recordedActions, ['list_materials', 'list_events']);
    expect(find.byKey(const ValueKey('add-material-button')), findsNothing);
    expect(find.text('Mover para outra matéria'), findsNothing);

    await tester.tap(find.text('Agenda'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('add-schedule-event-button')), findsNothing);
    expect(find.byKey(const ValueKey('add-first-schedule-event-button')), findsNothing);
  });

  testWidgets('partial capabilities missing calendar fields makes second request for calendar', (tester) async {
    final recordedActions = <String>[];
    AppAuth.httpClient = MockClient((request) async {
      final payload = jsonDecode(request.body) as Map<String, dynamic>;
      final action = payload['action'] as String;
      recordedActions.add(action);
      if (action == 'list_materials') {
        return http.Response(
          jsonEncode({
            'capabilities': {
              'can_upload_documents': true,
            }
          }),
          200,
        );
      } else if (action == 'list_events') {
        return http.Response(
          jsonEncode({
            'events': [],
            'capabilities': {
              'can_read': true,
              'can_admin': false,
              'can_publish_events': true,
              'can_publish_notices': true,
              'room_role': 'teacher',
              'allowed_subject_ids': [_subjectId],
            }
          }),
          200,
        );
      }
      return http.Response('{}', 400);
    });
    await openSubject(tester);
    expect(recordedActions, ['list_materials', 'list_events']);
    expect(find.byKey(const ValueKey('add-material-button')), findsOneWidget);
    await tester.tap(find.text('Agenda'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('add-first-schedule-event-button')), findsOneWidget);
  });
}
