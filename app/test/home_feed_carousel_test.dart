import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:educonnect/models/classroom.dart';
import 'package:educonnect/screens/home_screen.dart';
import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/services/app_version.dart';
import 'package:educonnect/services/home_feed.dart';
import 'package:educonnect/widgets/home_feed_carousel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppAuth.resetForTesting();
  });

  tearDown(() {
    AppAuth.resetForTesting();
  });

  testWidgets('cards não exibem ponto decorativo no rodapé', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: HomeFeedCarousel(items: [
      HomeFeedItem(id: 'notice-dot', title: 'Aviso', body: 'Conteúdo', kind: HomeFeedKind.notice, createdAt: DateTime.now()),
    ]))));
    expect(find.byWidgetPredicate((widget) => widget is Container &&
      widget.decoration is BoxDecoration &&
      (widget.decoration as BoxDecoration).shape == BoxShape.circle &&
      widget.constraints?.maxWidth == 5), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('HomeFeed Highlights Curation - Unit Tests', () {
    final now = DateTime.utc(2026, 10, 27, 12, 0, 0);

    test('curateHighlights strictly limits to at most 5 items from 12 inputs', () {
      final items = List.generate(
        12,
        (i) => HomeFeedItem(
          id: 'act-$i',
          title: 'Atividade $i',
          body: 'Corpo $i',
          kind: HomeFeedKind.material,
          createdAt: now.subtract(Duration(days: i % 5)),
        ),
      );

      final curated = HomeFeed.curateHighlights(items: items, now: now, maxItems: 5);
      expect(curated.length, 5);
    });

    test('curateHighlights excludes activities older than 7 days', () {
      final items = [
        HomeFeedItem(
          id: 'recent-1',
          title: 'Recent 1 day',
          body: '',
          kind: HomeFeedKind.material,
          createdAt: now.subtract(const Duration(days: 1)),
        ),
        HomeFeedItem(
          id: 'recent-6',
          title: 'Recent 6 days',
          body: '',
          kind: HomeFeedKind.material,
          createdAt: now.subtract(const Duration(days: 6)),
        ),
        HomeFeedItem(
          id: 'boundary-7',
          title: 'Boundary 7 days',
          body: '',
          kind: HomeFeedKind.material,
          createdAt: now.subtract(const Duration(days: 7)),
        ),
        HomeFeedItem(
          id: 'old-8',
          title: 'Old 8 days',
          body: '',
          kind: HomeFeedKind.material,
          createdAt: now.subtract(const Duration(days: 8)),
        ),
        HomeFeedItem(
          id: 'old-30',
          title: 'Old 30 days',
          body: '',
          kind: HomeFeedKind.material,
          createdAt: now.subtract(const Duration(days: 30)),
        ),
      ];

      final curated = HomeFeed.curateHighlights(
        items: items,
        now: now,
        includeAppUpdate: false,
      );

      final ids = curated.map((e) => e.id).toList();
      expect(ids, contains('recent-1'));
      expect(ids, contains('recent-6'));
      expect(ids, contains('boundary-7'));
      expect(ids, isNot(contains('old-8')));
      expect(ids, isNot(contains('old-30')));
    });

    test('curateHighlights strictly rejects items without dates (no assumed recency)', () {
      final items = [
        const HomeFeedItem(
          id: 'undated',
          title: 'Material sem data',
          body: '',
          kind: HomeFeedKind.material,
          createdAt: null,
        ),
        HomeFeedItem(
          id: 'dated',
          title: 'Material com data',
          body: '',
          kind: HomeFeedKind.material,
          createdAt: now.subtract(const Duration(days: 2)),
        ),
      ];

      final curated = HomeFeed.curateHighlights(
        items: items,
        now: now,
        includeAppUpdate: false,
      );

      expect(curated.length, 1);
      expect(curated.single.id, 'dated');
    });

    test('curateHighlights dedupes items by ID without duplicates', () {
      final items = [
        HomeFeedItem(
          id: 'dup-1',
          title: 'Aviso duplicado',
          body: '',
          kind: HomeFeedKind.notice,
          createdAt: now,
        ),
        HomeFeedItem(
          id: 'dup-1',
          title: 'Aviso duplicado repetido',
          body: '',
          kind: HomeFeedKind.notice,
          createdAt: now,
        ),
      ];

      final curated = HomeFeed.curateHighlights(
        items: items,
        now: now,
        includeAppUpdate: false,
      );

      expect(curated.length, 1);
      expect(curated.single.id, 'dup-1');
    });

    test('curateHighlights respects priority notice > material > update and newest date within group', () {
      final noticeOld = HomeFeedItem(
        id: 'notice-old',
        title: 'Aviso Antigo',
        body: '',
        kind: HomeFeedKind.notice,
        createdAt: now.subtract(const Duration(days: 5)),
      );
      final noticeNew = HomeFeedItem(
        id: 'notice-new',
        title: 'Aviso Novo',
        body: '',
        kind: HomeFeedKind.notice,
        createdAt: now.subtract(const Duration(days: 1)),
      );
      final actOld = HomeFeedItem(
        id: 'act-old',
        title: 'Atividade Antiga',
        body: '',
        kind: HomeFeedKind.material,
        createdAt: now.subtract(const Duration(days: 4)),
      );
      final actNew = HomeFeedItem(
        id: 'act-new',
        title: 'Atividade Nova',
        body: '',
        kind: HomeFeedKind.material,
        createdAt: now.subtract(const Duration(hours: 2)),
      );
      final updateItem = HomeFeedItem(
        id: 'update-1',
        title: 'Atualização',
        body: '',
        kind: HomeFeedKind.update,
        createdAt: now,
      );

      final curated = HomeFeed.curateHighlights(
        items: [actOld, updateItem, noticeOld, actNew, noticeNew],
        now: now,
        includeAppUpdate: false,
      );

      expect(curated.map((e) => e.id).toList(), [
        'notice-new',
        'notice-old',
        'act-new',
        'act-old',
        'update-1',
      ]);
    });

    test('pinned notice is ordered before unpinned notice', () {
      final regular = HomeFeedItem(
        id: 'regular',
        title: 'Regular',
        body: '',
        kind: HomeFeedKind.notice,
        createdAt: now,
        isPinned: false,
      );
      final pinned = HomeFeedItem(
        id: 'pinned',
        title: 'Fixado',
        body: '',
        kind: HomeFeedKind.notice,
        createdAt: now.subtract(const Duration(days: 2)),
        isPinned: true,
      );

      final curated = HomeFeed.curateHighlights(
        items: [regular, pinned],
        now: now,
        includeAppUpdate: false,
      );

      expect(curated.first.id, 'pinned');
      expect(curated.last.id, 'regular');
    });

    test('strict date parsing parses ISO8601 and DD/MM/YYYY and rejects invalid', () {
      expect(HomeFeed.parseDateStrict('2026-10-24T12:00:00Z'), isNotNull);
      expect(HomeFeed.parseDateStrict('22/10/2026'), DateTime.utc(2026, 10, 22));
      expect(HomeFeed.parseDateStrict('31/02/2026'), isNull); // 31 Feb is invalid
      expect(HomeFeed.parseDateStrict(''), isNull);
      expect(HomeFeed.parseDateStrict(null), isNull);
      expect(HomeFeed.parseDateStrict('invalid-string'), isNull);
    });

    test('empty feed with includeAppUpdate false returns empty curated highlights', () {
      final curated = HomeFeed.curateHighlights(items: const [], includeAppUpdate: false);
      expect(curated, isEmpty);
    });

    test('empty feed includes version update highlight when release notes exist', () {
      final curated = HomeFeed.curateHighlights(items: const []);
      expect(curated, hasLength(1));
      expect(curated.first.kind, HomeFeedKind.update);
      expect(curated.first.id, contains('app_update'));
    });
  });

  group('Home Feed Carousel & Screen Widget Tests', () {
    const testRoom = Classroom(
      id: 'room-quimica',
      name: '2 Química',
      period: 'Manhã',
      studentCount: 30,
      accentColor: Colors.teal,
      teacherName: 'Prof. Silva',
      roomCode: 'SALA 05',
      subjectCount: 6,
    );

    testWidgets('Home renders maximum 5 distinct cards when 12 items provided', (tester) async {
      final now = DateTime.now();
      final items = List.generate(
        12,
        (i) => HomeFeedItem(
          id: 'item-$i',
          title: 'Destaque $i',
          body: 'Resumo do destaque $i',
          kind: i < 3 ? HomeFeedKind.notice : HomeFeedKind.material,
          createdAt: now.subtract(Duration(days: i % 4)),
          subjectId: i >= 3 ? 'sub-$i' : null,
          roomId: testRoom.id,
        ),
      );

      await tester.pumpWidget(MaterialApp(
        home: HomeScreen(
          loadRooms: () async => [testRoom],
          loadFeed: (_) async => items,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(HomeFeedCarousel), findsOneWidget);
      final carousel = tester.widget<HomeFeedCarousel>(find.byType(HomeFeedCarousel));
      expect(carousel.items.length, 5);
      // Ensure all 5 items have distinct IDs
      final ids = carousel.items.map((e) => e.id).toSet();
      expect(ids.length, 5);
    });

    testWidgets('Home carousel displays notice, material and update with proper badges and CTAs', (tester) async {
      final now = DateTime.now();
      final items = [
        HomeFeedItem(
          id: 'notice-card',
          title: 'Reunião de Pais',
          body: 'Aviso importante sobre o conselho',
          kind: HomeFeedKind.notice,
          createdAt: now.subtract(const Duration(hours: 2)),
          roomId: testRoom.id,
        ),
        HomeFeedItem(
          id: 'material-card',
          title: 'Lista de Exercícios Estequiometria',
          body: 'QUÍMICA GERAL',
          kind: HomeFeedKind.material,
          createdAt: now.subtract(const Duration(days: 1)),
          subjectId: 'chem-101',
          roomId: testRoom.id,
        ),
        HomeFeedItem(
          id: 'update-card',
          title: 'Novidades da Versão ${AppVersion.current}',
          body: 'Visualizador de PDF com controles de zoom',
          kind: HomeFeedKind.update,
          createdAt: now,
        ),
      ];

      await tester.pumpWidget(MaterialApp(
        home: HomeScreen(
          loadRooms: () async => [testRoom],
          loadFeed: (_) async => items,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Aviso'), findsWidgets);
      expect(find.text('Ver aviso'), findsWidgets);
      expect(find.text('Reunião de Pais'), findsOneWidget);

      expect(find.byKey(const ValueKey('home-feed-view-all')), findsOneWidget);
      expect(find.text('Ver todos'), findsOneWidget);
    });

    testWidgets('Tapping Ver todos navigates to classroom notices route', (tester) async {
      String? pushedRoute;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (ctx, state) => HomeScreen(
              loadRooms: () async => [testRoom],
              loadFeed: (_) async => [
                HomeFeedItem(
                  id: 'n-1',
                  title: 'Aviso',
                  body: 'Corpo',
                  kind: HomeFeedKind.notice,
                  createdAt: DateTime.now(),
                ),
              ],
            ),
          ),
          GoRoute(
            path: '/subjects/:classroomId/notices',
            builder: (ctx, state) {
              pushedRoute = state.uri.toString();
              return const Scaffold(body: Text('Notices Screen Target'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('home-feed-view-all')));
      await tester.pumpAndSettle();

      expect(pushedRoute, '/subjects/${testRoom.id}/notices');
      expect(find.text('Notices Screen Target'), findsOneWidget);
    });

    testWidgets('Tapping notice card opens notice bottom sheet with link to room notices', (tester) async {
      final item = HomeFeedItem(
        id: 'n-open',
        title: 'Horário de Provas',
        body: 'As provas começarão às 07h30 pontualmente.',
        kind: HomeFeedKind.notice,
        createdAt: DateTime.now(),
        roomId: testRoom.id,
      );

      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (ctx, state) => Scaffold(body: HomeFeedCarousel(items: [item])),
          ),
          GoRoute(
            path: '/subjects/:classroomId/notices',
            builder: (ctx, state) => Scaffold(body: Text('Turma ${state.pathParameters['classroomId']} Avisos')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Horário de Provas'));
      await tester.pumpAndSettle();

      expect(find.text('As provas começarão às 07h30 pontualmente.'), findsWidgets);
      expect(find.text('Ver todos os avisos da turma'), findsOneWidget);

      await tester.tap(find.text('Ver todos os avisos da turma'));
      await tester.pumpAndSettle();

      expect(find.text('Turma ${testRoom.id} Avisos'), findsOneWidget);
    });

    testWidgets('Tapping update card calls AppUpdateService.showWhatsNewDialog', (tester) async {
      final item = HomeFeedItem(
        id: 'update-item',
        title: 'Novidades da Versão ${AppVersion.current}',
        body: 'O que mudou nesta atualização',
        kind: HomeFeedKind.update,
        createdAt: DateTime.now(),
      );

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: HomeFeedCarousel(items: [item])),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Novidades da Versão ${AppVersion.current}'));
      await tester.pumpAndSettle();

      expect(find.text('Novidades da Versão'), findsOneWidget);
      expect(find.text('O que mudou nesta atualização:'), findsOneWidget);
    });

    testWidgets('Honest empty state displays Sem destaques por enquanto and Nenhum material publicado', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: HomeScreen(
          loadRooms: () async => [testRoom],
          loadFeed: (_) async => const [],
          curateFeed: (_) => const [],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Sem destaques por enquanto'), findsOneWidget);
      expect(find.text('Nenhum material publicado'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-feed-carousel')), findsNothing);
    });

    testWidgets('Empty feed displays version update in carousel when no notices or activities', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: HomeScreen(
          loadRooms: () async => [testRoom],
          loadFeed: (_) async => const [],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('home-feed-carousel')), findsOneWidget);
      expect(find.text('Novidade'), findsOneWidget);
      expect(find.text('Ver o que mudou'), findsOneWidget);
    });

    testWidgets('Honest error state displays Materiais indisponíveis with retry button', (tester) async {
      var callCount = 0;
      await tester.pumpWidget(MaterialApp(
        home: HomeScreen(
          loadRooms: () async => [testRoom],
          loadFeed: (_) async {
            if (++callCount == 1) throw StateError('offline');
            return const [];
          },
          curateFeed: (_) => const [],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Materiais indisponíveis'), findsOneWidget);
      expect(find.text('Tentar novamente'), findsOneWidget);

      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();

      expect(find.text('Sem destaques por enquanto'), findsOneWidget);
    });

    testWidgets('Tapping Ver todos with notice from specific room navigates to that room notices', (tester) async {
      String? pushedRoute;
      const roomA = Classroom(id: 'room-a', name: 'Turma A', period: 'M', studentCount: 25, accentColor: Colors.blue, teacherName: 'Prof. A');
      const roomB = Classroom(id: 'room-b', name: 'Turma B', period: 'T', studentCount: 25, accentColor: Colors.green, teacherName: 'Prof. B');
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (ctx, state) => HomeScreen(
              loadRooms: () async => [roomA, roomB],
              loadFeed: (_) async => [
                HomeFeedItem(
                  id: 'n-2',
                  title: 'Aviso Turma B',
                  body: 'Corpo',
                  kind: HomeFeedKind.notice,
                  roomId: 'room-b',
                  createdAt: DateTime.now(),
                ),
              ],
            ),
          ),
          GoRoute(
            path: '/subjects/:classroomId/notices',
            builder: (ctx, state) {
              pushedRoute = state.uri.toString();
              return Scaffold(body: Text('Notices ${state.pathParameters['classroomId']}'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('home-feed-view-all')));
      await tester.pumpAndSettle();

      expect(pushedRoute, '/subjects/room-b/notices');
      expect(find.text('Notices room-b'), findsOneWidget);
    });

    testWidgets('Tapping Ver todos when student has no rooms does not invent defaultRoomId', (tester) async {
      String? pushedRoute;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (ctx, state) => HomeScreen(
              loadRooms: () async => const [],
              loadFeed: (_) async => [
                HomeFeedItem(
                  id: 'n-no-room',
                  title: 'Aviso Geral',
                  body: 'Corpo',
                  kind: HomeFeedKind.notice,
                  createdAt: DateTime.now(),
                ),
              ],
            ),
          ),
          GoRoute(
            path: '/subjects/:classroomId/notices',
            builder: (ctx, state) {
              pushedRoute = state.uri.toString();
              return const Scaffold(body: Text('Fake notices'));
            },
          ),
          GoRoute(
            path: '/subjects',
            builder: (ctx, state) {
              pushedRoute = state.uri.toString();
              return const Scaffold(body: Text('Subjects Screen'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('home-feed-view-all')));
      await tester.pumpAndSettle();

      expect(pushedRoute, isNot(contains('b48bc65f-235b-4c3b-a95f-9d7d6aae330c')));
      expect(find.text('Fake notices'), findsNothing);
    });

    testWidgets('Activity highlight shows Ver disciplina and navigates to discipline route', (tester) async {
      String? pushedRoute;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (ctx, state) => HomeScreen(
              loadRooms: () async => [testRoom],
              loadFeed: (_) async => [
                HomeFeedItem(
                  id: 'mat-1',
                  title: 'Lista de Exercícios',
                  body: 'Exercícios de Química',
                  kind: HomeFeedKind.material,
                  subjectId: 'quim-org',
                  roomId: testRoom.id,
                  createdAt: DateTime.now(),
                ),
              ],
            ),
          ),
          GoRoute(
            path: '/subject/:subjectId',
            builder: (ctx, state) {
              pushedRoute = state.uri.toString();
              return Scaffold(body: Text('Discipline ${state.pathParameters['subjectId']}'));
            },
          ),
          GoRoute(
            path: '/subjects/:classroomId/notices',
            builder: (ctx, state) => const Scaffold(body: Text('Notices')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('home-feed-view-all')), findsOneWidget);
      expect(find.text('Ver disciplina'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('home-feed-view-all')));
      await tester.pumpAndSettle();

      expect(pushedRoute, '/subject/quim-org?roomId=${testRoom.id}');
      expect(find.text('Discipline quim-org'), findsOneWidget);
      expect(find.text('Notices'), findsNothing);
    });

    testWidgets('Update highlight shows Ver todos and opens WhatsNew dialog on tap', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: HomeScreen(
          loadRooms: () async => [testRoom],
          loadFeed: (_) async => [
            HomeFeedItem(
              id: 'update-1',
              title: 'Novidades da Versão 1.7b5',
              body: 'Changelog',
              kind: HomeFeedKind.update,
              createdAt: DateTime.now(),
            ),
          ],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Ver todos'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('home-feed-view-all')));
      await tester.pumpAndSettle();

      expect(find.text('Novidades da Versão'), findsOneWidget);
      expect(find.text('O que mudou nesta atualização:'), findsOneWidget);
    });

    testWidgets('Active highlight change updates button between Ver todos and Ver disciplina', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: HomeScreen(
            loadRooms: () async => [testRoom],
            loadFeed: (_) async => [
              HomeFeedItem(
                id: 'n-1',
                title: 'Aviso 1',
                body: 'Corpo 1',
                kind: HomeFeedKind.notice,
                roomId: testRoom.id,
                createdAt: DateTime.now(),
              ),
              HomeFeedItem(
                id: 'm-2',
                title: 'Material 2',
                body: 'Corpo 2',
                kind: HomeFeedKind.material,
                roomId: testRoom.id,
                subjectId: 'sub-2',
                createdAt: DateTime.now(),
              ),
            ],
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Page 0: Notice
      expect(find.text('Ver todos'), findsOneWidget);
      expect(find.text('Ver disciplina'), findsNothing);

      // Drag carousel to Page 1
      await tester.drag(find.byKey(const ValueKey('home-feed-carousel')), const Offset(-400, 0));
      await tester.pumpAndSettle();

      // Page 1: Material
      expect(find.text('Ver disciplina'), findsOneWidget);
    });

    testWidgets('Reduced motion stops auto-play and sets indicator duration to zero', (tester) async {
      final items = [
        const HomeFeedItem(id: '1', title: 'A', body: '', kind: HomeFeedKind.notice),
        const HomeFeedItem(id: '2', title: 'B', body: '', kind: HomeFeedKind.notice),
      ];

      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(body: HomeFeedCarousel(items: items)),
        ),
      ));
      await tester.pumpAndSettle();

      for (final container in tester.widgetList<AnimatedContainer>(find.byType(AnimatedContainer))) {
        expect(container.duration, Duration.zero);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('Renders cleanly without overflow on 320x568 and 412x915', (tester) async {
      for (final size in [const Size(320, 568), const Size(412, 915)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;

        await tester.pumpWidget(MaterialApp(
          home: HomeScreen(
            loadRooms: () async => [testRoom],
            loadFeed: (_) async => [
              HomeFeedItem(
                id: 'n-1',
                title: 'Aviso de Teste com Nome Extenso',
                body: 'Corpo longo do aviso acadêmico para testar restrições',
                kind: HomeFeedKind.notice,
                createdAt: DateTime.now(),
                roomId: testRoom.id,
              ),
            ],
          ),
        ));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      }
    });
  });
}
