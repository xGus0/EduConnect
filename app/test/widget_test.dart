// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:educonnect/app.dart';
import 'dart:async';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/screens/activate_screen.dart';
import 'package:educonnect/screens/login_screen.dart';
import 'package:educonnect/screens/register_screen.dart';
import 'package:educonnect/routes.dart';
import 'package:educonnect/theme/app_theme.dart';
import 'package:educonnect/theme/theme_controller.dart';
import 'package:educonnect/widgets/edu_input.dart';
import 'package:educonnect/widgets/edu_button.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    // No server session is created by these UI tests.
  });

  testWidgets('EduConnect login opens password recovery screen',
      (tester) async {
    await tester.pumpWidget(const EduConnectApp());
    await tester.pumpAndSettle(const Duration(seconds: 3));
    expect(find.text('Esqueceu a senha?'), findsOneWidget);
    await tester.ensureVisible(find.text('Esqueceu a senha?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Esqueceu a senha?'));
    await tester.pumpAndSettle();
    expect(find.text('Recuperar senha'), findsOneWidget);
    expect(find.text('ID, usuário ou e-mail'), findsOneWidget);
    expect(find.text('Enviar código'), findsOneWidget);
    expect(find.textContaining('ainda não está disponível'), findsNothing);
    await tester.tap(find.text('Voltar para entrar'));
    await tester.pumpAndSettle();
    expect(find.text('ID, usuário ou e-mail'), findsOneWidget);
    expect(find.text('Ex: alex_fixture ou marina_fixture'), findsNothing);
  });

  testWidgets(
      'First access opens registration without a PIN or classroom code',
      (tester) async {
    await tester.pumpWidget(const EduConnectApp());
    appRouter.go('/login');
    await tester.pumpAndSettle(const Duration(seconds: 3));
    await tester.ensureVisible(find.text('Solicitar cadastro'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Solicitar cadastro'));
    await tester.pumpAndSettle();
    expect(find.byType(RegisterScreen), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.textContaining('Passo 1 de 3'), findsOneWidget);
    expect(find.text('Código de verificação'), findsNothing);
    expect(find.text('Código de 4 dígitos'), findsNothing);
    expect(find.text('Código da Turma'), findsNothing);
    expect(find.text('Entrar na Turma'), findsNothing);
  });

  test('Login translates a network SocketException into a useful message',
      () async {
    await expectLater(
      AppAuth.readResponse(
          () async => throw const SocketException('Network unreachable')),
      throwsA(isA<AuthFailure>().having(
          (failure) => failure.message, 'message', contains('conexão'))),
    );
  });

  test('Login preserves a server validation error from a JSON response',
      () async {
    await expectLater(
      AppAuth.readResponse(
          () async => http.Response('{"error":"Conta pendente"}', 403)),
      throwsA(isA<AuthFailure>()
          .having((failure) => failure.message, 'message', 'Conta pendente')),
    );
  });

  testWidgets('Activation explains minimum password length and code lockout',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme,
      home: ActivateScreen(
          activate: (
              {required identifier,
              required verificationCode,
              required password}) async {}),
    ));
    expect(find.textContaining('12 caracteres'), findsWidgets);
    expect(find.textContaining('três tentativas'), findsOneWidget);
  });

  testWidgets('Activation shows progress and prevents duplicate requests',
      (tester) async {
    final pending = Completer<void>();
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: ActivateScreen(activate: (
          {required identifier, required verificationCode, required password}) {
        calls++;
        return pending.future;
      }),
    ));
    await tester.enterText(find.byType(TextField).at(0), 'aluno.teste');
    await tester.enterText(find.byType(TextField).at(1), '0123');
    await tester.enterText(find.byType(TextField).at(2), 'UmaSenhaForte123');
    await tester.enterText(find.byType(TextField).at(3), 'UmaSenhaForte123');
    await tester.ensureVisible(find.text('Criar Acesso').last);
    await tester.tap(find.text('Criar Acesso').last);
    await tester.pump();
    expect(calls, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    final action = tester.widget<EduButton>(find.byType(EduButton).first);
    expect(action.isLoading, isTrue);
    expect(action.onPressed, isNull);
    pending.completeError(const AuthFailure('Convite expirado'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Convite expirado'), findsOneWidget);
    expect(find.text('aluno.teste'), findsOneWidget);
    expect(tester.widget<EduButton>(find.byType(EduButton).first).isLoading,
        isFalse);
  });

  testWidgets(
      'System theme follows device, with dark startup while preferences load',
      (tester) async {
    final controller = ThemeController();
    expect(controller.themeMode, ThemeMode.dark);
    await controller.load();
    expect(controller.choice, ThemeChoice.system);
    expect(controller.themeMode, ThemeMode.system);
    await controller.setChoice(ThemeChoice.light);
    final restored = ThemeController();
    await restored.load();
    expect(restored.choice, ThemeChoice.light);
  });

  testWidgets(
      'Login shows bigger illustration and all actions without scrolling at phone size',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: const MediaQuery(
        data: MediaQueryData(padding: EdgeInsets.only(top: 24, bottom: 24)),
        child: LoginScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    final artwork = find.byKey(const ValueKey('login-student-artwork'));
    expect(tester.getSize(artwork).height, greaterThan(130));
    expect(find.text('Esqueceu a senha?'), findsOneWidget);
    expect(find.text('Solicitar cadastro'), findsOneWidget);
    final scroll = tester.widget<Scrollable>(find.byType(Scrollable).first);
    // The full login fits within the initial viewport.
    expect(scroll.controller?.position.maxScrollExtent ?? 0, 0);
    expect(tester.getBottomRight(find.text('Solicitar cadastro')).dy, lessThan(640));
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('Login fields follow $mode theme', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: mode,
        home: const LoginScreen(),
      ));
      final scheme = mode == ThemeMode.light
          ? AppTheme.lightTheme.colorScheme
          : AppTheme.darkTheme.colorScheme;
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
      expect(scaffold.backgroundColor, scheme.surface);
      expect(find.byType(EduInput), findsNWidgets(2));
      final artwork = find.byKey(const ValueKey('login-student-artwork'));
      expect(artwork, findsOneWidget);
      expect(
          tester.widget<Image>(artwork).image,
          isA<AssetImage>().having((value) => value.assetName, 'assetName',
              'assets/garoto_login.png'));
      expect(find.text('Acesso do Aluno'), findsOneWidget);
      expect(find.text('Solicitar cadastro'), findsOneWidget);
      expect(find.byKey(const ValueKey('login-submit')), findsOneWidget);
      final fields =
          tester.widgetList<TextField>(find.byType(TextField)).toList();
      expect(fields, hasLength(2));
      final fill = mode == ThemeMode.light
          ? AppTheme.lightTheme.inputDecorationTheme.fillColor
          : AppTheme.darkTheme.inputDecorationTheme.fillColor;
      for (final field in fields) {
        expect(field.decoration!.fillColor, fill);
        expect(field.style!.color, scheme.onSurface);
      }
      expect(
          tester.widget<Text>(find.text('ID, usuário ou e-mail')).style!.color,
          scheme.onSurfaceVariant);
      expect(tester.widget<Text>(find.text('Senha')).style!.color,
          scheme.onSurfaceVariant);
    });
  }
}
