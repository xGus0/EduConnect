import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/widgets/edu_input.dart';
void main() {
 testWidgets('campo preenchido conserva nome acessível', (tester) async {
  final handle = tester.ensureSemantics();

  await tester.pumpWidget(const MaterialApp(home: Scaffold(body: EduInput(label: 'Confirmar senha', hintText: 'Repita', obscureText: true))));
  await tester.enterText(find.byType(TextField), 'senha de teste');
  expect(tester.getSemantics(find.byType(TextField)).label, contains('Confirmar senha'));
  handle.dispose();
 });
}
