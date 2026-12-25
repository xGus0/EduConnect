import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/routes.dart';
import 'package:educonnect/screens/subject_detail_screen.dart';
import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/services/room_catalog.dart';
import 'package:educonnect/services/home_feed.dart';
import 'package:educonnect/widgets/home_feed_carousel.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const portuguesUuid = 'ab0bdcdd-5fd0-4291-b1bf-2b3c6881b661';
  const quimicaRoomId = 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c';

  setUp(() {
    AppAuth.httpClient = MockClient((_) async => http.Response('{"rooms":[]}', 200));
    AppAuth.setSessionForTesting(
      token: 'valid-test-token',
      account: {
        'id': 'gustavo-id',
        'role': 'student',
        'name': 'Gustavo',
        'is_developer': true,
      },
    );
  });

  tearDown(() {
    AppAuth.httpClient?.close();
    AppAuth.httpClient = null;
    AppAuth.resetForTesting();
  });

  group('Home Feed Card to SubjectDetailScreen Regression', () {
    test('RoomCatalog.roomIdForSubject resolves canonical UUID to Quimica room', () async {
      final roomId = await RoomCatalog.roomIdForSubject(portuguesUuid);
      expect(roomId, quimicaRoomId);
    });

    test('RoomCatalog.subject resolves canonical UUID to full Subject metadata', () async {
      final subject = await RoomCatalog.subject(portuguesUuid);
      expect(subject, isNotNull);
      expect(subject!.name, 'LÍNGUA PORTUGUESA II');
      expect(subject.teacherName, 'Profª. Maria do Socorro Abreu');
    });

    testWidgets('tapping recent material in HomeFeedCarousel opens SubjectDetailScreen with correct title and teacher', (tester) async {
      final router = GoRouter(routes: [
        GoRoute(path: '/', builder: (context, state) => const Scaffold(
          body: HomeFeedCarousel(items: [HomeFeedItem(
            id: 'test-material', title: 'Material de teste', body: '',
            kind: HomeFeedKind.material, roomId: quimicaRoomId,
            subjectId: portuguesUuid,
          )]),
        )),
        GoRoute(path: '/subject/:subjectId', builder: (_, state) {
          expect(state.uri.queryParameters['roomId'], quimicaRoomId);
          return SubjectDetailScreen(
            subjectId: state.pathParameters['subjectId']!,
            roomId: state.uri.queryParameters['roomId'],
            loadSubject: RoomCatalog.subject,
            materials: const [], scheduleItems: const [],
          );
        }),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Abrir disciplina'));
      await tester.pumpAndSettle();

      expect(find.byType(SubjectDetailScreen), findsOneWidget);
      expect(find.text('LÍNGUA PORTUGUESA II'), findsWidgets);
      expect(find.text('Profª. Maria do Socorro Abreu'), findsWidgets);
      // Must NOT display empty generic title "Disciplina"
      expect(find.text('Disciplina'), findsNothing);
    });

    testWidgets('navigating directly to canonical UUID route resolves subject title and does not fall back to generic Disciplina', (tester) async {
      await tester.pumpWidget(MaterialApp.router(
        routerConfig: appRouter,
      ));

      appRouter.go('/subject/$portuguesUuid');
      await tester.pumpAndSettle();

      expect(find.byType(SubjectDetailScreen), findsOneWidget);
      expect(find.text('LÍNGUA PORTUGUESA II'), findsWidgets);
      expect(find.text('Disciplina'), findsNothing);
    });
  });
}
