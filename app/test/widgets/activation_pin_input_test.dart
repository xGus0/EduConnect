import 'package:educonnect/widgets/activation_pin_input.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'four visual slots show focus and scale at 320 without duplicate input semantics',
      (tester) async {
    final controller = TextEditingController(text: '00');
    addTearDown(controller.dispose);
    final semantics = tester.ensureSemantics();

    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
      data: const MediaQueryData(
          size: Size(320, 640), textScaler: TextScaler.linear(2)),
      child: Scaffold(body: ActivationPinInput(controller: controller)),
    )));
    expect(find.text('Código de verificação'), findsOneWidget);
    expect(find.text('Código de 4 dígitos'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      expect(find.byKey(ValueKey('activation-pin-slot-$i')), findsOneWidget);
    }
    expect(find.byType(EditableText), findsOneWidget);
    expect(tester.getSemantics(find.byType(TextField)).getSemanticsData().label,
        contains('Código de verificação'));
    await tester.tap(find.byType(TextField));
    await tester.pump();
    final slot = tester
        .widget<Container>(find.byKey(const ValueKey('activation-pin-slot-2')));
    expect((slot.decoration as BoxDecoration).border!.top.width, 2);
    controller.text = '0012';
    await tester.pump();
    expect(find.text('0'), findsNWidgets(2));
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.textContaining('validado'), findsNothing);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('disabled field cannot gain focus', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ActivationPinInput(controller: controller, enabled: false))));
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isFalse);
  });
  testWidgets(
      'one editable OTP field preserves zeros and filters pasted ASCII digits',
      (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: ActivationPinInput(controller: controller))));
    expect(find.byType(TextField), findsOneWidget);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.autofillHints, contains(AutofillHints.oneTimeCode));
    await tester.enterText(find.byType(TextField), '00a1٢2345');
    expect(controller.text, '0012');
    await tester.enterText(find.byType(TextField), '001');
    expect(controller.text, '001');
    await tester.enterText(find.byType(TextField), '');
    expect(controller.text, isEmpty);
  });
}
