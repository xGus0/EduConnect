import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/screens/attendance_screen.dart';

void main() {
  testWidgets('não simula alunos sem uma fonte autorizada', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AttendanceScreen()));
    await tester.pumpAndSettle();
    expect(
        find.byWidgetPredicate((w) =>
            w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.startsWith('status-btn-')),
        findsNothing);
    expect(find.textContaining('Matrícula'), findsNothing);
    expect(find.textContaining('matrícula'), findsNothing);
    expect(find.textContaining('2026104100'), findsNothing);
    expect(find.textContaining('No App'), findsNothing);
    expect(find.textContaining('Sem App'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
