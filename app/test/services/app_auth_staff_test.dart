import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/services/app_auth.dart';

void main() {
  setUp(() {
    AppAuth.vault = MemorySessionVault();
    AppAuth.resetForTesting();
  });

  tearDown(() {
    AppAuth.resetForTesting();
  });

  group('AppAuth staff permissions and getters', () {
    test('developer can access staff hub even without explicit staff_roles list', () {
      AppAuth.setSessionForTesting(
        token: 'dev-token',
        account: {
          'id': 'dev-1',
          'role': 'student',
          'is_developer': true,
        },
      );
      expect(AppAuth.isDeveloper, isTrue);
      expect(AppAuth.canAccessStaffHub, isTrue);
    });

    test('school admin does NOT grant staff hub access without developer or staff role', () {
      AppAuth.setSessionForTesting(
        token: 'admin-token',
        account: {
          'id': 'admin-1',
          'role': 'admin',
          'is_developer': false,
        },
      );
      expect(AppAuth.isAdmin, isTrue);
      expect(AppAuth.isDeveloper, isFalse);
      expect(AppAuth.isProgrammer, isFalse);
      expect(AppAuth.isTester, isFalse);
      expect(AppAuth.canAccessStaffHub, isFalse);
    });

    test('student without staff_roles fails closed', () {
      AppAuth.setSessionForTesting(
        token: 'student-token',
        account: {
          'id': 'student-1',
          'role': 'student',
          'is_developer': false,
        },
      );
      expect(AppAuth.isProgrammer, isFalse);
      expect(AppAuth.isTester, isFalse);
      expect(AppAuth.canAccessStaffHub, isFalse);
    });

    test('student with tester in staff_roles gets isTester and canAccessStaffHub', () {
      AppAuth.setSessionForTesting(
        token: 'tester-token',
        account: {
          'id': 'tester-1',
          'role': 'student',
          'is_developer': false,
          'staff_roles': ['tester'],
        },
      );
      expect(AppAuth.isTester, isTrue);
      expect(AppAuth.isProgrammer, isFalse);
      expect(AppAuth.canAccessStaffHub, isTrue);
      expect(AppAuth.isAdmin, isFalse);
    });

    test('student with programmer in staff_roles gets isProgrammer and canAccessStaffHub', () {
      AppAuth.setSessionForTesting(
        token: 'prog-token',
        account: {
          'id': 'prog-1',
          'role': 'student',
          'is_developer': false,
          'staff_roles': ['programmer'],
        },
      );
      expect(AppAuth.isProgrammer, isTrue);
      expect(AppAuth.isTester, isFalse);
      expect(AppAuth.canAccessStaffHub, isTrue);
      expect(AppAuth.isAdmin, isFalse);
    });

    test('leader or teacher does NOT grant staff hub unless explicit staff role present', () {
      AppAuth.setSessionForTesting(
        token: 'leader-token',
        account: {
          'id': 'leader-1',
          'role': 'student',
          'is_leader': true,
          'is_developer': false,
        },
      );
      expect(AppAuth.isLeader, isTrue);
      expect(AppAuth.canAccessStaffHub, isFalse);

      // But leader with explicit staff_roles gets staff hub
      AppAuth.setSessionForTesting(
        token: 'leader-tester-token',
        account: {
          'id': 'leader-1',
          'role': 'student',
          'is_leader': true,
          'is_developer': false,
          'staff_roles': ['tester'],
        },
      );
      expect(AppAuth.isLeader, isTrue);
      expect(AppAuth.isTester, isTrue);
      expect(AppAuth.canAccessStaffHub, isTrue);
    });

    test('updateStaffRoles updates in-memory account and triggers changes', () {
      AppAuth.setSessionForTesting(
        token: 'student-token',
        account: {
          'id': 'student-1',
          'role': 'student',
          'is_developer': false,
        },
      );
      expect(AppAuth.canAccessStaffHub, isFalse);

      int notified = 0;
      AppAuth.changes.addListener(() => notified++);

      AppAuth.updateStaffRoles(['tester']);

      expect(AppAuth.isTester, isTrue);
      expect(AppAuth.canAccessStaffHub, isTrue);
      expect(notified, greaterThanOrEqualTo(1));
      expect(AppAuth.currentStaffRoles, ['tester']);
    });
  });
}
