import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/routes.dart';
import 'package:educonnect/screens/home_screen.dart';
import 'package:educonnect/screens/staff/staff_hub_screen.dart';
import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/widgets/role_speed_dial.dart';

Map<String, dynamic> validOverviewPayload({
  List<dynamic> roles = const ['tester'],
  Map<String, dynamic>? capabilities,
  List<dynamic> registrations = const [],
  List<dynamic> betas = const [],
  List<dynamic> suggestions = const [],
}) {
  return {
    'roles': roles,
    'capabilities': capabilities ??
        {
          'can_review_registrations': false,
          'can_invite_testers': false,
          'can_manage_betas': false,
        },
    'registrations': registrations,
    'betas': betas,
    'suggestions': suggestions,
  };
}

void main() {
  setUp(() {
    AppAuth.vault = MemorySessionVault();
    AppAuth.resetForTesting();
    AppAuth.staffDiscoveryHandler = null;
  });

  tearDown(() {
    AppAuth.staffDiscoveryHandler = null;
    AppAuth.resetForTesting();
  });

  group('Staff Discovery Integration Tests', () {
    test('tester real role student + overview autorizado abre entrada e sem admin', () async {
      AppAuth.setSessionForTesting(
        token: 'student-tester-token',
        account: {
          'id': 'acc-tester-1',
          'role': 'student',
          'is_developer': false,
        },
      );

      // Initially, no staff roles are set in auth payload
      expect(AppAuth.canAccessStaffHub, isFalse);
      expect(AppAuth.isTester, isFalse);
      expect(AppAuth.effectiveRole, 'student');

      // Inject overview seam returning tester role as per SQL overview payload
      AppAuth.staffDiscoveryHandler = () async => validOverviewPayload(
        roles: ['tester'],
        capabilities: {
          'can_review_registrations': false,
          'can_invite_testers': false,
          'can_manage_betas': false,
        },
      );

      final roles = await AppAuth.discoverStaffRoles();

      expect(roles, ['tester']);
      expect(AppAuth.isTester, isTrue);
      expect(AppAuth.canAccessStaffHub, isTrue);
      // Crucial: student role remains student, NOT admin!
      expect(AppAuth.isAdmin, isFalse);
      expect(AppAuth.effectiveRole, 'student');
      expect(AppAuth.currentStaffRoles, ['tester']);
    });

    test('403 forbidden bloqueia acesso e limpa roles em memoria sem deslogar', () async {
      AppAuth.setSessionForTesting(
        token: 'student-revoked-token',
        account: {
          'id': 'acc-revoked-1',
          'role': 'student',
          'is_developer': false,
        },
        staffRoles: ['tester'],
      );

      expect(AppAuth.isTester, isTrue);
      expect(AppAuth.canAccessStaffHub, isTrue);

      // Overview returns 403 Forbidden
      AppAuth.staffDiscoveryHandler = () async {
        throw const AuthFailure(
          'Acesso restrito à equipe EduConnect. Sua conta não possui permissões de staff.',
          statusCode: 403,
        );
      };

      final roles = await AppAuth.discoverStaffRoles();

      expect(roles, isEmpty);
      expect(AppAuth.isTester, isFalse);
      expect(AppAuth.canAccessStaffHub, isFalse);
      expect(AppAuth.currentStaffRoles, isEmpty);
      // Session must remain intact
      expect(AppAuth.isSignedIn, isTrue);
    });

    test('race condition: logout descarta resposta atrasada de overview', () async {
      AppAuth.setSessionForTesting(
        token: 'token-user-a',
        account: {
          'id': 'acc-user-a',
          'role': 'student',
          'is_developer': false,
        },
      );

      final completer = Completer<Map<String, dynamic>>();
      AppAuth.staffDiscoveryHandler = () => completer.future;

      // Start discovery in flight
      final discoveryFuture = AppAuth.discoverStaffRoles();

      // User logs out before response arrives
      AppAuth.resetForTesting();
      expect(AppAuth.isSignedIn, isFalse);

      // Delayed response arrives
      completer.complete(validOverviewPayload(roles: ['tester']));
      final roles = await discoveryFuture;

      expect(roles, isEmpty);
      expect(AppAuth.canAccessStaffHub, isFalse);
      expect(AppAuth.currentStaffRoles, isEmpty);
    });

    test('race condition: troca de conta (contaA -> contaB) descarta resposta de contaA', () async {
      AppAuth.setSessionForTesting(
        token: 'token-user-a',
        account: {
          'id': 'acc-user-a',
          'role': 'student',
          'is_developer': false,
        },
      );

      final completer = Completer<Map<String, dynamic>>();
      AppAuth.staffDiscoveryHandler = () => completer.future;

      final discoveryFutureA = AppAuth.discoverStaffRoles();

      // Account switched to User B
      AppAuth.setSessionForTesting(
        token: 'token-user-b',
        account: {
          'id': 'acc-user-b',
          'role': 'student',
          'is_developer': false,
        },
      );

      // User A's response completes
      completer.complete(validOverviewPayload(roles: ['tester']));
      final roles = await discoveryFutureA;

      expect(roles, isEmpty);
      // User B must NOT have User A's staff roles
      expect(AppAuth.currentStaffRoles, isEmpty);
      expect(AppAuth.canAccessStaffHub, isFalse);
    });

    test('erro de rede / offline nao confirma grant nem desloga sessao', () async {
      AppAuth.setSessionForTesting(
        token: 'token-user',
        account: {
          'id': 'acc-user-1',
          'role': 'student',
          'is_developer': false,
        },
      );

      AppAuth.staffDiscoveryHandler = () async {
        throw const AuthOfflineFailure('Sem conexao com internet');
      };

      final roles = await AppAuth.discoverStaffRoles();

      expect(roles, isEmpty);
      expect(AppAuth.canAccessStaffHub, isFalse);
      expect(AppAuth.currentStaffRoles, isEmpty);
      // Session is preserved despite network error
      expect(AppAuth.isSignedIn, isTrue);
    });

    test('sem fallback escolar para programmer/tester sem validacao de overview', () {
      AppAuth.setSessionForTesting(
        token: 'token-fake-roles',
        account: {
          'id': 'acc-fake-1',
          'role': 'programmer', // School role attempt
          'roles': ['tester', 'programmer'], // Generic roles attempt
          'is_developer': false,
        },
      );

      // Without overview validation, these must NOT grant staff access!
      expect(AppAuth.isProgrammer, isFalse);
      expect(AppAuth.isTester, isFalse);
      expect(AppAuth.canAccessStaffHub, isFalse);
      expect(AppAuth.currentStaffRoles, isEmpty);
    });

    testWidgets('HomeScreen reage a mudancas de auth e exibe FAB quando tester e descoberto', (tester) async {
      AppAuth.setSessionForTesting(
        token: 'token-tester',
        account: {
          'id': 'acc-tester',
          'role': 'student',
          'is_developer': false,
        },
      );

      AppAuth.staffDiscoveryHandler = () async => validOverviewPayload(roles: ['tester']);

      await tester.pumpWidget(MaterialApp(
        home: HomeScreen(
          loadRooms: () async => [],
        ),
      ));
      await tester.pumpAndSettle();

      // Initially on mount, discoverStaffRoles ran and notified changes
      expect(find.byType(RoleSpeedDial), findsOneWidget);
    });

    testWidgets('acesso direto /staff realiza discovery antes do gate e permite entrada de tester', (tester) async {
      AppAuth.setSessionForTesting(
        token: 'token-tester',
        account: {
          'id': 'acc-tester',
          'role': 'student',
          'is_developer': false,
        },
      );

      AppAuth.staffDiscoveryHandler = () async => validOverviewPayload(roles: ['tester']);

      await tester.pumpWidget(MaterialApp.router(
        routerConfig: appRouter,
      ));
      await tester.pumpAndSettle();

      appRouter.go('/staff');
      await tester.pumpAndSettle();

      expect(find.byType(StaffHubScreen), findsOneWidget);
    });

    testWidgets('acesso direto /staff com 403 redireciona para /home sem loop', (tester) async {
      AppAuth.setSessionForTesting(
        token: 'token-normal-student',
        account: {
          'id': 'acc-student',
          'role': 'student',
          'is_developer': false,
        },
      );

      AppAuth.staffDiscoveryHandler = () async {
        throw const AuthFailure('Acesso restrito', statusCode: 403);
      };

      await tester.pumpWidget(MaterialApp.router(
        routerConfig: appRouter,
      ));
      await tester.pumpAndSettle();

      appRouter.go('/staff');
      await tester.pumpAndSettle();

      expect(find.byType(StaffHubScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    test('fail-closed: rejeita HTTP 200 com ok:false e error:forbidden mesmo contendo roles', () async {
      AppAuth.setSessionForTesting(
        token: 'token-malicious-payload',
        account: {
          'id': 'acc-malicious-1',
          'role': 'student',
          'is_developer': false,
        },
      );

      // Payload contains ok:false, error:forbidden, but carries roles:['tester']
      AppAuth.staffDiscoveryHandler = () async => {
        'ok': false,
        'error': 'forbidden',
        'roles': ['tester'],
        'capabilities': {
          'can_review_registrations': false,
          'can_invite_testers': false,
          'can_manage_betas': false,
        },
        'registrations': [],
        'betas': [],
        'suggestions': [],
      };

      final roles = await AppAuth.discoverStaffRoles();

      expect(roles, isEmpty);
      expect(AppAuth.canAccessStaffHub, isFalse);
      expect(AppAuth.isTester, isFalse);
      expect(AppAuth.currentStaffRoles, isEmpty);
      expect(AppAuth.isSignedIn, isTrue);
    });

    test('fail-closed: rejeita HTTP 200 com error explicito mesmo sem ok:false', () async {
      AppAuth.setSessionForTesting(
        token: 'token-error-payload',
        account: {
          'id': 'acc-error-1',
          'role': 'student',
          'is_developer': false,
        },
      );

      AppAuth.staffDiscoveryHandler = () async => {
        'error': 'Unauthorized scope',
        'roles': ['tester'],
        'capabilities': {},
        'registrations': [],
        'betas': [],
        'suggestions': [],
      };

      final roles = await AppAuth.discoverStaffRoles();

      expect(roles, isEmpty);
      expect(AppAuth.canAccessStaffHub, isFalse);
      expect(AppAuth.isTester, isFalse);
      expect(AppAuth.currentStaffRoles, isEmpty);
    });

    test('fail-closed: rejeita shape incompleto ausente capabilities, registrations, betas ou suggestions', () async {
      AppAuth.setSessionForTesting(
        token: 'token-incomplete-shape',
        account: {
          'id': 'acc-shape-1',
          'role': 'student',
          'is_developer': false,
        },
      );

      // Missing capabilities
      AppAuth.staffDiscoveryHandler = () async => {
        'roles': ['tester'],
        'registrations': [],
        'betas': [],
        'suggestions': [],
      };
      expect(await AppAuth.discoverStaffRoles(), isEmpty);
      expect(AppAuth.canAccessStaffHub, isFalse);

      // Missing registrations
      AppAuth.staffDiscoveryHandler = () async => {
        'roles': ['tester'],
        'capabilities': <String, dynamic>{},
        'betas': [],
        'suggestions': [],
      };
      expect(await AppAuth.discoverStaffRoles(), isEmpty);
      expect(AppAuth.canAccessStaffHub, isFalse);

      // Missing betas
      AppAuth.staffDiscoveryHandler = () async => {
        'roles': ['tester'],
        'capabilities': <String, dynamic>{},
        'registrations': [],
        'suggestions': [],
      };
      expect(await AppAuth.discoverStaffRoles(), isEmpty);
      expect(AppAuth.canAccessStaffHub, isFalse);

      // Missing suggestions
      AppAuth.staffDiscoveryHandler = () async => {
        'roles': ['tester'],
        'capabilities': <String, dynamic>{},
        'registrations': [],
        'betas': [],
      };
      expect(await AppAuth.discoverStaffRoles(), isEmpty);
      expect(AppAuth.canAccessStaffHub, isFalse);

      // Roles is not iterable
      AppAuth.staffDiscoveryHandler = () async => {
        'roles': null,
        'capabilities': <String, dynamic>{},
        'registrations': [],
        'betas': [],
        'suggestions': [],
      };
      expect(await AppAuth.discoverStaffRoles(), isEmpty);
      expect(AppAuth.canAccessStaffHub, isFalse);
    });

    test('fail-closed: roles filtra e aceita somente lista de strings conhecidas', () async {
      AppAuth.setSessionForTesting(
        token: 'token-role-filter',
        account: {
          'id': 'acc-filter-1',
          'role': 'student',
          'is_developer': false,
        },
      );

      // Contains unknown roles like 'admin', 'root' and invalid types like 123
      AppAuth.staffDiscoveryHandler = () async => validOverviewPayload(
        roles: ['tester', 'admin', 'root', 123, null, 'superman'],
      );

      final roles = await AppAuth.discoverStaffRoles();

      expect(roles, ['tester']);
      expect(AppAuth.currentStaffRoles, ['tester']);
      expect(AppAuth.isTester, isTrue);
      // 'admin' in staff roles array must NOT grant isAdmin!
      expect(AppAuth.isAdmin, isFalse);

      // Only unknown roles
      AppAuth.staffDiscoveryHandler = () async => validOverviewPayload(
        roles: ['unknown_one', 'hacker'],
      );
      final rolesEmpty = await AppAuth.discoverStaffRoles();
      expect(rolesEmpty, isEmpty);
      expect(AppAuth.canAccessStaffHub, isFalse);
    });

    test('race condition _discoveryFlight: whenComplete antigo nao apaga flight nova apos troca/logout', () async {
      AppAuth.setSessionForTesting(
        token: 'token-user-a',
        account: {
          'id': 'acc-user-a',
          'role': 'student',
          'is_developer': false,
        },
      );

      final completerA = Completer<Map<String, dynamic>>();
      AppAuth.staffDiscoveryHandler = () => completerA.future;

      // Flight A begins
      final futureA = AppAuth.discoverStaffRoles();

      // User A logs out and User B logs in
      AppAuth.resetForTesting();
      AppAuth.setSessionForTesting(
        token: 'token-user-b',
        account: {
          'id': 'acc-user-b',
          'role': 'student',
          'is_developer': false,
        },
      );

      final completerB = Completer<Map<String, dynamic>>();
      AppAuth.staffDiscoveryHandler = () => completerB.future;

      // Flight B begins for User B
      final futureB1 = AppAuth.discoverStaffRoles();

      // Now Flight A finishes late
      completerA.complete(validOverviewPayload(roles: ['tester']));
      final resA = await futureA;
      expect(resA, isEmpty); // Outdated flight discarded

      // Flight B must NOT have been cancelled or wiped from flight cache!
      // A simultaneous call to discoverStaffRoles for User B must return the active flight B
      final futureB2 = AppAuth.discoverStaffRoles();
      expect(identical(futureB1, futureB2), isTrue);

      // Flight B finishes
      completerB.complete(validOverviewPayload(roles: ['programmer']));
      final resB = await futureB1;
      expect(resB, ['programmer']);
      expect(AppAuth.currentStaffRoles, ['programmer']);
      expect(AppAuth.isProgrammer, isTrue);
    });

    testWidgets('estabilidade: HomeScreen com discovery offline nao entra em retry loop durante pumps e mantem sessao intacta', (tester) async {
      AppAuth.setSessionForTesting(
        token: 'token-offline-student',
        account: {
          'id': 'acc-offline-1',
          'role': 'student',
          'is_developer': false,
        },
      );

      int callCount = 0;
      AppAuth.staffDiscoveryHandler = () async {
        callCount++;
        throw const AuthOfflineFailure('Conexao offline simulada');
      };

      await tester.pumpWidget(MaterialApp(
        home: HomeScreen(
          loadRooms: () async => [],
        ),
      ));

      // Pump through multiple frames and timers
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      // Crucial: exactly 1 call was initiated by initState; no unbounded loop!
      expect(callCount, 1);
      // Session must remain intact
      expect(AppAuth.isSignedIn, isTrue);
      expect(AppAuth.canAccessStaffHub, isFalse);

      // Future explicit retry remains possible and works
      final retryRoles = await AppAuth.discoverStaffRoles();
      expect(retryRoles, isEmpty);
      expect(callCount, 2);
      expect(AppAuth.isSignedIn, isTrue);
    });
  });
}
