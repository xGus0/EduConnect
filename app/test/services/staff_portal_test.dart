import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/services/staff_portal.dart';

void main() {
  group('StaffPortalService loadOverview', () {
    test('parses valid overview correctly', () async {
      final mockData = {
        'roles': ['developer', 'programmer'],
        'registrations': [
          {
            'id': '9b1deb4d-3b7d-4bad-9bdd-2b0d7b3dcb6d',
            'full_name': 'Carlos Aluno',
            'username': 'carlos.aluno',
            'email': 'carlos@example.com',
            'submitted_at': '2026-10-31T12:00:00Z',
          }
        ],
        'betas': [
          {
            'id': '11111111-2222-4333-8444-555555555555',
            'version': 'v1.4.0-beta.1',
            'changelog': 'Correções de interface',
            'status': 'testing',
          }
        ],
        'suggestions': [
          {
            'id': '22222222-3333-4444-8555-666666666666',
            'title': 'Ajuste de contraste',
            'description': 'Melhorar contraste no modo escuro',
            'status': 'pending',
          }
        ],
        'capabilities': {
          'can_review_registrations': true,
          'can_invite_testers': true,
          'can_manage_betas': true,
        },
      };

      final service = StaffPortalService(
        transport: (action, payload) async {
          expect(action, 'overview');
          expect(payload, isEmpty);
          return mockData;
        },
      );

      final overview = await service.loadOverview();
      expect(overview.roles, ['developer', 'programmer']);
      expect(overview.isDeveloper, isTrue);
      expect(overview.isProgrammer, isTrue);
      expect(overview.isTester, isFalse);
      expect(overview.capabilities.canReviewRegistrations, isTrue);
      expect(overview.capabilities.canInviteTesters, isTrue);
      expect(overview.capabilities.canManageBetas, isTrue);

      expect(overview.registrations.length, 1);
      final reg = overview.registrations.first;
      expect(reg.id, '9b1deb4d-3b7d-4bad-9bdd-2b0d7b3dcb6d');
      expect(reg.fullName, 'Carlos Aluno');
      expect(reg.username, 'carlos.aluno');
      expect(reg.email, 'carlos@example.com');
      expect(reg.submittedAt, isNotNull);

      expect(overview.betas.length, 1);
      final beta = overview.betas.first;
      expect(beta.id, '11111111-2222-4333-8444-555555555555');
      expect(beta.version, 'v1.4.0-beta.1');
      expect(beta.changelog, 'Correções de interface');
      expect(beta.status, 'testing');

      expect(overview.suggestions.length, 1);
      final sug = overview.suggestions.first;
      expect(sug.id, '22222222-3333-4444-8555-666666666666');
      expect(sug.title, 'Ajuste de contraste');
      expect(sug.description, 'Melhorar contraste no modo escuro');
      expect(sug.status, 'pending');
    });

    test('throws malformed exception on HTTP 200 with empty or corrupted payload', () async {
      final service = StaffPortalService(
        transport: (action, payload) async => <String, dynamic>{},
      );

      expect(
        () => service.loadOverview(),
        throwsA(isA<StaffPortalException>().having(
          (e) => e.isMalformed,
          'isMalformed',
          isTrue,
        ).having(
          (e) => e.statusCode,
          'statusCode',
          isNull,
        )),
      );
    });

    test('StaffOverview.fromJson rejects payload with corrupted role item', () {
      final json = {
        'roles': ['developer', 123],
        'registrations': <Map<String, dynamic>>[],
        'betas': <Map<String, dynamic>>[],
        'suggestions': <Map<String, dynamic>>[],
        'capabilities': <String, dynamic>{},
      };
      expect(() => StaffOverview.fromJson(json), throwsFormatException);
    });

    test('StaffOverview.fromJson rejects payload with null role item', () {
      final json = {
        'roles': ['developer', null],
        'registrations': <Map<String, dynamic>>[],
        'betas': <Map<String, dynamic>>[],
        'suggestions': <Map<String, dynamic>>[],
        'capabilities': <String, dynamic>{},
      };
      expect(() => StaffOverview.fromJson(json), throwsFormatException);
    });

    test('StaffOverview.fromJson rejects payload with corrupted registration item', () {
      final json = {
        'roles': ['developer'],
        'registrations': ['not-a-map'],
        'betas': <Map<String, dynamic>>[],
        'suggestions': <Map<String, dynamic>>[],
        'capabilities': <String, dynamic>{},
      };
      expect(() => StaffOverview.fromJson(json), throwsFormatException);
    });

    test('StaffOverview.fromJson rejects payload with corrupted beta item', () {
      final json = {
        'roles': ['developer'],
        'registrations': <Map<String, dynamic>>[],
        'betas': [
          {'id': '11111111-2222-4333-8444-555555555555', 'version': null, 'status': 'testing'}
        ],
        'suggestions': <Map<String, dynamic>>[],
        'capabilities': <String, dynamic>{},
      };
      expect(() => StaffOverview.fromJson(json), throwsFormatException);
    });

    test('StaffOverview.fromJson rejects payload with corrupted suggestion item', () {
      final json = {
        'roles': ['developer'],
        'registrations': <Map<String, dynamic>>[],
        'betas': <Map<String, dynamic>>[],
        'suggestions': [null],
        'capabilities': <String, dynamic>{},
      };
      expect(() => StaffOverview.fromJson(json), throwsFormatException);
    });

    test('rejects payload with error field even if lists are present without inventing 502', () async {
      final service = StaffPortalService(
        transport: (action, payload) async => {
          'error': 'forbidden',
          'roles': ['developer'],
          'registrations': [],
          'betas': [],
          'suggestions': [],
          'capabilities': {'can_review_registrations': true},
        },
      );

      expect(
        () => service.loadOverview(),
        throwsA(isA<StaffPortalException>().having(
          (e) => e.isForbidden,
          'isForbidden',
          isTrue,
        ).having(
          (e) => e.statusCode,
          'statusCode',
          403,
        ).having(
          (e) => e.message,
          'message',
          contains('Acesso restrito'),
        )),
      );
    });

    test('rejects payload with ok:false even if lists are present', () async {
      final service = StaffPortalService(
        transport: (action, payload) async => {
          'ok': false,
          'error': 'Falha interna do serviço',
          'roles': ['developer'],
          'registrations': [],
          'betas': [],
          'suggestions': [],
          'capabilities': {'can_review_registrations': true},
        },
      );

      expect(
        () => service.loadOverview(),
        throwsA(isA<StaffPortalException>().having(
          (e) => e.message,
          'message',
          'Falha interna do serviço',
        )),
      );
    });

    test('denies access on empty or school-only roles without staff capabilities', () async {
      final serviceEmpty = StaffPortalService(
        transport: (action, payload) async => {
          'roles': <String>[],
          'registrations': [],
          'betas': [],
          'suggestions': [],
          'capabilities': {
            'can_review_registrations': false,
            'can_invite_testers': false,
            'can_manage_betas': false,
          },
        },
      );

      expect(
        () => serviceEmpty.loadOverview(),
        throwsA(isA<StaffPortalException>().having((e) => e.isForbidden, 'isForbidden', isTrue)),
      );

      final serviceSchoolOnly = StaffPortalService(
        transport: (action, payload) async => {
          'roles': ['aluno', 'lider', 'comissao'],
          'registrations': [],
          'betas': [],
          'suggestions': [],
          'capabilities': {
            'can_review_registrations': false,
            'can_invite_testers': false,
            'can_manage_betas': false,
          },
        },
      );

      expect(
        () => serviceSchoolOnly.loadOverview(),
        throwsA(isA<StaffPortalException>().having((e) => e.isForbidden, 'isForbidden', isTrue)),
      );
    });

    test('throws forbidden exception on 403 response', () async {
      final service = StaffPortalService(
        transport: (action, payload) async {
          throw const StaffPortalException(
            message: 'Acesso restrito à equipe EduConnect.',
            statusCode: 403,
            isForbidden: true,
          );
        },
      );

      expect(
        () => service.loadOverview(),
        throwsA(isA<StaffPortalException>().having(
          (e) => e.isForbidden,
          'isForbidden',
          isTrue,
        )),
      );
    });

    test('throws offline exception on connection loss', () async {
      final service = StaffPortalService(
        transport: (action, payload) async {
          throw const StaffPortalException(
            message: 'Sem conexão com a internet.',
            isOffline: true,
          );
        },
      );

      expect(
        () => service.loadOverview(),
        throwsA(isA<StaffPortalException>().having(
          (e) => e.isOffline,
          'isOffline',
          isTrue,
        )),
      );
    });
  });

  group('StaffPortalService mutations', () {
    final validOverviewJson = {
      'roles': ['developer'],
      'registrations': <Map<String, dynamic>>[],
      'betas': <Map<String, dynamic>>[],
      'suggestions': <Map<String, dynamic>>[],
      'capabilities': {
        'can_review_registrations': true,
        'can_invite_testers': true,
        'can_manage_betas': true,
      },
    };

    test('reviewRegistration requires ack:true and reloads overview', () async {
      var reviewCalled = false;
      var overviewCalls = 0;

      final service = StaffPortalService(
        transport: (action, payload) async {
          if (action == 'review_registration') {
            reviewCalled = true;
            expect(payload['registration_id'], '9b1deb4d-3b7d-4bad-9bdd-2b0d7b3dcb6d');
            expect(payload['approve'], isTrue);
            return {'ok': true};
          }
          if (action == 'overview') {
            overviewCalls++;
            return validOverviewJson;
          }
          throw UnimplementedError(action);
        },
      );

      final result = await service.reviewRegistration(
        registrationId: '9b1deb4d-3b7d-4bad-9bdd-2b0d7b3dcb6d',
        approve: true,
      );

      expect(reviewCalled, isTrue);
      expect(overviewCalls, 1);
      expect(result.acknowledged, isTrue);
      expect(result.reloadFailed, isFalse);
      expect(result.overview, isNotNull);
    });

    test('reviewRegistration throws on unacknowledged mutation response', () async {
      final service = StaffPortalService(
        transport: (action, payload) async {
          if (action == 'review_registration') {
            return {'ok': false, 'error': 'Não foi possível aprovar'};
          }
          return validOverviewJson;
        },
      );

      expect(
        () => service.reviewRegistration(
          registrationId: '9b1deb4d-3b7d-4bad-9bdd-2b0d7b3dcb6d',
          approve: true,
        ),
        throwsA(isA<StaffPortalException>()),
      );
    });

    test('distinguishes acknowledged mutation when reload fails', () async {
      final service = StaffPortalService(
        transport: (action, payload) async {
          if (action == 'create_beta') {
            return {'ok': true};
          }
          if (action == 'overview') {
            throw const StaffPortalException(
              message: 'Timeout ao atualizar',
              isOffline: true,
            );
          }
          throw UnimplementedError(action);
        },
      );

      final result = await service.createBeta(
        version: 'v1.4.0',
        changelog: 'Lançamento',
      );

      expect(result.acknowledged, isTrue);
      expect(result.reloadFailed, isTrue);
      expect(result.reloadError, isNotNull);
      expect(result.overview, isNull);
    });

    test('createBeta validates version and changelog limits', () async {
      final service = StaffPortalService(
        transport: (action, payload) async => {'ok': true},
      );

      expect(
        () => service.createBeta(version: '', changelog: 'teste'),
        throwsArgumentError,
      );

      expect(
        () => service.createBeta(version: 'a' * 65, changelog: 'teste'),
        throwsArgumentError,
      );

      expect(
        () => service.createBeta(version: 'v1.0.0', changelog: 'x' * 4001),
        throwsArgumentError,
      );
    });

    test('setBetaStatus validates status choices', () async {
      final service = StaffPortalService(
        transport: (action, payload) async => {'ok': true},
      );

      expect(
        () => service.setBetaStatus(
          betaId: '11111111-2222-4333-8444-555555555555',
          status: 'invalid_status',
        ),
        throwsArgumentError,
      );
    });

    test('verifyBeta sends checklist properly', () async {
      var payloadSent = <String, dynamic>{};
      final service = StaffPortalService(
        transport: (action, payload) async {
          if (action == 'verify_beta') {
            payloadSent = payload;
            return {'ok': true};
          }
          return validOverviewJson;
        },
      );

      final result = await service.verifyBeta(
        betaId: '11111111-2222-4333-8444-555555555555',
        checklist: const BetaChecklist(launch: true, login: true, calendar: false),
      );

      expect(result.acknowledged, isTrue);
      expect(payloadSent['beta_id'], '11111111-2222-4333-8444-555555555555');
      expect(payloadSent['checklist'], {
        'launch': true,
        'login': true,
        'calendar': false,
      });
    });

    test('suggest validates title and description limits', () async {
      final service = StaffPortalService(
        transport: (action, payload) async => {'ok': true},
      );

      expect(
        () => service.suggest(title: '', description: 'desc'),
        throwsArgumentError,
      );
      expect(
        () => service.suggest(title: 't' * 201, description: 'desc'),
        throwsArgumentError,
      );
      expect(
        () => service.suggest(title: 'Título', description: 'd' * 4001),
        throwsArgumentError,
      );
    });

    test('inviteTester validates accountId', () async {
      final service = StaffPortalService(
        transport: (action, payload) async => {'ok': true},
      );

      expect(
        () => service.inviteTester(accountId: ''),
        throwsArgumentError,
      );
      expect(
        () => service.inviteTester(accountId: 'a' * 65),
        throwsArgumentError,
      );
      expect(
        () => service.inviteTester(accountId: '@aluno.teste'),
        throwsArgumentError,
      );
    });

    test('retryOutbox validates outboxId and executes retry_outbox', () async {
      var retryCalled = false;
      final service = StaffPortalService(
        transport: (action, payload) async {
          if (action == 'retry_outbox') {
            retryCalled = true;
            expect(payload['outbox_id'], '9b1deb4d-3b7d-4bad-9bdd-2b0d7b3dcb6d');
            return {'ok': true, 'status': 'sent'};
          }
          return validOverviewJson;
        },
      );

      final result = await service.retryOutbox(
        outboxId: '9b1deb4d-3b7d-4bad-9bdd-2b0d7b3dcb6d',
      );

      expect(retryCalled, isTrue);
      expect(result.acknowledged, isTrue);
    });
  });
}
