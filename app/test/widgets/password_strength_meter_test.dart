import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/widgets/password_strength_meter.dart';

void main() {
  testWidgets('orienta por comprimento sem prometer segurança', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: PasswordStrengthMeter(password: 'curta'))));
    expect(find.text('Use pelo menos 12 caracteres'), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body:
                PasswordStrengthMeter(password: 'uma frase longa e pessoal'))));
    expect(find.text('Comprimento recomendado'), findsOneWidget);
    expect(find.textContaining('não garante'), findsOneWidget);
  });
}
