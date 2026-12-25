import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/widgets/role_speed_dial.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

void main() {
  setUp(() {
    AppAuth.resetForTesting();
  });

  tearDown(() {
    AppAuth.resetForTesting();
  });

  for (final role in ['student', 'teacher', 'admin']) {
    testWidgets('$role cannot create a class even with a callback',
        (tester) async {
      AppAuth.setSessionForTesting(
          token: 'test', account: {'id': role, 'role': role});
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
        floatingActionButton: RoleSpeedDial(onCreateRoom: () {}),
      )));
      if (role == 'student') {
        expect(find.byType(FloatingActionButton), findsNothing);
      } else {
        await tester.tap(find.byTooltip('Ações'));
        await tester.pumpAndSettle();
        expect(find.text('Criar Turma'), findsNothing);
      }
    });
  }

  testWidgets('developer retains creation and contextual callbacks',
      (tester) async {
    AppAuth.setSessionForTesting(token: 'test', account: {
      'id': 'developer',
      'role': 'admin',
      'is_developer': true,
    });
    var created = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      floatingActionButton: RoleSpeedDial(
        onCreateRoom: () => created++,
        onAddMaterial: () {},
        onSendAnnouncement: () {},
        onNotifyStudent: () {},
      ),
    )));
    await tester.tap(find.byTooltip('Ações'));
    await tester.pumpAndSettle();
    for (final label in [
      'Adicionar Material',
      'Enviar Aviso',
      'Notificar Aluno'
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.text('Criar Turma'));
    await tester.pumpAndSettle();
    expect(created, 1);
  });

  group('RoleSpeedDial widget tests', () {
    testWidgets('shows shield icon and admin actions for admin user',
        (tester) async {
      AppAuth.setSessionForTesting(
        token: 'admin-token',
        account: {
          'id': 'admin-1',
          'role': 'admin',
          'name': 'Admin User',
          'is_developer': false,
        },
      );

      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      bool attendanceTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            floatingActionButton: RoleSpeedDial(
              onAttendance: () => attendanceTapped = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Main FAB should show shieldCheck icon for admin
      expect(find.byIcon(LucideIcons.shieldCheck), findsOneWidget);

      // Tap main FAB to expand
      await tester.tap(find.byIcon(LucideIcons.shieldCheck));
      await tester.pumpAndSettle();

      // Should show actions
      expect(find.text('Fazer Frequência'), findsOneWidget);
      expect(find.text('Painel Administrativo'), findsNothing);
      expect(find.text('Central da Equipe'), findsNothing);
      expect(find.text('Adicionar Material'), findsNothing);
      expect(find.text('Enviar Aviso'), findsNothing);
      expect(find.text('Notificar Aluno'), findsNothing);
      // Removido em 29/10/2026: aluno entra por solicitação e aprovação no portal.
      expect(find.text('Adicionar Aluno'), findsNothing);
      expect(find.text('Criar Turma'), findsNothing);
      expect(find.text('Admin'), findsNothing); // Badge

      // Every action icon must stay in the same right-hand column as the FAB.
      final mainRect = tester.getRect(find.byWidgetPredicate(
        (w) => w is FloatingActionButton && w.heroTag == 'role-main-fab',
      ));
      for (final label in ['Fazer Frequência']) {
        final actionRect = tester.getRect(find.byWidgetPredicate(
          (w) => w is FloatingActionButton && w.heroTag == 'dial-$label',
        ));
        expect(actionRect.center.dx, closeTo(mainRect.center.dx, 1));
        expect(
            tester.getRect(find.text(label)).right, lessThan(actionRect.left));
      }

      // Tap on Fazer Frequência
      await tester.tap(find.text('Fazer Frequência'));
      await tester.pumpAndSettle();
      expect(attendanceTapped, isTrue);
    });

    testWidgets('shows zap icon and hides Criar Turma for leader user',
        (tester) async {
      AppAuth.setSessionForTesting(
        token: 'leader-token',
        account: {
          'id': 'leader-1',
          'role': 'student',
          'is_leader': true,
          'name': 'Líder da Turma',
        },
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            floatingActionButton: RoleSpeedDial(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Main FAB should show zap icon for leader
      expect(find.byIcon(LucideIcons.zap), findsOneWidget);

      // Tap main FAB to expand
      await tester.tap(find.byIcon(LucideIcons.zap));
      await tester.pumpAndSettle();

      // Should show leader actions
      expect(find.text('Fazer Frequência'), findsOneWidget);
      expect(find.text('Adicionar Material'), findsNothing);
      expect(find.text('Enviar Aviso'), findsNothing);
      expect(find.text('Notificar Aluno'), findsNothing);

      // Criar Turma must NOT be present for leader
      expect(find.text('Criar Turma'), findsNothing);
    });

    testWidgets('shows graduationCap icon for teacher user', (tester) async {
      AppAuth.setSessionForTesting(
        token: 'teacher-token',
        account: {
          'id': 'teacher-1',
          'role': 'teacher',
          'name': 'Prof. Carlos',
        },
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            floatingActionButton: RoleSpeedDial(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Main FAB should show graduationCap icon for teacher
      expect(find.byIcon(LucideIcons.graduationCap), findsOneWidget);

      // Tap main FAB to expand
      await tester.tap(find.byIcon(LucideIcons.graduationCap));
      await tester.pumpAndSettle();

      // Context-free teacher must not be offered the guarded admin route.
      expect(find.text('Fazer Frequência'), findsOneWidget);
      expect(find.text('Adicionar Material'), findsNothing);
      expect(find.text('Enviar Aviso'), findsNothing);
      expect(find.text('Notificar Aluno'), findsNothing);
      expect(find.text('Adicionar Aluno'), findsNothing);

      // Criar Turma must NOT be present for teacher
      expect(find.text('Criar Turma'), findsNothing);
      expect(find.text('Painel Administrativo'), findsNothing);
      expect(find.text('Central da Equipe'), findsNothing);
    });

    testWidgets('shows sparkles icon and only Central da Equipe for tester without admin/school role',
        (tester) async {
      AppAuth.setSessionForTesting(
        token: 'tester-token',
        account: {
          'id': 'tester-1',
          'role': 'student',
          'name': 'Tester Beta',
          'staff_roles': ['tester'],
        },
      );

      var staffTapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            floatingActionButton: RoleSpeedDial(
              onStaffHub: () => staffTapped = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Main FAB should show sparkles icon for tester
      expect(find.byIcon(LucideIcons.sparkles), findsOneWidget);

      await tester.tap(find.byIcon(LucideIcons.sparkles));
      await tester.pumpAndSettle();

      expect(find.text('Central da Equipe'), findsOneWidget);
      expect(find.text('Painel Administrativo'), findsNothing);
      expect(find.text('Fazer Frequência'), findsNothing);
      expect(find.text('Criar Turma'), findsNothing);

      await tester.tap(find.text('Central da Equipe'));
      await tester.pumpAndSettle();
      expect(staffTapped, isTrue);
    });

    testWidgets(
        'developer sees Central da Equipe and no admin panel or inert Criar Turma',
        (tester) async {
      AppAuth.setSessionForTesting(
        token: 'dev-token',
        account: {
          'id': 'dev-1',
          'role': 'admin',
          'name': 'Gustavo Dev',
          'is_developer': true,
        },
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            floatingActionButton: RoleSpeedDial(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(LucideIcons.shieldCheck), findsOneWidget);

      await tester.tap(find.byIcon(LucideIcons.shieldCheck));
      await tester.pumpAndSettle();

      expect(find.text('Painel Administrativo'), findsNothing);
      expect(find.text('Central da Equipe'), findsOneWidget);
      expect(find.text('Criar Turma'), findsNothing);
      expect(find.text('Fazer Frequência'), findsOneWidget);
    });
  });
}
