import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:educonnect/routes.dart';
import 'package:educonnect/screens/splash_screen.dart';
import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/services/session_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MemorySessionVault fakeVault;

  setUp(() {
    fakeVault = MemorySessionVault();
    AppAuth.vault = fakeVault;
    AppAuth.httpClient = null;
    AppAuth.resetForTesting();
  });

  tearDown(() {
    AppAuth.httpClient = null;
    AppAuth.resetForTesting();
  });

  group('AppAuth.authenticatedRequest', () {
    test('throws AuthFailure when not signed in', () async {
      expect(
        () => AppAuth.authenticatedRequest('me', {}),
        throwsA(isA<AuthFailure>().having(
          (e) => e.message,
          'message',
          contains('Entre novamente'),
        )),
      );
    });

    test('attaches bearer token, apikey and payload to request', () async {
      AppAuth.setSessionForTesting(
        token: 'test-token-123',
        account: {'id': '90000100000001', 'role': 'admin', 'name': 'Admin'},
      );

      http.Request? capturedRequest;
      AppAuth.httpClient = MockClient((request) async {
        capturedRequest = request;
        return http.Response(jsonEncode({'status': 'ok'}), 200);
      });

      final result = await AppAuth.authenticatedRequest(
        'custom_action',
        {'foo': 'bar'},
        function: 'educonnect-academic',
      );

      expect(result['status'], 'ok');
      expect(capturedRequest, isNotNull);
      expect(capturedRequest!.url.path, contains('/functions/v1/educonnect-academic'));
      expect(capturedRequest!.headers['Authorization'], 'Bearer test-token-123');
      expect(capturedRequest!.headers['Content-Type'], 'application/json');
      final body = jsonDecode(capturedRequest!.body) as Map<String, dynamic>;
      expect(body['action'], 'custom_action');
      expect(body['foo'], 'bar');
    });
  });

  group('Session restore and offline resilience', () {
    test('successful restore populates account and marks session signed in', () async {
      await fakeVault.write(key: 'educonnect_server_session', value: 'valid-token');
      await fakeVault.write(
        key: 'educonnect_account_cache',
        value: jsonEncode({'id': '90000100000001', 'role': 'student', 'name': 'Aluno'}),
      );

      AppAuth.httpClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'account': {'id': '90000100000001', 'role': 'student', 'name': 'Aluno Atualizado'},
          }),
          200,
        );
      });

      await AppAuth.restore();

      expect(AppAuth.isSignedIn, isTrue);
      expect(AppAuth.isOffline, isFalse);
      expect(AppAuth.currentName, 'Aluno Atualizado');
      expect(await fakeVault.read(key: 'educonnect_server_session'), 'valid-token');
    });

    test('network SocketException does not call signOut, keeps token and marks offline', () async {
      await fakeVault.write(key: 'educonnect_server_session', value: 'saved-token');
      await fakeVault.write(
        key: 'educonnect_account_cache',
        value: jsonEncode({'id': '90000100000001', 'role': 'student', 'name': 'Aluno Offline'}),
      );

      AppAuth.httpClient = MockClient((request) async {
        throw const SocketException('Network unreachable');
      });

      // restore should not delete tokens or sign out
      await AppAuth.restore();

      expect(AppAuth.isSignedIn, isTrue);
      expect(AppAuth.isOffline, isTrue);
      expect(AppAuth.currentName, 'Aluno Offline');
      // Token MUST remain in vault
      expect(await fakeVault.read(key: 'educonnect_server_session'), 'saved-token');
    });

    test('TimeoutException during restore preserves token and throws specific AuthOfflineFailure when rethrow requested', () async {
      await fakeVault.write(key: 'educonnect_server_session', value: 'saved-token');
      await fakeVault.write(
        key: 'educonnect_account_cache',
        value: jsonEncode({'id': '90000100000001', 'role': 'student', 'name': 'Aluno'}),
      );

      AppAuth.httpClient = MockClient((request) async {
        throw TimeoutException('Connection timed out');
      });

      await expectLater(
        AppAuth.restore(rethrowOfflineErrors: true),
        throwsA(isA<AuthOfflineFailure>().having(
          (e) => e.isOffline,
          'isOffline',
          isTrue,
        )),
      );

      expect(AppAuth.isSignedIn, isTrue);
      expect(AppAuth.isOffline, isTrue);
      expect(await fakeVault.read(key: 'educonnect_server_session'), 'saved-token');
    });

    test('definitive 401 without refresh token triggers signOut and clears local storage', () async {
      await fakeVault.write(key: 'educonnect_server_session', value: 'invalid-token');

      AppAuth.httpClient = MockClient((request) async {
        return http.Response(
          jsonEncode({'error': 'Sessão inválida.', 'error_code': 'session_invalid'}),
          401,
        );
      });

      await AppAuth.restore();

      expect(AppAuth.isSignedIn, isFalse);
      expect(await fakeVault.read(key: 'educonnect_server_session'), isNull);
    });
  });

  group('Session refresh rotation', () {
    test('concurrent refresh callers share one rotation', () async {
      await fakeVault.write(key: 'educonnect_refresh_token', value: 'b' * 64);
      final response = Completer<http.Response>();
      var calls = 0;
      AppAuth.httpClient = MockClient((request) {
        calls++;
        return response.future;
      });
      final first = AppAuth.refresh();
      final second = AppAuth.refresh();
      // Flush queued vault reads/writes without relying on wall-clock delays.
      await Future<void>.delayed(Duration.zero);
      final observedCalls = calls;
      response.complete(http.Response(jsonEncode({
        'token': 'c' * 64,
        'refresh_token': 'd' * 64,
        'account': {'id': '1', 'role': 'student'},
      }), 200));
      await Future.wait([first, second]);
      expect(observedCalls, 1);
      expect(await fakeVault.read(key: 'educonnect_refresh_request_id'), isNull);
    });

    test('logout waits for rotation and cannot restore a signed out session', () async {
      AppAuth.setSessionForTesting(token: 'old', refreshToken: 'b' * 64,
          account: {'id': '1', 'role': 'student'});
      final response = Completer<http.Response>();
      final started = Completer<void>();
      String? revokedRefresh;
      AppAuth.httpClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['action'] == 'refresh') {
          started.complete();
          return response.future;
        }
        revokedRefresh = body['refresh_token'] as String?;
        return http.Response('{"revoked":true}', 200);
      });
      final rotation = AppAuth.refresh();
      await started.future;
      final logout = AppAuth.signOut();
      await Future<void>.delayed(Duration.zero);
      response.complete(http.Response(jsonEncode({'token': 'new',
        'refresh_token': 'd' * 64,
        'account': {'id': '1', 'role': 'student'}}), 200));
      await Future.wait([rotation, logout]);
      expect(AppAuth.isSignedIn, false);
      expect(revokedRefresh, 'd' * 64);
      expect(await fakeVault.read(key: 'educonnect_refresh_token'), isNull);
    });

    test('refresh is rejected while logout is pending', () async {
      AppAuth.setSessionForTesting(token: 'old', refreshToken: 'b' * 64,
          account: {'id': '1', 'role': 'student'});
      final response = Completer<http.Response>();
      final started = Completer<void>();
      var refreshCalls = 0;
      AppAuth.httpClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['action'] == 'logout') {
          started.complete();
          return response.future;
        }
        refreshCalls++;
        return http.Response(jsonEncode({'token': 'new',
          'refresh_token': 'd' * 64,
          'account': {'id': '1', 'role': 'student'}}), 200);
      });
      final logout = AppAuth.signOut();
      await started.future;
      Object? failure;
      try { await AppAuth.refresh(); } catch (e) { failure = e; }
      response.complete(http.Response('{"revoked":true}', 200));
      await logout;
      expect(failure, isA<AuthFailure>());
      expect(refreshCalls, 0);
    });

    test('timeout retry reuses persisted request id after restart', () async {
      await fakeVault.write(key: 'educonnect_refresh_token', value: 'b' * 64);
      final requests = <Map<String, dynamic>>[];
      AppAuth.httpClient = MockClient((request) async {
        requests.add(jsonDecode(request.body) as Map<String, dynamic>);
        if (requests.length == 1) throw TimeoutException('lost response');
        return http.Response(jsonEncode({
          'token': 'c' * 64,
          'refresh_token': 'd' * 64,
          'account': {'id': '1', 'role': 'student'},
        }), 200);
      });
      await expectLater(AppAuth.refresh(), throwsA(isA<AuthOfflineFailure>()));
      final pending = await fakeVault.read(key: 'educonnect_refresh_request_id');
      expect(pending, requests.first['request_id']);
      AppAuth.resetForTesting();
      await AppAuth.refresh();
      expect(requests[1]['request_id'], pending);
      expect(requests[1]['refresh_token'], requests.first['refresh_token']);
      expect(await fakeVault.read(key: 'educonnect_refresh_request_id'), isNull);
      await AppAuth.refresh();
      expect(requests[2]['request_id'], isNot(pending));
      expect(requests[2]['refresh_token'], 'd' * 64);
    });

    test('refresh rotates access and refresh tokens and updates vault', () async {
      final oldRefresh = 'b' * 64;
      final newAccess = 'c' * 64;
      final newRefresh = 'd' * 64;

      await fakeVault.write(key: 'educonnect_server_session', value: 'expired-access');
      await fakeVault.write(key: 'educonnect_refresh_token', value: oldRefresh);

      AppAuth.httpClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['action'], 'refresh');
        expect(body['refresh_token'], oldRefresh);
        expect(body['request_id'], hasLength(64));

        return http.Response(
          jsonEncode({
            'token': newAccess,
            'refresh_token': newRefresh,
            'expires_at': '2030-01-01T00:15:00Z',
            'account': {'id': '90000100000001', 'role': 'student', 'name': 'Student Refreshed'},
          }),
          200,
        );
      });

      await AppAuth.refresh();

      expect(AppAuth.currentToken, newAccess);
      expect(AppAuth.currentRefreshToken, newRefresh);
      expect(AppAuth.isSignedIn, isTrue);
      expect(AppAuth.currentName, 'Student Refreshed');
      expect(await fakeVault.read(key: 'educonnect_server_session'), newAccess);
      expect(await fakeVault.read(key: 'educonnect_refresh_token'), newRefresh);
    });

    test('late 401 retries current token without another rotation', () async {
      AppAuth.setSessionForTesting(token: 'old', refreshToken: 'b' * 64,
          account: {'id': '1', 'role': 'student'});
      final late = Completer<http.Response>();
      final started = Completer<void>();
      var rotations = 0;
      AppAuth.httpClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['action'] == 'refresh') {
          rotations++;
          return http.Response(jsonEncode({'token': 'new',
            'refresh_token': 'd' * 64,
            'account': {'id': '1', 'role': 'student'}}), 200);
        }
        if (request.headers['Authorization'] == 'Bearer old') {
          if (body['action'] == 'late') {
            started.complete();
            return late.future;
          }
          return http.Response('{"error":"expired"}', 401);
        }
        return http.Response('{"ok":true}', 200);
      });
      final pending = AppAuth.authenticatedRequest('late', {});
      await started.future;
      await AppAuth.authenticatedRequest('fast', {});
      late.complete(http.Response('{"error":"expired"}', 401));
      expect((await pending)['ok'], true);
      expect(rotations, 1);
    });

    test('automatic refresh during authenticatedRequest on 401', () async {
      final oldRefresh = 'b' * 64;
      final newAccess = 'c' * 64;
      final newRefresh = 'd' * 64;

      AppAuth.setSessionForTesting(
        token: 'initial-expired-token',
        refreshToken: oldRefresh,
        account: {'id': '90000100000001', 'role': 'student'},
      );

      int requestCount = 0;
      AppAuth.httpClient = MockClient((request) async {
        requestCount++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['action'] == 'refresh') {
          return http.Response(
            jsonEncode({
              'token': newAccess,
              'refresh_token': newRefresh,
              'account': {'id': '90000100000001', 'role': 'student'},
            }),
            200,
          );
        }
        if (requestCount == 1) {
          // First attempt fails with 401
          return http.Response(jsonEncode({'error': 'Token expired'}), 401);
        }
        // Second attempt with refreshed token succeeds
        expect(request.headers['Authorization'], 'Bearer $newAccess');
        return http.Response(jsonEncode({'data': 'success'}), 200);
      });

      final result = await AppAuth.authenticatedRequest('query_data', {});
      expect(result['data'], 'success');
      expect(AppAuth.currentToken, newAccess);
    });
  });

  group('SessionController', () {
    test('reports correct SessionState transitions', () async {
      final controller = SessionController();
      expect(controller.state, SessionState.unauthenticated);

      AppAuth.setSessionForTesting(
        token: 'token',
        account: {'id': '1', 'role': 'student'},
      );
      controller.syncWithAuth();
      expect(controller.state, SessionState.authenticated);

      AppAuth.setSessionForTesting(
        token: 'token',
        account: {'id': '1', 'role': 'student'},
        isOffline: true,
      );
      controller.syncWithAuth();
      expect(controller.state, SessionState.offline);
    });
  });

  group('Splash screen and route redirection', () {
    testWidgets('SplashScreen navigates to /home when user is signed in', (tester) async {
      AppAuth.setSessionForTesting(
        token: 'active-token',
        account: {'id': '1', 'role': 'student', 'name': 'Aluno Ativo'},
      );

      String? targetRoute;
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const SplashScreen(duration: Duration.zero),
          ),
          GoRoute(
            path: '/home',
            builder: (context, state) {
              targetRoute = '/home';
              return const Scaffold(body: Text('Home Screen'));
            },
          ),
          GoRoute(
            path: '/login',
            builder: (context, state) {
              targetRoute = '/login';
              return const Scaffold(body: Text('Login Screen'));
            },
          ),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(targetRoute, '/home');
      expect(find.text('Home Screen'), findsOneWidget);
    });

    testWidgets('SplashScreen navigates to /login when user is not signed in', (tester) async {
      AppAuth.resetForTesting();

      String? targetRoute;
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const SplashScreen(duration: Duration.zero),
          ),
          GoRoute(
            path: '/home',
            builder: (context, state) {
              targetRoute = '/home';
              return const Scaffold(body: Text('Home Screen'));
            },
          ),
          GoRoute(
            path: '/login',
            builder: (context, state) {
              targetRoute = '/login';
              return const Scaffold(body: Text('Login Screen'));
            },
          ),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(targetRoute, '/login');
      expect(find.text('Login Screen'), findsOneWidget);
    });

    testWidgets('authenticated user navigating to /login is redirected to /home by appRouter', (tester) async {
      AppAuth.setSessionForTesting(
        token: 'active-token',
        account: {'id': '90000100000001', 'role': 'student', 'name': 'Aluno'},
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: appRouter));
      appRouter.go('/login');
      await tester.pumpAndSettle();

      // Should be redirected away from login to home
      expect(appRouter.routeInformationProvider.value.uri.path, '/home');
    });
  });
}
