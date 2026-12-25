import 'package:educonnect/screens/activate_screen.dart';
import 'package:educonnect/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final invalid in [true, false]) {
    testWidgets(
        'valida código incompleto ou limite UTF8 antes de enviar: $invalid',
        (tester) async {
      var calls = 0;
      await tester.pumpWidget(MaterialApp(home: ActivateScreen(activate: (
          {required identifier,
          required verificationCode,
          required password}) async {
        calls++;
      })));
      await tester.enterText(find.byType(TextField).at(0), 'aluno.teste');
      await tester.enterText(
          find.byType(TextField).at(1), invalid ? '12' : '0123');
      final password =
          invalid ? 'uma frase de teste' : List.filled(37, 'á').join();
      await tester.enterText(find.byType(TextField).at(2), password);
      await tester.enterText(find.byType(TextField).at(3), password);
      await tester.ensureVisible(find.text('Criar Acesso'));
      await tester.tap(find.text('Criar Acesso'));
      await tester.pump();
      expect(calls, 0);
      expect(
          find.text(invalid
              ? 'Informe os 4 dígitos do convite.'
              : 'A senha excede o limite de 72 bytes. Reduza o tamanho.'),
          findsOneWidget);
    });
  }
  testWidgets('senha curta não consome tentativa no servidor', (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(home: ActivateScreen(activate: (
        {required identifier,
        required verificationCode,
        required password}) async {
      calls++;
    })));
    await tester.enterText(find.byType(TextField).at(0), 'aluno.teste');
    await tester.enterText(find.byType(TextField).at(1), '0123');
    await tester.enterText(find.byType(TextField).at(2), 'curta');
    await tester.enterText(find.byType(TextField).at(3), 'curta');
    await tester.ensureVisible(find.text('Criar Acesso'));
    await tester.tap(find.text('Criar Acesso'));
    await tester.pump();
    expect(calls, 0);
    expect(find.text('Use pelo menos 12 caracteres na senha.'), findsOneWidget);
  });
  testWidgets('não envia formulário vazio ao serviço', (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(home: ActivateScreen(activate: (
        {required identifier,
        required verificationCode,
        required password}) async {
      calls++;
    })));
    await tester.ensureVisible(find.text('Criar Acesso'));
    await tester.tap(find.text('Criar Acesso'));
    await tester.pump();
    expect(calls, 0);
    expect(find.text('Informe seu ID ou nome de usuário.'), findsOneWidget);
  });
  testWidgets('boas-vindas integra orientação e ajuda sem contato pessoal',
      (tester) async {
    tester.view.physicalSize = const Size(600, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
        MaterialApp(theme: AppTheme.darkTheme, home: const ActivateScreen()));
    expect(find.text('Seu primeiro passo no EduConnect'), findsOneWidget);
    expect(find.textContaining('O comprimento não garante'), findsOneWidget);
    await tester.ensureVisible(find.text('Precisa de ajuda com o convite?'));
    await tester.tap(find.text('Precisa de ajuda com o convite?'));
    await tester.pumpAndSettle();
    expect(find.text('contato@gusdev.online'), findsOneWidget);
    expect(find.textContaining('Marina'), findsNothing);
  });
  testWidgets('confirma senha antes de enviar e mantém dados', (tester) async {
    tester.view.physicalSize = const Size(600, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: ActivateScreen(activate: (
            {required identifier,
            required verificationCode,
            required password}) async {
          calls++;
        })));
    expect(find.text('Confirmar senha'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(0), 'aluno.teste');
    await tester.enterText(find.byType(TextField).at(1), '0123');
    await tester.enterText(
        find.byType(TextField).at(2), 'frase longa de teste');
    await tester.enterText(find.byType(TextField).at(3), 'diferente');
    await tester.ensureVisible(find.text('Criar Acesso').last);
    await tester.tap(find.text('Criar Acesso').last);
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.text('As senhas não coincidem.'), findsOneWidget);
    expect(find.text('aluno.teste'), findsOneWidget);
  });
}
