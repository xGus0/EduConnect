import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/screens/profile_screen.dart';
import 'package:educonnect/screens/home_screen.dart';

void main() {
  testWidgets('ProfileScreen does not contain fictitious 100% or 32h literals',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ProfileScreen()));
    await tester.pumpAndSettle();

    // Spec 19 Parte B1.4 & B3: Remove '100%' and '32h' hardcoded metrics
    expect(find.text('100%'), findsNothing);
    expect(find.text('32h'), findsNothing);
  });

  testWidgets('HomeScreen renders honest empty/unavailable state when no attendance summary exists',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await tester.pumpAndSettle();

    // Spec 19 Parte C2: Never 91.5%, never 54/59 invented
    expect(find.textContaining('91.5%'), findsNothing);
    expect(find.textContaining('92% Geral'), findsNothing);
    expect(find.text('54'), findsNothing);
    expect(find.text('59'), findsNothing);
  });
}
