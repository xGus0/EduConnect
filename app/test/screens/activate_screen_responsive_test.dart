import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/screens/activate_screen.dart';
import 'package:educonnect/theme/app_theme.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('320dp escala2 teclado reduced motion dark=$dark',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          home: const MediaQuery(
              data: MediaQueryData(
                  size: Size(320, 640),
                  textScaler: TextScaler.linear(2),
                  disableAnimations: true,
                  viewInsets: EdgeInsets.only(bottom: 240)),
              child: ActivateScreen())));
      await tester.ensureVisible(find.text('Criar Acesso'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Criar Acesso'));
      await tester.pumpAndSettle();
      expect(find.text('Informe seu ID ou nome de usuário.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
