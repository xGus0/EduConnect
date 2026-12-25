import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/widgets/edu_animated_icon.dart';

void main() {
  const iconNames = [
    'account-add',
    'account-alert-loop',
    'account-alert',
    'account-delete',
    'account-remove',
    'account',
    'blocks-shuffle-loading',
    'calendar-twotone',
    'clock',
    'close-square-twotone',
    'cog',
    'confirm-square-twotone',
    'downloading-loop',
    'file-document-plus-filled',
    'hazard-lights-off-loop',
    'home-md',
    'log-in',
    'log-out',
    'moon-filled-loop',
    'moon-filled-to-sunny-filled-loop-transition',
    'uploading-loop',
    'wifi-fade-loading',
  ];

  testWidgets('renders all 22 animated icons without exception', (tester) async {
    for (final icon in iconNames) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: EduAnimatedIcon(iconName: icon, size: 24),
            ),
          ),
        ),
      );
      expect(find.byType(EduAnimatedIcon), findsOneWidget);
    }
  });

  testWidgets('tap triggers replay and callback', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: EduAnimatedIcon(
              iconName: 'home-md',
              size: 24,
              onTap: () => tapped = true,
              replayOnTap: true,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byType(EduAnimatedIcon));
    await tester.pump();
    expect(tapped, isTrue);
  });

  testWidgets('respects MediaQuery disableAnimations without crashing', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: Center(
              child: EduAnimatedIcon(
                iconName: 'downloading-loop',
                loop: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(EduAnimatedIcon), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
