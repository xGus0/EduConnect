import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/routes.dart';
import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/screens/staff/staff_hub_screen.dart';

void main() {
  setUp(() {
    AppAuth.vault = MemorySessionVault();
    AppAuth.resetForTesting();
  });

  tearDown(() {
    AppAuth.resetForTesting();
  });

  testWidgets('student and school admin without staff role are denied /staff',
      (tester) async {
    // Student
    AppAuth.setSessionForTesting(
      token: 'student-token',
      account: {
        'id': 'student-1',
        'role': 'student',
        'is_developer': false,
      },
    );

    await tester.pumpWidget(MaterialApp.router(
      routerConfig: appRouter,
    ));
    await tester.pumpAndSettle();

    appRouter.go('/staff');
    await tester.pumpAndSettle();

    expect(find.byType(StaffHubScreen), findsNothing);

    // School admin without staff role
    AppAuth.setSessionForTesting(
      token: 'admin-token',
      account: {
        'id': 'admin-1',
        'role': 'admin',
        'is_developer': false,
      },
    );

    appRouter.go('/staff');
    await tester.pumpAndSettle();

    expect(find.byType(StaffHubScreen), findsNothing);
  });

  testWidgets('tester and developer can access /staff and load StaffHubScreen',
      (tester) async {
    // Tester
    AppAuth.setSessionForTesting(
      token: 'tester-token',
      account: {
        'id': 'tester-1',
        'role': 'student',
        'is_developer': false,
        'staff_roles': ['tester'],
      },
    );

    await tester.pumpWidget(MaterialApp.router(
      routerConfig: appRouter,
    ));
    await tester.pumpAndSettle();

    appRouter.go('/staff');
    await tester.pumpAndSettle();

    expect(find.byType(StaffHubScreen), findsOneWidget);

    // Developer
    AppAuth.setSessionForTesting(
      token: 'dev-token',
      account: {
        'id': 'dev-1',
        'role': 'admin',
        'is_developer': true,
      },
    );

    appRouter.go('/staff');
    await tester.pumpAndSettle();

    expect(find.byType(StaffHubScreen), findsOneWidget);
  });
}
