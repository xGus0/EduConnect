import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/screens/notices_screen.dart';
import 'package:educonnect/services/app_auth.dart';

void main() {
  tearDown(AppAuth.resetForTesting);

  testWidgets('shows create first notice button when empty and opens dialog',
      (tester) async {
    AppAuth.setSessionForTesting(
      token: 'test-token',
      account: {
        'id': '90000100000001',
        'username': 'alex_fixture',
        'role': 'student',
        'is_developer': true,
      },
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NoticesScreen(
          classroomId: 'test-room-id',
          loadNotices: (_) async => [],
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Nenhum aviso publicado'), findsOneWidget);
    expect(find.byKey(const ValueKey('create-first-notice-button')),
        findsOneWidget);

    // Tap create first notice
    await tester
        .tap(find.byKey(const ValueKey('create-first-notice-button')));
    await tester.pumpAndSettle();

    expect(find.text('Novo Aviso da Turma'), findsOneWidget);
    expect(find.byKey(const ValueKey('create-notice-title-field')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('create-notice-body-field')),
        findsOneWidget);
  });
}
