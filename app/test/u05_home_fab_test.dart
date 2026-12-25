import 'package:educonnect/screens/home_screen.dart';
import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/services/home_feed.dart';
import 'package:educonnect/widgets/home_feed_carousel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final dark in [false, true]) {
    for (final scale in [1.0, 1.5]) {
      testWidgets('Destaques date clears FAB at 360dp dark=$dark scale=$scale',
          (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(AppAuth.resetForTesting);
        AppAuth.setSessionForTesting(token: 'fixture-token', account: {
          'id': 'fixture-admin',
          'role': 'admin',
          'name': 'Fixture'
        });
        await tester.pumpWidget(MaterialApp(
          theme:
              ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
          home: MediaQuery(
              data: MediaQueryData(
                  size: const Size(360, 640),
                  textScaler: TextScaler.linear(scale),
                  disableAnimations: true),
              child: HomeScreen(
                  curateFeed: (items) => items,
                  loadRooms: () async => [],
                  loadFeed: (_) async => [
                        HomeFeedItem(
                            id: 'fixture-item',
                            title: 'Material de estudo',
                            body: 'Conteúdo',
                            kind: HomeFeedKind.material,
                            createdAt: DateTime(2026, 1, 10)),
                      ])),
        ));
        await tester.pumpAndSettle();
        final scroll = tester.state<ScrollableState>(find
            .descendant(
                of: find.byType(ListView).first,
                matching: find.byType(Scrollable))
            .first);
        scroll.position.jumpTo(scroll.position.maxScrollExtent);
        await tester.pumpAndSettle();
        final fab = find.byWidgetPredicate(
            (w) => w is FloatingActionButton && w.heroTag == 'role-main-fab');
        final card = tester.getRect(find.byType(HomeFeedCarousel));
        expect(card.bottom, lessThanOrEqualTo(tester.getRect(fab).top - 8));
        expect(find.text('10/01/2026'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
