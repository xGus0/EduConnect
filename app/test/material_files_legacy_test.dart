import 'dart:convert';
import 'dart:typed_data';

import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/services/material_files.dart';
import 'package:educonnect/services/supabase_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const roomId = 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c';
  const subjectId = 'bf9dc0d3-b014-4641-ae0e-56b7491fd038';
  const materialId = 'c1234567-89ab-cdef-0123-456789abcdef';
  const testAccount = 'student-test-account';
  const testToken = 'opaque-appauth-session-token';

  setUp(() {
    AppAuth.setSessionForTesting(
      token: testToken,
      account: {
        'id': testAccount,
        'role': 'student',
        'name': 'Aluno Teste',
      },
    );
  });

  tearDown(() {
    AppAuth.httpClient = null;
    MaterialFiles.httpClient = null;
  });

  group('MaterialFileRef recognition and privacy policy', () {
    test('atividades bucket with valid storagePath is recognized as private/authenticated', () {
      const ref = MaterialFileRef(
        materialId: materialId,
        roomId: roomId,
        subjectId: subjectId,
        storageBucket: 'atividades',
        storagePath: '$roomId/$subjectId/aula_01.pdf',
        mimeType: 'application/pdf',
      );
      expect(ref.isPrivate, isTrue);
    });

    test('materiais bucket with valid storagePath is recognized as private/authenticated', () {
      const ref = MaterialFileRef(
        materialId: materialId,
        roomId: roomId,
        subjectId: subjectId,
        storageBucket: 'materiais',
        storagePath: '$roomId/upload-123/original.pdf',
        mimeType: 'application/pdf',
      );
      expect(ref.isPrivate, isTrue);
    });

    test('unknown storageBucket is rejected (not private)', () {
      const ref = MaterialFileRef(
        materialId: materialId,
        roomId: roomId,
        subjectId: subjectId,
        storageBucket: 'desconhecido',
        storagePath: '$roomId/$subjectId/arquivo.pdf',
      );
      expect(ref.isPrivate, isFalse);
    });

    test('null or empty storagePath is rejected even with valid bucket', () {
      const refNull = MaterialFileRef(
        materialId: materialId,
        roomId: roomId,
        subjectId: subjectId,
        storageBucket: 'atividades',
        storagePath: null,
      );
      expect(refNull.isPrivate, isFalse);

      const refEmpty = MaterialFileRef(
        materialId: materialId,
        roomId: roomId,
        subjectId: subjectId,
        storageBucket: 'atividades',
        storagePath: '',
      );
      expect(refEmpty.isPrivate, isFalse);

      const refMateriaisNull = MaterialFileRef(
        materialId: materialId,
        roomId: roomId,
        subjectId: subjectId,
        storageBucket: 'materiais',
        storagePath: null,
      );
      expect(refMateriaisNull.isPrivate, isFalse);
    });
  });

  group('MaterialFiles.externalUri authenticated regression', () {
    test('legacy material in atividades calls material_file_url authenticated and ignores legacyUrl', () async {
      final sentRequests = <Map<String, dynamic>>[];
      const signedUrl = '${SupabaseConfig.url}/storage/v1/object/sign/atividades/$roomId/$subjectId/aula.pdf?token=sign-xyz';

      AppAuth.httpClient = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/functions/v1/educonnect-academic');
        expect(request.headers['authorization'], 'Bearer $testToken');
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        sentRequests.add(payload);

        if (payload['action'] == 'material_file_url') {
          return http.Response(
            jsonEncode({
              'url': signedUrl,
              'expires_at': DateTime.now().add(const Duration(minutes: 5)).toIso8601String(),
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'error': 'unexpected'}), 400);
      });

      const ref = MaterialFileRef(
        materialId: materialId,
        roomId: roomId,
        subjectId: subjectId,
        storageBucket: 'atividades',
        storagePath: '$roomId/$subjectId/aula.pdf',
        legacyUrl: 'https://leak-forbidden.example.com/anonymous.pdf',
        mimeType: 'application/pdf',
      );

      final uri = await MaterialFiles.externalUri(ref);
      expect(uri.toString(), signedUrl);
      expect(sentRequests, hasLength(1));
      expect(sentRequests.first['action'], 'material_file_url');
      expect(sentRequests.first['room_id'], roomId);
      expect(sentRequests.first['material_id'], materialId);
    });

    test('unknown storageBucket is denied and does not use legacyUrl nor RPC', () async {
      var rpcCalled = false;
      AppAuth.httpClient = MockClient((request) async {
        rpcCalled = true;
        return http.Response('{}', 200);
      });

      const ref = MaterialFileRef(
        materialId: materialId,
        roomId: roomId,
        subjectId: subjectId,
        storageBucket: 'desconhecido',
        storagePath: '$roomId/$subjectId/aula.pdf',
        legacyUrl: '${SupabaseConfig.url}/storage/v1/object/public/desconhecido/aula.pdf',
      );

      expect(
        () => MaterialFiles.externalUri(ref),
        throwsA(isA<MaterialFileException>()),
      );
      expect(rpcCalled, isFalse);
    });

    test('null storagePath with storageBucket is denied', () async {
      var rpcCalled = false;
      AppAuth.httpClient = MockClient((request) async {
        rpcCalled = true;
        return http.Response('{}', 200);
      });

      const ref = MaterialFileRef(
        materialId: materialId,
        roomId: roomId,
        subjectId: subjectId,
        storageBucket: 'atividades',
        storagePath: null,
      );

      expect(
        () => MaterialFiles.externalUri(ref),
        throwsA(isA<MaterialFileException>()),
      );
      expect(rpcCalled, isFalse);
    });
  });

  group('MaterialFiles.load authenticated regression', () {
    test('legacy material loads via material_file_url and client seam without anonymous fallback', () async {
      const signedUrl = '${SupabaseConfig.url}/storage/v1/object/sign/atividades/$roomId/$subjectId/aula.pdf?token=sign-xyz';
      final validPdfBytes = Uint8List.fromList(utf8.encode('%PDF-1.4 test document content'));

      AppAuth.httpClient = MockClient((request) async {
        if (request.method == 'POST' && request.url.path == '/functions/v1/educonnect-academic') {
          expect(request.headers['authorization'], 'Bearer $testToken');
          final payload = jsonDecode(request.body) as Map<String, dynamic>;
          if (payload['action'] == 'material_file_url') {
            return http.Response(
              jsonEncode({
                'url': signedUrl,
                'expires_at': DateTime.now().add(const Duration(minutes: 5)).toIso8601String(),
              }),
              200,
            );
          }
        }
        return http.Response('Not Found', 404);
      });

      MaterialFiles.httpClient = MockClient((request) async {
        if (request.method == 'GET' && request.url.toString() == signedUrl) {
          return http.Response.bytes(validPdfBytes, 200, headers: {'content-type': 'application/pdf'});
        }
        return http.Response('Forbidden', 403);
      });

      const ref = MaterialFileRef(
        materialId: materialId,
        roomId: roomId,
        subjectId: subjectId,
        accountId: testAccount,
        storageBucket: 'atividades',
        storagePath: '$roomId/$subjectId/aula.pdf',
        fileName: 'aula.pdf',
        mimeType: 'application/pdf',
      );

      final loaded = await MaterialFiles.load(ref);
      expect(loaded.bytes, validPdfBytes);
      expect(loaded.mimeType, 'application/pdf');
      expect(loaded.fileName, 'aula.pdf');
    });

    test('unknown storageBucket fails to load and does not fetch storage', () async {
      var storageFetched = false;
      MaterialFiles.httpClient = MockClient((request) async {
        storageFetched = true;
        return http.Response('content', 200);
      });

      const ref = MaterialFileRef(
        materialId: materialId,
        roomId: roomId,
        subjectId: subjectId,
        accountId: testAccount,
        storageBucket: 'untrusted_bucket',
        storagePath: '$roomId/$subjectId/aula.pdf',
        fileName: 'aula.pdf',
        mimeType: 'application/pdf',
      );

      expect(
        () => MaterialFiles.load(ref),
        throwsA(isA<MaterialFileException>()),
      );
      expect(storageFetched, isFalse);
    });
  });
}
