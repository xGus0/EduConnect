import 'dart:convert';
import 'package:educonnect/services/student_registration.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('StudentRegistrationService - Client boundary validation', () {
    final service = StudentRegistrationService(
      baseUrl: 'https://test.supabase.co',
      apiKey: 'test-key',
    );

    test('rejects empty or whitespace full name before network', () async {
      expect(
        () => service.register(
          fullName: '   ',
          username: 'alex_fixture_aluno',
          institutionalId: '20241234',
          email: 'alex_fixture@example.com',
          password: 'senhaForte1234!',
        ),
        throwsA(isA<StudentRegistrationException>().having(
          (e) => e.message,
          'message',
          contains('Informe seu nome completo'),
        )),
      );
    });

    test('rejects full name exceeding 160 characters', () async {
      final longName = 'A' * 161;
      expect(
        () => service.register(
          fullName: longName,
          username: 'alex_fixture_aluno',
          institutionalId: '20241234',
          email: 'alex_fixture@example.com',
          password: 'senhaForte1234!',
        ),
        throwsA(isA<StudentRegistrationException>().having(
          (e) => e.message,
          'message',
          contains('160'),
        )),
      );
    });

    test('rejects invalid usernames (starts with number, < 3 chars, special chars)', () async {
      for (final invalidUser in ['ab', '1user', 'user-dash', 'user@at', '']) {
        expect(
          () => service.register(
            fullName: 'Alex Ribeiro',
            username: invalidUser,
            institutionalId: '20241234',
            email: 'alex_fixture@example.com',
            password: 'senhaForte1234!',
          ),
          throwsA(isA<StudentRegistrationException>().having(
            (e) => e.message,
            'message',
            contains('Nome de usuário'),
          )),
        );
      }
    });

    test('rejects empty institutional id', () async {
      expect(
        () => service.register(
          fullName: 'Alex Ribeiro',
          username: 'alex_fixture_aluno',
          institutionalId: '   ',
          email: 'alex_fixture@example.com',
          password: 'senhaForte1234!',
        ),
        throwsA(isA<StudentRegistrationException>().having(
          (e) => e.message,
          'message',
          contains('matrícula institucional'),
        )),
      );
    });

    test('rejects invalid email formats', () async {
      for (final badEmail in ['notanemail', 'test@', '@domain.com', 'test @domain.com', '']) {
        expect(
          () => service.register(
            fullName: 'Alex Ribeiro',
            username: 'alex_fixture_aluno',
            institutionalId: '20241234',
            email: badEmail,
            password: 'senhaForte1234!',
          ),
          throwsA(isA<StudentRegistrationException>().having(
            (e) => e.message,
            'message',
            contains('e-mail válido'),
          )),
        );
      }
    });

    test('rejects password shorter than 12 characters', () async {
      expect(
        () => service.register(
          fullName: 'Alex Ribeiro',
          username: 'alex_fixture_aluno',
          institutionalId: '20241234',
          email: 'alex_fixture@example.com',
          password: 'curta123',
        ),
        throwsA(isA<StudentRegistrationException>().having(
          (e) => e.message,
          'message',
          contains('mínimo 12 caracteres'),
        )),
      );
    });

    test('rejects password exceeding 72 UTF-8 bytes', () async {
      // 25 emojis of 4 bytes each = 100 bytes (> 72 bytes)
      final longPassword = '🔒' * 20; // 80 bytes UTF-8
      expect(
        () => service.register(
          fullName: 'Alex Ribeiro',
          username: 'alex_fixture_aluno',
          institutionalId: '20241234',
          email: 'alex_fixture@example.com',
          password: longPassword,
        ),
        throwsA(isA<StudentRegistrationException>().having(
          (e) => e.message,
          'message',
          contains('72 bytes'),
        )),
      );
    });
  });

  group('StudentRegistrationService - HTTP transport and backend contract', () {
    const baseUrl = 'https://mock.supabase.co';
    const apiKey = 'test-anon-key';

    test('sends exact canonical payload and handles ok:true, pending:true', () async {
      http.BaseRequest? capturedRequest;
      final mockClient = MockClient((request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode({'ok': true, 'pending': true}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = StudentRegistrationService(
        baseUrl: baseUrl,
        apiKey: apiKey,
        httpClient: mockClient,
      );

      final result = await service.register(
        fullName: 'Alex Silva',
        username: 'alex_fixture.quimica',
        institutionalId: '20242Q001',
        email: 'alex_fixture.quimica@example.com',
        password: 'senhaSegura123!',
      );

      expect(result.ok, isTrue);
      expect(result.pending, isTrue);

      expect(capturedRequest, isA<http.Request>());
      final httpRequest = capturedRequest! as http.Request;
      expect(
        httpRequest.url.toString(),
        'https://mock.supabase.co/functions/v1/educonnect-staff',
      );
      expect(httpRequest.headers['apikey'], apiKey);
      expect(httpRequest.headers['content-type'], contains('application/json'));

      final body = jsonDecode(httpRequest.body) as Map<String, dynamic>;
      expect(body['action'], 'register');
      expect(body['full_name'], 'Alex Silva');
      expect(body['username'], 'alex_fixture.quimica');
      expect(body['institutional_id'], '20242Q001');
      expect(body['email'], 'alex_fixture.quimica@example.com');
      expect(body['password'], 'senhaSegura123!');
    });

    test('protocol error: empty JSON {} does NOT turn into success', () async {
      final mockClient = MockClient((request) async {
        return http.Response('{}', 200, headers: {'content-type': 'application/json'});
      });

      final service = StudentRegistrationService(
        baseUrl: baseUrl,
        apiKey: apiKey,
        httpClient: mockClient,
      );

      expect(
        () => service.register(
          fullName: 'Alex Silva',
          username: 'alex_fixture.quimica',
          institutionalId: '20242Q001',
          email: 'alex_fixture.quimica@example.com',
          password: 'senhaSegura123!',
        ),
        throwsA(isA<StudentRegistrationException>().having(
          (e) => e.message,
          'message',
          contains('Resposta inválida do servidor'),
        )),
      );
    });

    test('protocol error: ok: false does NOT turn into success', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({'ok': false}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = StudentRegistrationService(
        baseUrl: baseUrl,
        apiKey: apiKey,
        httpClient: mockClient,
      );

      expect(
        () => service.register(
          fullName: 'Alex Silva',
          username: 'alex_fixture.quimica',
          institutionalId: '20242Q001',
          email: 'alex_fixture.quimica@example.com',
          password: 'senhaSegura123!',
        ),
        throwsA(isA<StudentRegistrationException>()),
      );
    });

    test('handles 429 rate limit error honestly', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({'error': 'Limite de tentativas excedido. Tente novamente mais tarde.'}),
          429,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = StudentRegistrationService(
        baseUrl: baseUrl,
        apiKey: apiKey,
        httpClient: mockClient,
      );

      expect(
        () => service.register(
          fullName: 'Alex Silva',
          username: 'alex_fixture.quimica',
          institutionalId: '20242Q001',
          email: 'alex_fixture.quimica@example.com',
          password: 'senhaSegura123!',
        ),
        throwsA(isA<StudentRegistrationException>().having(
          (e) => e.message,
          'message',
          contains('Limite de tentativas excedido'),
        )),
      );
    });

    test('handles 400 bad request with server error message', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({'error': 'Dados de cadastro inválidos.'}),
          400,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = StudentRegistrationService(
        baseUrl: baseUrl,
        apiKey: apiKey,
        httpClient: mockClient,
      );

      expect(
        () => service.register(
          fullName: 'Alex Silva',
          username: 'alex_fixture.quimica',
          institutionalId: '20242Q001',
          email: 'alex_fixture.quimica@example.com',
          password: 'senhaSegura123!',
        ),
        throwsA(isA<StudentRegistrationException>().having(
          (e) => e.message,
          'message',
          'Dados de cadastro inválidos.',
        )),
      );
    });
  });
}
