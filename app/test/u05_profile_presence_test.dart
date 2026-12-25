import 'package:educonnect/screens/profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> show(WidgetTester tester, Map<String, dynamic> summary) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: ProfileScreen(
      roomId: 'fixture-room', accountId: 'fixture-self',
      loadAttendanceSummary: ({required roomId, accountId}) async => summary,
    )));
    await tester.pumpAndSettle();
  }

  for (final summary in <Map<String, dynamic>>[
    {},
    {'is_available': false, 'total': {'aluno_aulas_total': 0}},
    {'is_available': true, 'total': {'frequencia_pct': 95}},
    {'is_available': true, 'total': {'aluno_aulas_total': -1, 'frequencia_pct': 95}},
    {'is_available': true, 'total': {'aluno_aulas_total': 4, 'frequencia_pct': double.nan}},
    {'is_available': true, 'total': {'aluno_aulas_total': 4, 'frequencia_pct': 101}},
    {'total': {'aluno_aulas_total': 0}},
    {'is_available': true, 'total': 'invalid'},
  ]) {
    testWidgets('unavailable or malformed summary is not a percentage $summary', (tester) async {
      await show(tester, summary);
      expect(find.text('Indisponível'), findsOneWidget);
      expect(find.text('Sem registros'), findsNothing);
      expect(find.byTooltip('Tentar novamente: presença'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final pct in [0, 95]) {
    testWidgets('real percentage $pct has a positive denominator', (tester) async {
      await show(tester, {'is_available': true, 'total': {'aluno_aulas_total': 20, 'frequencia_pct': pct}});
      expect(find.text('$pct%'), findsOneWidget);
      expect(find.text('Sem registros'), findsNothing);
    });
  }

  testWidgets('failed read can be retried manually without automatic requests', (tester) async {
    int calls = 0;
    await tester.pumpWidget(MaterialApp(home: ProfileScreen(
      roomId: 'fixture-room', accountId: 'fixture-self',
      loadAttendanceSummary: ({required roomId, accountId}) async {
        calls++;
        if (calls == 1) throw StateError('fixture outage');
        return {'is_available': true, 'total': {'aluno_aulas_total': 4, 'frequencia_pct': 0}};
      },
    )));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('Indisponível'), findsOneWidget);
    await tester.tap(find.byTooltip('Tentar novamente: presença'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('0%'), findsOneWidget);
  });

  testWidgets('authorized empty summary is explicitly Sem registros', (tester) async {
    await show(tester, {'is_available': true, 'total': {'aluno_aulas_total': 0, 'frequencia_pct': null}});
    expect(find.text('Sem registros'), findsOneWidget);
    expect(find.text('0%'), findsNothing);
  });
}
