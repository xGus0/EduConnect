import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/services/staff_portal.dart';
import 'package:educonnect/screens/staff/staff_hub_screen.dart';

class MockStaffPortalService extends StaffPortalService {
  Future<StaffOverview> Function()? onOverview;
  Future<StaffMutationResult> Function({required String registrationId, required bool approve})? onReviewRegistration;
  Future<StaffMutationResult> Function({required String version, required String changelog})? onCreateBeta;
  Future<StaffMutationResult> Function({required String betaId, required String status})? onSetBetaStatus;
  Future<StaffMutationResult> Function({required String betaId, required BetaChecklist checklist})? onVerifyBeta;
  Future<StaffMutationResult> Function({required String title, required String description})? onSuggest;
  Future<StaffMutationResult> Function({required String accountId})? onInviteTester;
  Future<StaffMutationResult> Function({required String outboxId})? onRetryOutbox;

  MockStaffPortalService({
    this.onOverview,
    this.onReviewRegistration,
    this.onCreateBeta,
    this.onSetBetaStatus,
    this.onVerifyBeta,
    this.onSuggest,
    this.onInviteTester,
    this.onRetryOutbox,
  });

  @override
  Future<StaffOverview> loadOverview() {
    if (onOverview != null) return onOverview!();
    throw UnimplementedError();
  }

  @override
  Future<StaffMutationResult> reviewRegistration({
    required String registrationId,
    required bool approve,
  }) {
    if (onReviewRegistration != null) {
      return onReviewRegistration!(registrationId: registrationId, approve: approve);
    }
    throw UnimplementedError();
  }

  @override
  Future<StaffMutationResult> createBeta({
    required String version,
    required String changelog,
  }) {
    if (onCreateBeta != null) {
      return onCreateBeta!(version: version, changelog: changelog);
    }
    throw UnimplementedError();
  }

  @override
  Future<StaffMutationResult> setBetaStatus({
    required String betaId,
    required String status,
  }) {
    if (onSetBetaStatus != null) {
      return onSetBetaStatus!(betaId: betaId, status: status);
    }
    throw UnimplementedError();
  }

  @override
  Future<StaffMutationResult> verifyBeta({
    required String betaId,
    required BetaChecklist checklist,
  }) {
    if (onVerifyBeta != null) {
      return onVerifyBeta!(betaId: betaId, checklist: checklist);
    }
    throw UnimplementedError();
  }

  @override
  Future<StaffMutationResult> suggest({
    required String title,
    required String description,
  }) {
    if (onSuggest != null) {
      return onSuggest!(title: title, description: description);
    }
    throw UnimplementedError();
  }

  @override
  Future<StaffMutationResult> inviteTester({
    required String accountId,
  }) {
    if (onInviteTester != null) {
      return onInviteTester!(accountId: accountId);
    }
    throw UnimplementedError();
  }

  @override
  Future<StaffMutationResult> retryOutbox({
    required String outboxId,
  }) {
    if (onRetryOutbox != null) {
      return onRetryOutbox!(outboxId: outboxId);
    }
    throw UnimplementedError();
  }
}

Widget createTestApp(Widget child) {
  return MaterialApp(
    home: child,
  );
}

void main() {
  const validUuid1 = '9b1deb4d-3b7d-4bad-9bdd-2b0d7b3dcb6d';
  const validUuid2 = '11111111-2222-4333-8444-555555555555';

  group('StaffHubScreen', () {
    testWidgets('shows loading and then displays 403 denied screen with no staff actions', (tester) async {
      final mock = MockStaffPortalService(
        onOverview: () async {
          throw const StaffPortalException(
            message: 'Acesso restrito à equipe EduConnect. Sua conta não possui permissões de staff.',
            statusCode: 403,
            isForbidden: true,
          );
        },
      );

      await tester.pumpWidget(createTestApp(StaffHubScreen(service: mock)));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.pumpAndSettle();

      expect(find.textContaining('Acesso restrito à equipe EduConnect'), findsOneWidget);
      expect(find.text('Cadastros Pendentes'), findsNothing);
      expect(find.text('Nova Versão Beta'), findsNothing);
      expect(find.text('Convidar Tester'), findsNothing);
    });

    testWidgets('shows offline state and retries on button press', (tester) async {
      var attempts = 0;
      final mock = MockStaffPortalService(
        onOverview: () async {
          attempts++;
          if (attempts == 1) {
            throw const StaffPortalException(
              message: 'Não foi possível conectar ao serviço.',
              isOffline: true,
            );
          }
          return const StaffOverview(
            roles: ['tester'],
            registrations: [],
            betas: [],
            suggestions: [],
            capabilities: StaffCapabilities(),
          );
        },
      );

      await tester.pumpWidget(createTestApp(StaffHubScreen(service: mock)));
      await tester.pumpAndSettle();

      expect(find.textContaining('Não foi possível conectar ao serviço'), findsOneWidget);
      expect(find.text('Tentar novamente'), findsOneWidget);

      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();

      expect(attempts, 2);
      expect(find.textContaining('Central da Equipe'), findsOneWidget);
    });

    testWidgets('shows malformed error state when response is corrupted', (tester) async {
      final mock = MockStaffPortalService(
        onOverview: () async {
          throw const StaffPortalException(
            message: 'Dados do painel inválidos ou corrompidos.',
            statusCode: 502,
            isMalformed: true,
          );
        },
      );

      await tester.pumpWidget(createTestApp(StaffHubScreen(service: mock)));
      await tester.pumpAndSettle();

      expect(find.textContaining('Dados do painel inválidos ou corrompidos.'), findsOneWidget);
      expect(find.text('Tentar novamente'), findsOneWidget);
    });

    testWidgets('developer view displays registrations and confirms approval dialog', (tester) async {
      var approvedCalled = false;
      final mock = MockStaffPortalService(
        onOverview: () async {
          return const StaffOverview(
            roles: ['developer'],
            registrations: [
              StaffRegistration(
                id: validUuid1,
                fullName: 'Carlos Aluno',
                username: 'carlos.aluno',
                email: 'carlos@example.com',
              ),
            ],
            betas: [],
            suggestions: [],
            capabilities: StaffCapabilities(
              canReviewRegistrations: true,
              canInviteTesters: true,
              canManageBetas: true,
            ),
          );
        },
        onReviewRegistration: ({required registrationId, required approve}) async {
          approvedCalled = true;
          expect(registrationId, validUuid1);
          expect(approve, isTrue);
          return const StaffMutationResult(
            acknowledged: true,
            overview: StaffOverview(
              roles: ['developer'],
              registrations: [],
              betas: [],
              suggestions: [],
              capabilities: StaffCapabilities(
                canReviewRegistrations: true,
                canInviteTesters: true,
                canManageBetas: true,
              ),
            ),
          );
        },
      );

      await tester.pumpWidget(createTestApp(StaffHubScreen(service: mock)));
      await tester.pumpAndSettle();

      expect(find.text('Carlos Aluno'), findsOneWidget);
      expect(find.text('Aprovar'), findsOneWidget);

      // Tap Aprovar to open confirmation dialog
      await tester.tap(find.text('Aprovar'));
      await tester.pumpAndSettle();

      // Confirm dialog should be shown
      expect(find.textContaining('Confirmar aprovação'), findsOneWidget);
      expect(find.text('Confirmar'), findsOneWidget);

      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();

      expect(approvedCalled, isTrue);
    });

    testWidgets('tester view shows testing beta with verification checklist', (tester) async {
      var verifiedCalled = false;
      BetaChecklist? receivedChecklist;

      final mock = MockStaffPortalService(
        onOverview: () async {
          return const StaffOverview(
            roles: ['tester'],
            registrations: [],
            betas: [
              StaffBeta(
                id: validUuid2,
                version: 'v1.4.0-beta.1',
                changelog: 'Testar login e calendário',
                status: 'testing',
              ),
            ],
            suggestions: [],
            capabilities: StaffCapabilities(),
          );
        },
        onVerifyBeta: ({required betaId, required checklist}) async {
          verifiedCalled = true;
          receivedChecklist = checklist;
          return const StaffMutationResult(
            acknowledged: true,
          );
        },
      );

      await tester.pumpWidget(createTestApp(StaffHubScreen(service: mock)));
      await tester.pumpAndSettle();

      expect(find.text('v1.4.0-beta.1'), findsOneWidget);
      expect(find.textContaining('Testar login e calendário'), findsOneWidget);

      // Checkboxes for checklist
      final launchFinder = find.byKey(const Key('check_launch'));
      final loginFinder = find.byKey(const Key('check_login'));
      final calendarFinder = find.byKey(const Key('check_calendar'));

      expect(launchFinder, findsOneWidget);
      expect(loginFinder, findsOneWidget);
      expect(calendarFinder, findsOneWidget);

      await tester.tap(launchFinder);
      await tester.pump();
      await tester.tap(loginFinder);
      await tester.pumpAndSettle();

      final verifyBtn = find.text('Registrar Verificação');
      expect(verifyBtn, findsOneWidget);
      await tester.ensureVisible(verifyBtn);

      await tester.tap(verifyBtn);
      await tester.pumpAndSettle();

      expect(verifiedCalled, isTrue);
      expect(receivedChecklist?.launch, isTrue);
      expect(receivedChecklist?.login, isTrue);
      expect(receivedChecklist?.calendar, isFalse);
    });

    testWidgets('preserves form content on suggestion error', (tester) async {
      final mock = MockStaffPortalService(
        onOverview: () async {
          return const StaffOverview(
            roles: ['programmer'],
            registrations: [],
            betas: [],
            suggestions: [],
            capabilities: StaffCapabilities(
              canManageBetas: true,
              canInviteTesters: true,
            ),
          );
        },
        onSuggest: ({required title, required description}) async {
          throw const StaffPortalException(message: 'Erro no servidor ao salvar sugestão');
        },
      );

      await tester.pumpWidget(createTestApp(StaffHubScreen(service: mock)));
      await tester.pumpAndSettle();

      // Find text fields for suggestion
      final titleField = find.byKey(const Key('suggestion_title_input'));
      final descField = find.byKey(const Key('suggestion_desc_input'));

      expect(titleField, findsOneWidget);
      expect(descField, findsOneWidget);

      await tester.enterText(titleField, 'Minha Nova Sugestão');
      await tester.enterText(descField, 'Conteúdo exclusivo da sugestão');
      await tester.pumpAndSettle();

      final submitBtn = find.byKey(const Key('suggestion_submit_button'));
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(find.textContaining('Erro no servidor ao salvar sugestão'), findsOneWidget);
      // Verify inputs are still preserved
      expect(find.text('Minha Nova Sugestão'), findsOneWidget);
      expect(find.text('Conteúdo exclusivo da sugestão'), findsOneWidget);
    });

    testWidgets('shows warning snackbar when mutation acknowledged but reload failed', (tester) async {
      final mock = MockStaffPortalService(
        onOverview: () async {
          return const StaffOverview(
            roles: ['programmer'],
            registrations: [],
            betas: [],
            suggestions: [],
            capabilities: StaffCapabilities(
              canInviteTesters: true,
            ),
          );
        },
        onInviteTester: ({required accountId}) async {
          return const StaffMutationResult(
            acknowledged: true,
            overview: null,
            reloadError: 'Falha ao recarregar overview',
          );
        },
      );

      await tester.pumpWidget(createTestApp(StaffHubScreen(service: mock)));
      await tester.pumpAndSettle();

      final accField = find.byKey(const Key('invite_tester_input'));
      expect(accField, findsOneWidget);

      await tester.enterText(accField, 'tester-123');
      await tester.pumpAndSettle();

      final inviteBtn = find.byKey(const Key('invite_tester_button'));
      await tester.ensureVisible(inviteBtn);
      await tester.tap(inviteBtn);
      await tester.pumpAndSettle();

      expect(find.textContaining('Ação confirmada, mas a atualização falhou'), findsOneWidget);
    });

    testWidgets('programmer view shows testing beta with verification checklist', (tester) async {
      var verifiedCalled = false;
      BetaChecklist? receivedChecklist;

      final mock = MockStaffPortalService(
        onOverview: () async {
          return const StaffOverview(
            roles: ['programmer'],
            registrations: [],
            betas: [
              StaffBeta(
                id: validUuid2,
                version: 'v1.4.0-beta.1',
                changelog: 'Testar correções',
                status: 'testing',
              ),
            ],
            suggestions: [],
            capabilities: StaffCapabilities(
              canManageBetas: true,
            ),
          );
        },
        onVerifyBeta: ({required betaId, required checklist}) async {
          verifiedCalled = true;
          receivedChecklist = checklist;
          return const StaffMutationResult(acknowledged: true);
        },
      );

      await tester.pumpWidget(createTestApp(StaffHubScreen(service: mock)));
      await tester.pumpAndSettle();

      expect(find.text('v1.4.0-beta.1'), findsOneWidget);
      // Checklist should be visible for programmer
      final launchFinder = find.byKey(const Key('check_launch'));
      expect(launchFinder, findsOneWidget);

      await tester.tap(launchFinder);
      await tester.pumpAndSettle();

      final verifyBtn = find.text('Registrar Verificação');
      expect(verifyBtn, findsOneWidget);
      await tester.ensureVisible(verifyBtn);
      await tester.tap(verifyBtn);
      await tester.pumpAndSettle();

      expect(verifiedCalled, isTrue);
      expect(receivedChecklist?.launch, isTrue);
    });

    testWidgets('createBeta closes dialog on acknowledged mutation when reload fails', (tester) async {
      var createCalled = false;
      final mock = MockStaffPortalService(
        onOverview: () async {
          return const StaffOverview(
            roles: ['programmer'],
            registrations: [],
            betas: [],
            suggestions: [],
            capabilities: StaffCapabilities(
              canManageBetas: true,
            ),
          );
        },
        onCreateBeta: ({required version, required changelog}) async {
          createCalled = true;
          return const StaffMutationResult(
            acknowledged: true,
            overview: null,
            reloadError: 'Timeout no reload',
          );
        },
      );

      await tester.pumpWidget(createTestApp(StaffHubScreen(service: mock)));
      await tester.pumpAndSettle();

      final newBetaBtn = find.text('Nova Versão Beta');
      expect(newBetaBtn, findsOneWidget);
      await tester.tap(newBetaBtn);
      await tester.pumpAndSettle();

      expect(find.text('Salvar Versão'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Versão (ex: v1.4.0-beta.1)'), 'v1.5.0');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Salvar Versão'));
      await tester.pumpAndSettle();

      expect(createCalled, isTrue);
      // Dialog should be dismissed!
      expect(find.text('Salvar Versão'), findsNothing);
      expect(find.textContaining('Ação confirmada, mas a atualização falhou'), findsOneWidget);
    });

    testWidgets('suggest clears inputs on acknowledged mutation when reload fails', (tester) async {
      var suggestCalled = false;
      final mock = MockStaffPortalService(
        onOverview: () async {
          return const StaffOverview(
            roles: ['programmer'],
            registrations: [],
            betas: [],
            suggestions: [],
            capabilities: StaffCapabilities(),
          );
        },
        onSuggest: ({required title, required description}) async {
          suggestCalled = true;
          return const StaffMutationResult(
            acknowledged: true,
            overview: null,
            reloadError: 'Timeout no reload',
          );
        },
      );

      await tester.pumpWidget(createTestApp(StaffHubScreen(service: mock)));
      await tester.pumpAndSettle();

      final titleField = find.byKey(const Key('suggestion_title_input'));
      final descField = find.byKey(const Key('suggestion_desc_input'));

      await tester.enterText(titleField, 'Sugestão importante');
      await tester.enterText(descField, 'Detalhes da sugestão');
      await tester.pumpAndSettle();

      final submitBtn = find.byKey(const Key('suggestion_submit_button'));
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(suggestCalled, isTrue);
      // Inputs must be cleared to prevent duplicate submission
      expect(find.text('Sugestão importante'), findsNothing);
      expect(find.textContaining('Ação confirmada, mas a atualização falhou'), findsOneWidget);
    });

    testWidgets('inviteTester validates @username without sending and preserves input', (tester) async {
      var inviteCalled = false;
      final mock = MockStaffPortalService(
        onOverview: () async {
          return const StaffOverview(
            roles: ['programmer'],
            registrations: [],
            betas: [],
            suggestions: [],
            capabilities: StaffCapabilities(
              canInviteTesters: true,
            ),
          );
        },
        onInviteTester: ({required accountId}) async {
          inviteCalled = true;
          return const StaffMutationResult(acknowledged: true);
        },
      );

      await tester.pumpWidget(createTestApp(StaffHubScreen(service: mock)));
      await tester.pumpAndSettle();

      final accField = find.byKey(const Key('invite_tester_input'));
      await tester.enterText(accField, '@aluno.teste');
      await tester.pumpAndSettle();

      final inviteBtn = find.byKey(const Key('invite_tester_button'));
      await tester.ensureVisible(inviteBtn);
      await tester.tap(inviteBtn);
      await tester.pumpAndSettle();

      // Service should NOT have been called
      expect(inviteCalled, isFalse);
      // Warning SnackBar indicating to remove @
      expect(find.textContaining('@'), findsWidgets);
      expect(find.textContaining('sem o prefixo "@"'), findsOneWidget);
      // Input text should be preserved (not repaired or cleared)
      expect(find.text('@aluno.teste'), findsOneWidget);
    });

    testWidgets('shows explicit Nova verificação text in beta verification checklist', (tester) async {
      final mock = MockStaffPortalService(
        onOverview: () async {
          return const StaffOverview(
            roles: ['tester'],
            registrations: [],
            betas: [
              StaffBeta(
                id: validUuid2,
                version: 'v1.4.0-beta.1',
                changelog: 'Changelog',
                status: 'testing',
              ),
            ],
            suggestions: [],
            capabilities: StaffCapabilities(),
          );
        },
      );

      await tester.pumpWidget(createTestApp(StaffHubScreen(service: mock)));
      await tester.pumpAndSettle();

      expect(find.textContaining('Nova verificação'), findsOneWidget);
    });
  });
}
