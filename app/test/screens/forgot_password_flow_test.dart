import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:educonnect/screens/forgot_password_screen.dart';
import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/theme/app_theme.dart';
import 'package:educonnect/widgets/edu_button.dart';

void main() {
  group('AppAuth password recovery service', () {
    late MemorySessionVault testVault;

    setUp(() {
      testVault = MemorySessionVault();
      AppAuth.vault = testVault;
      AppAuth.resetForTesting();
      AppAuth.httpClient = null;
    });

    tearDown(() {
      AppAuth.resetForTesting();
      AppAuth.httpClient = null;
    });

    test('requestPasswordRecovery rejects empty identifier', () async {
      expect(
        () => AppAuth.requestPasswordRecovery('   '),
        throwsA(isA<AuthFailure>().having(
          (e) => e.message,
          'message',
          contains('Informe'),
        )),
      );
    });

    test('requestPasswordRecovery sends action and validates accepted=true envelope', () async {
      var called = false;
      AppAuth.httpClient = _MockHttpClient((request) async {
        called = true;
        expect(request.url.path, contains('/functions/v1/educonnect-auth'));
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['action'], 'recovery_request');
        expect(body['identifier'], 'aluno.teste');
        expect(request.headers.containsKey('Authorization'), isFalse);
        return http.Response(jsonEncode({'accepted': true}), 200);
      });

      await AppAuth.requestPasswordRecovery('aluno.teste');
      expect(called, isTrue);
    });

    test('requestPasswordRecovery rejects malformed HTTP 200 {} or accepted=false', () async {
      AppAuth.httpClient = _MockHttpClient((request) async {
        return http.Response(jsonEncode({}), 200);
      });
      await expectLater(
        () => AppAuth.requestPasswordRecovery('aluno.teste'),
        throwsA(isA<AuthFailure>()),
      );

      AppAuth.httpClient = _MockHttpClient((request) async {
        return http.Response(jsonEncode({'accepted': false}), 200);
      });
      await expectLater(
        () => AppAuth.requestPasswordRecovery('aluno.teste'),
        throwsA(isA<AuthFailure>()),
      );
    });

    test('verifyPasswordRecovery rejects invalid code format before network call', () async {
      expect(
        () => AppAuth.verifyPasswordRecovery(identifier: 'aluno.teste', code: '12345'),
        throwsA(isA<AuthFailure>().having((e) => e.message, 'message', contains('6 dígitos'))),
      );
      expect(
        () => AppAuth.verifyPasswordRecovery(identifier: 'aluno.teste', code: 'abcdef'),
        throwsA(isA<AuthFailure>()),
      );
    });

    test('verifyPasswordRecovery sends action and returns reset_token', () async {
      AppAuth.httpClient = _MockHttpClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['action'], 'recovery_verify');
        expect(body['identifier'], 'aluno.teste');
        expect(body['code'], '123456');
        return http.Response(jsonEncode({'reset_token': 'valid-opaque-token-abc'}), 200);
      });

      final token = await AppAuth.verifyPasswordRecovery(
        identifier: 'aluno.teste',
        code: '123456',
      );
      expect(token, 'valid-opaque-token-abc');

      // Check that reset token was NOT saved in persistent vault
      expect(await testVault.read(key: 'educonnect_server_session'), isNull);
      expect(await testVault.read(key: 'reset_token'), isNull);
    });

    test('verifyPasswordRecovery rejects empty/missing reset_token in HTTP 200 response', () async {
      AppAuth.httpClient = _MockHttpClient((request) async {
        return http.Response(jsonEncode({}), 200);
      });
      await expectLater(
        () => AppAuth.verifyPasswordRecovery(identifier: 'aluno.teste', code: '123456'),
        throwsA(isA<AuthFailure>()),
      );

      AppAuth.httpClient = _MockHttpClient((request) async {
        return http.Response(jsonEncode({'reset_token': ''}), 200);
      });
      await expectLater(
        () => AppAuth.verifyPasswordRecovery(identifier: 'aluno.teste', code: '123456'),
        throwsA(isA<AuthFailure>()),
      );
    });

    test('resetPassword validates password bounds before network call', () async {
      // Short password (<12 chars)
      expect(
        () => AppAuth.resetPassword(resetToken: 'token', newPassword: 'curta'),
        throwsA(isA<AuthFailure>().having((e) => e.message, 'message', contains('12'))),
      );

      // Password exceeding 72 UTF-8 bytes
      final longPassword = List.filled(37, 'á').join(); // 37 * 2 = 74 bytes
      expect(utf8.encode(longPassword).length, greaterThan(72));
      expect(
        () => AppAuth.resetPassword(resetToken: 'token', newPassword: longPassword),
        throwsA(isA<AuthFailure>().having((e) => e.message, 'message', contains('72 bytes'))),
      );
    });

    test('resetPassword rejects fewer than twelve Unicode code points before network', () async {
      var called = false;
      AppAuth.httpClient = _MockHttpClient((request) async {
        called = true;
        return http.Response(jsonEncode({'ok': true}), 200);
      });
      await expectLater(
        AppAuth.resetPassword(resetToken: 'token', newPassword: '😀' * 6),
        throwsA(isA<AuthFailure>()),
      );
      expect(called, isFalse);
    });

    test('resetPassword sends action and validates ok=true', () async {
      var called = false;
      AppAuth.httpClient = _MockHttpClient((request) async {
        called = true;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['action'], 'recovery_reset');
        expect(body['reset_token'], 'token-123');
        expect(body['password'], 'nova-senha-segura-123');
        return http.Response(jsonEncode({'ok': true}), 200);
      });

      await AppAuth.resetPassword(
        resetToken: 'token-123',
        newPassword: 'nova-senha-segura-123',
      );
      expect(called, isTrue);
    });

    test('resetPassword rejects malformed response or ok=false', () async {
      AppAuth.httpClient = _MockHttpClient((request) async {
        return http.Response(jsonEncode({}), 200);
      });
      await expectLater(
        () => AppAuth.resetPassword(
          resetToken: 'token-123',
          newPassword: 'nova-senha-segura-123',
        ),
        throwsA(isA<AuthFailure>()),
      );

      AppAuth.httpClient = _MockHttpClient((request) async {
        return http.Response(jsonEncode({'ok': false}), 200);
      });
      await expectLater(
        () => AppAuth.resetPassword(
          resetToken: 'token-123',
          newPassword: 'nova-senha-segura-123',
        ),
        throwsA(isA<AuthFailure>()),
      );
    });
  });

  group('ForgotPasswordScreen widget flow', () {
    testWidgets('Stage 1 validates empty input and prevents request', (tester) async {
      var requestCalls = 0;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: ForgotPasswordScreen(
          onRequestRecovery: (id) async {
            requestCalls++;
          },
        ),
      ));

      expect(find.text('Recuperar senha'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);

      await tester.tap(find.text('Enviar código'));
      await tester.pump();

      expect(requestCalls, 0);
      expect(find.text('Informe seu ID, usuário ou e-mail.'), findsOneWidget);
    });

    testWidgets('Stage 1 handles error and prevents double-tap while submitting', (tester) async {
      var requestCalls = 0;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: ForgotPasswordScreen(
          onRequestRecovery: (id) async {
            requestCalls++;
            await Future.delayed(const Duration(milliseconds: 100));
            throw const AuthFailure('Falha na conexão com o servidor.');
          },
        ),
      ));

      await tester.enterText(find.byType(TextField), 'aluno.teste');
      await tester.tap(find.text('Enviar código'));
      await tester.pump();

      // Repeated tap while submitting (EduButton is in loading state)
      await tester.tap(find.byType(EduButton));
      await tester.pump();
      expect(requestCalls, 1);

      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Falha na conexão com o servidor.'), findsOneWidget);
      expect(find.text('Enviar código'), findsOneWidget);
    });

    testWidgets('Stage 1 successful submission moves to Stage 2 with neutral message', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: ForgotPasswordScreen(
          onRequestRecovery: (id) async {},
        ),
      ));

      await tester.enterText(find.byType(TextField), 'aluno.teste');
      await tester.tap(find.text('Enviar código'));
      await tester.pumpAndSettle();

      // Stage 2 must be visible
      expect(find.text('Verificar código'), findsOneWidget);
      // Neutral message - does not confirm existence of account
      expect(find.textContaining('Se a conta existir'), findsOneWidget);
      expect(find.textContaining('expira em 15 minutos'), findsOneWidget);
      expect(find.textContaining('Reenviar código'), findsOneWidget);
    });

    testWidgets('Stage 2 validates 6-digit code and resend cooldown', (tester) async {
      final recoveryRequests = <String>[];
      var verifyCalls = 0;

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: ForgotPasswordScreen(
          onRequestRecovery: (id) async {
            recoveryRequests.add(id);
          },
          onVerifyCode: ({required identifier, required code}) async {
            verifyCalls++;
            return 'token-xyz';
          },
        ),
      ));

      // Advance to stage 2
      await tester.enterText(find.byType(TextField), 'aluno.teste');
      await tester.tap(find.text('Enviar código'));
      await tester.pumpAndSettle();
      expect(recoveryRequests, ['aluno.teste']); // 1st call on initial request

      // Check code length validation (< 6 digits)
      await tester.enterText(find.byType(TextField), '1234');
      await tester.tap(find.text('Verificar'));
      await tester.pump();
      expect(verifyCalls, 0);
      expect(find.text('Informe o código de 6 dígitos.'), findsOneWidget);

      // Resend button should be disabled during cooldown
      final resendFinder = find.widgetWithText(TextButton, 'Reenviar código');
      expect(resendFinder, findsNothing); // It has countdown e.g. "Reenviar código (60s)"
      expect(find.textContaining('Reenviar código ('), findsOneWidget);

      // Advance clock by 60s
      await tester.pump(const Duration(seconds: 61));
      expect(find.text('Reenviar código'), findsOneWidget);

      // Tap resend
      await tester.tap(find.text('Reenviar código'));
      await tester.pump();
      expect(recoveryRequests, ['aluno.teste', 'aluno.teste']); // 2 total: initial request + resend
    });

    testWidgets('Stage 2 verify error displays generic message', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: ForgotPasswordScreen(
          onRequestRecovery: (id) async {},
          onVerifyCode: ({required identifier, required code}) async {
            throw const AuthFailure('Código inválido ou expirado.');
          },
        ),
      ));

      await tester.enterText(find.byType(TextField), 'aluno.teste');
      await tester.tap(find.text('Enviar código'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '123456');
      await tester.tap(find.text('Verificar'));
      await tester.pumpAndSettle();

      expect(find.text('Código inválido ou expirado.'), findsOneWidget);
    });

    testWidgets('Stage 2 handles resend error gracefully', (tester) async {
      var callCount = 0;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: ForgotPasswordScreen(
          onRequestRecovery: (id) async {
            callCount++;
            if (callCount > 1) {
              throw const AuthFailure('Limite de reenvio atingido.');
            }
          },
        ),
      ));

      // Advance to stage 2
      await tester.enterText(find.byType(TextField), 'aluno.teste');
      await tester.tap(find.text('Enviar código'));
      await tester.pumpAndSettle();

      // Fast-forward cooldown
      await tester.pump(const Duration(seconds: 61));
      expect(find.text('Reenviar código'), findsOneWidget);

      await tester.tap(find.text('Reenviar código'));
      await tester.pumpAndSettle();

      expect(find.text('Limite de reenvio atingido.'), findsOneWidget);
    });

    testWidgets('Full 3-stage flow: request -> verify -> reset with validation and success', (tester) async {
      var requestedId = '';
      var verifiedCode = '';
      var receivedResetToken = '';
      var receivedNewPassword = '';

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: ForgotPasswordScreen(
          onRequestRecovery: (id) async {
            requestedId = id;
          },
          onVerifyCode: ({required identifier, required code}) async {
            verifiedCode = code;
            return 'opaque-token-12345';
          },
          onResetPassword: ({required resetToken, required newPassword}) async {
            receivedResetToken = resetToken;
            receivedNewPassword = newPassword;
          },
        ),
      ));

      // 1. Stage 1: Request
      await tester.enterText(find.byType(TextField), 'user@escola.edu.br');
      await tester.tap(find.text('Enviar código'));
      await tester.pumpAndSettle();
      expect(requestedId, 'user@escola.edu.br');

      // 2. Stage 2: Verify
      await tester.enterText(find.byType(TextField), '654321');
      await tester.tap(find.text('Verificar'));
      await tester.pumpAndSettle();
      expect(verifiedCode, '654321');

      // 3. Stage 3: Reset
      expect(find.text('Nova senha'), findsWidgets);
      expect(find.text('Confirmar nova senha'), findsOneWidget);

      // Test short password
      await tester.enterText(find.byType(TextField).at(0), 'curta');
      await tester.enterText(find.byType(TextField).at(1), 'curta');
      await tester.tap(find.text('Redefinir senha'));
      await tester.pump();
      expect(find.text('Use pelo menos 12 caracteres na senha.'), findsOneWidget);

      // Test password mismatch
      await tester.enterText(find.byType(TextField).at(0), 'uma-senha-longa-valida');
      await tester.enterText(find.byType(TextField).at(1), 'outra-senha-longa-diferente');
      await tester.tap(find.text('Redefinir senha'));
      await tester.pump();
      expect(find.text('As senhas não coincidem.'), findsOneWidget);

      // Test UTF-8 byte boundary
      final overLimitPassword = List.filled(37, 'á').join(); // 74 bytes
      await tester.enterText(find.byType(TextField).at(0), overLimitPassword);
      await tester.enterText(find.byType(TextField).at(1), overLimitPassword);
      await tester.tap(find.text('Redefinir senha'));
      await tester.pump();
      expect(find.text('A senha excede o limite de 72 bytes. Reduza o tamanho.'), findsOneWidget);

      // Submit valid new password
      await tester.enterText(find.byType(TextField).at(0), 'nova-senha-correta-123');
      await tester.enterText(find.byType(TextField).at(1), 'nova-senha-correta-123');
      await tester.tap(find.text('Redefinir senha'));
      await tester.pumpAndSettle();

      expect(receivedResetToken, 'opaque-token-12345');
      expect(receivedNewPassword, 'nova-senha-correta-123');

      // Success screen
      expect(find.text('Senha alterada com sucesso!'), findsOneWidget);
      expect(find.text('Voltar para entrar'), findsOneWidget);
    });

    testWidgets('Back navigation allows returning between stages', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: ForgotPasswordScreen(
          onRequestRecovery: (id) async {},
          onVerifyCode: ({required identifier, required code}) async => 'token',
        ),
      ));

      // Advance to stage 2
      await tester.enterText(find.byType(TextField), 'aluno.teste');
      await tester.tap(find.text('Enviar código'));
      await tester.pumpAndSettle();
      expect(find.text('Verificar código'), findsOneWidget);

      // A verified OTP cannot be entered again after returning from reset.
      await tester.enterText(find.byType(TextField), '123456');
      await tester.tap(find.text('Verificar'));
      await tester.pumpAndSettle();
      expect(find.text('Confirmar nova senha'), findsOneWidget);

      // Tap back button
      await tester.tap(find.byTooltip('Voltar'));
      await tester.pumpAndSettle();
      expect(find.text('Recuperar senha'), findsOneWidget);
    });
  });
}

class _MockHttpClient extends http.BaseClient {
  _MockHttpClient(this._handler);
  final Future<http.Response> Function(http.Request request) _handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request is! http.Request) {
      throw UnimplementedError();
    }
    final response = await _handler(request);
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
      request: request,
    );
  }
}
