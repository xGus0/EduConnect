import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:educonnect/routes.dart';
import 'package:educonnect/screens/subject_detail_screen.dart';
import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/services/room_catalog.dart';

void main() {
  setUp(() {
    AppAuth.httpClient = null;
    AppAuth.resetForTesting();
  });

  tearDown(() {
    AppAuth.httpClient = null;
    AppAuth.resetForTesting();
  });

  group('RoomCatalog.materials', () {
    test('returns real materials for Biologia II and Físico-Química', () async {
      final bioMaterials = await RoomCatalog.materials('quim-bio-2');
      expect(bioMaterials, hasLength(4));
      expect(bioMaterials.first.url, contains('supabase.co'));

      final fqMaterials = await RoomCatalog.materials('quim-fq-2');
      expect(fqMaterials, hasLength(33));

      final qorgMaterials = await RoomCatalog.materials('quim-qorg-2');
      expect(qorgMaterials, isEmpty);
    });

    test('returns empty list for subject name directly without mock data', () async {
      final materials = await RoomCatalog.materials('Química Geral');
      expect(materials, isEmpty);
    });

    test('handles unaccented or slug names cleanly', () async {
      final materials = await RoomCatalog.materials('quimica-organica');
      expect(materials, isEmpty);
    });

    test('resolves subject by UUID from server rooms', () async {
      const subjectUuid = '550e8400-e29b-41d4-a716-446655440000';
      AppAuth.setSessionForTesting(
        token: 'test-token',
        account: {'id': 'student-1', 'role': 'student', 'name': 'Aluno Teste'},
      );

      AppAuth.httpClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['action'] == 'list_rooms') {
          return http.Response(
            jsonEncode({
              'rooms': [
                {
                  'id': 'room-1',
                  'name': '2 Química',
                  'subjects': [
                    {
                      'id': subjectUuid,
                      'name': 'Físico-Química',
                    }
                  ],
                }
              ]
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'status': 'ok'}), 200);
      });

      final materials = await RoomCatalog.materials(subjectUuid);
      expect(materials, hasLength(33));
    });

    test('handles unknown UUID with fallback to empty list', () async {
      const unknownUuid = '00000000-0000-0000-0000-000000000000';
      final materials = await RoomCatalog.materials(unknownUuid);
      expect(materials, isEmpty);
    });

    test('returns empty list when subjectId is empty or whitespace', () async {
      final empty = await RoomCatalog.materials('');
      final spaces = await RoomCatalog.materials('   ');
      expect(empty, isEmpty);
      expect(spaces, isEmpty);
    });
  });

  group('GoRouter /subject/:subjectId route integration', () {
    testWidgets('navigates to /subject/:subjectId with loadMaterials configured',
        (tester) async {
      AppAuth.setSessionForTesting(
        token: 'valid-test-token',
        account: {'id': 'student-1', 'role': 'student', 'name': 'Aluno'},
      );

      await tester.pumpWidget(MaterialApp.router(
        routerConfig: appRouter,
      ));

      appRouter.go('/subject/quim-qorg-2');
      await tester.pumpAndSettle();

      expect(find.byType(SubjectDetailScreen), findsOneWidget);
      expect(find.text('Nenhum material publicado'), findsOneWidget);
    });
  });
}
