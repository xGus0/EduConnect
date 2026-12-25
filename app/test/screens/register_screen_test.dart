import 'dart:convert';
import 'package:educonnect/screens/register_screen.dart';
import 'package:educonnect/services/student_registration.dart';
import 'package:educonnect/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  Widget buildScreen({
    StudentRegistrationService? service,
    VoidCallback? onNavigateToLogin,
  }) {
    return MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: RegisterScreen(
          service: service,
          onNavigateToLogin: onNavigateToLogin,
        ),
      ),
    );
  }

  // Helper: navega pelas 3 etapas preenchendo todos os campos
  Future<void> fillAllSteps(
    WidgetTester tester, {
    String name = 'Alex Aluno',
    String username = 'alex_fixture.quimica',
    String instId = '20242Q001',
    String email = 'alex_fixture@example.com',
    String password = 'senhaSegura123!',
    String confirm = 'senhaSegura123!',
  }) async {
    // Etapa 1 — Identidade
    await tester.enterText(find.byType(TextField).at(0), name);
    await tester.enterText(find.byType(TextField).at(1), username);
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();

    // Etapa 2 — Acesso Institucional
    await tester.enterText(find.byType(TextField).at(0), instId);
    await tester.enterText(find.byType(TextField).at(1), email);
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();

    // Etapa 3 — Senha
    await tester.enterText(find.byType(TextField).at(0), password);
    await tester.enterText(find.byType(TextField).at(1), confirm);
  }

  group('RegisterScreen Widget Tests', () {
    testWidgets('explica restrições do usuário antes de continuar', (tester) async {
      await tester.pumpWidget(buildScreen());
      expect(find.text('De 3 a 40 caracteres. Comece com uma letra sem acento. Use apenas letras sem acentos, números, ponto (.) ou underline (_). Não use espaços, ç, emojis ou outros símbolos.'), findsOneWidget);
    });
    testWidgets('cadastro respeita o fundo do tema escuro', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: AppTheme.darkTheme, home: const RegisterScreen()));
      final context = tester.element(find.byType(RegisterScreen));
      final scaffold = tester.widget<Scaffold>(find.descendant(of: find.byType(RegisterScreen), matching: find.byType(Scaffold)).first);
      expect(scaffold.backgroundColor, Theme.of(context).colorScheme.surface);
    });
    testWidgets('etapa 1 mostra cabeçalho, barra de progresso e campos de identidade', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(buildScreen());

      expect(find.text('Cadastro de Aluno'), findsOneWidget);
      // Barra de progresso: rótulo da etapa 1
      expect(find.textContaining('Passo 1 de 3'), findsOneWidget);
      // Campos da etapa 1 visíveis
      expect(find.text('Nome Completo'), findsOneWidget);
      expect(find.text('Nome de Usuário'), findsOneWidget);
      // Botão avança (não envia ainda)
      expect(find.text('Continuar'), findsOneWidget);
      // Login link presente
      expect(find.text('Já tem conta? Fazer login'), findsOneWidget);
    });

    testWidgets('avança para etapa 2 e mantém valores ao voltar', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(buildScreen());

      await tester.enterText(find.byType(TextField).at(0), 'Alex Aluno');
      await tester.enterText(find.byType(TextField).at(1), 'alex_fixture.quimica');
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();

      // Etapa 2 visível
      expect(find.textContaining('Passo 2 de 3'), findsOneWidget);
      expect(find.text('Matrícula Institucional'), findsOneWidget);
      expect(find.text('E-mail'), findsOneWidget);

      // Volta para etapa 1 — valores preservados
      await tester.tap(find.text('Voltar'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Passo 1 de 3'), findsOneWidget);
      // Controladores mantêm os valores — campo ainda preenchido
      final nameField = tester.widget<TextField>(find.byType(TextField).at(0));
      expect(nameField.controller?.text, 'Alex Aluno');
    });

    testWidgets('etapa 1 não avança com campos inválidos e mostra erro', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(buildScreen());

      // Avança sem preencher
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();

      expect(find.text('Informe seu nome completo.'), findsOneWidget);
      // Permanece na etapa 1
      expect(find.textContaining('Passo 1 de 3'), findsOneWidget);
    });

    testWidgets('validates password mismatch before calling service', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      var calls = 0;
      final mockClient = MockClient((request) async {
        calls++;
        return http.Response(jsonEncode({'ok': true, 'pending': true}), 200);
      });
      final service = StudentRegistrationService(
        baseUrl: 'https://mock.supabase.co',
        apiKey: 'test-key',
        httpClient: mockClient,
      );

      await tester.pumpWidget(buildScreen(service: service));

      await fillAllSteps(tester,
          password: 'senhaSegura123!', confirm: 'senhaDiferente456!');

      await tester.ensureVisible(find.text('Solicitar Cadastro'));
      await tester.tap(find.text('Solicitar Cadastro'));
      await tester.pumpAndSettle();

      expect(calls, 0);
      expect(find.text('As senhas não coincidem.'), findsOneWidget);
    });

    testWidgets('validates password minimum 12 characters', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      var calls = 0;
      final mockClient = MockClient((request) async {
        calls++;
        return http.Response(jsonEncode({'ok': true, 'pending': true}), 200);
      });
      final service = StudentRegistrationService(
        baseUrl: 'https://mock.supabase.co',
        apiKey: 'test-key',
        httpClient: mockClient,
      );

      await tester.pumpWidget(buildScreen(service: service));

      await fillAllSteps(tester, password: 'curta123', confirm: 'curta123');

      await tester.ensureVisible(find.text('Solicitar Cadastro'));
      await tester.tap(find.text('Solicitar Cadastro'));
      await tester.pumpAndSettle();

      expect(calls, 0);
      expect(find.text('A senha deve ter no mínimo 12 caracteres.'), findsOneWidget);
    });

    testWidgets('displays server error banner on failure', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({'error': 'Limite de tentativas excedido. Tente novamente mais tarde.'}),
          429,
          headers: {'content-type': 'application/json'},
        );
      });
      final service = StudentRegistrationService(
        baseUrl: 'https://mock.supabase.co',
        apiKey: 'test-key',
        httpClient: mockClient,
      );

      await tester.pumpWidget(buildScreen(service: service));

      await fillAllSteps(tester);

      await tester.ensureVisible(find.text('Solicitar Cadastro'));
      await tester.tap(find.text('Solicitar Cadastro'));
      await tester.pumpAndSettle();

      expect(find.text('Limite de tentativas excedido. Tente novamente mais tarde.'), findsOneWidget);
    });

    testWidgets('transitions to honest "Aguardando aprovação" on success without fake polling or auto-login', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      var navigated = false;
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({'ok': true, 'pending': true}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final service = StudentRegistrationService(
        baseUrl: 'https://mock.supabase.co',
        apiKey: 'test-key',
        httpClient: mockClient,
      );

      await tester.pumpWidget(buildScreen(
        service: service,
        onNavigateToLogin: () => navigated = true,
      ));

      await fillAllSteps(tester,
          name: 'Alex Silva',
          username: 'alex_fixture.quimica',
          instId: '20242Q001',
          email: 'alex_fixture.quimica@example.com',
          password: 'senhaSegura123!',
          confirm: 'senhaSegura123!');

      await tester.ensureVisible(find.text('Solicitar Cadastro'));
      await tester.tap(find.text('Solicitar Cadastro'));
      await tester.pumpAndSettle();

      // Honest pending approval screen
      expect(find.text('Aguardando Aprovação'), findsOneWidget);
      expect(find.textContaining('exclusivamente pelo Developer'), findsOneWidget);
      expect(find.textContaining('Marina'), findsNothing);
      expect(find.textContaining('liderança da turma'), findsNothing);
      expect(find.text('Voltar para o Login'), findsOneWidget);

      // Verify no passwords or inputs remain visible
      expect(find.byType(TextField), findsNothing);

      // Click navigate to login
      await tester.tap(find.text('Voltar para o Login'));
      await tester.pumpAndSettle();
      expect(navigated, isTrue);
    });
  });
}
