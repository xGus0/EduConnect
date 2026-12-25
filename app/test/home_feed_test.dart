import 'package:educonnect/screens/home_screen.dart';
import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/services/home_feed.dart';
import 'package:educonnect/widgets/home_feed_carousel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('material with subject opens its actual discipline', (tester) async {
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (context, state) => const Scaffold(body: HomeFeedCarousel(items: [HomeFeedItem(id: 'm', title: 'Material', body: 'Resumo', kind: HomeFeedKind.material, roomId: 'r', subjectId: 'subject-a')]))),
      GoRoute(path: '/subject/:id', builder: (context, state) => Scaffold(body: Text('Disciplina ${state.pathParameters['id']}'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.text('Abrir disciplina'), findsOneWidget);
    await tester.tap(find.text('Abrir disciplina'));
    await tester.pumpAndSettle();
    expect(find.text('Disciplina subject-a'), findsOneWidget);
  });
  testWidgets('material preview labels summary honestly and respects reduced motion', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: MediaQuery(data: MediaQueryData(disableAnimations: true, textScaler: TextScaler.linear(2)), child: Scaffold(body: HomeFeedCarousel(items: [
      HomeFeedItem(id: 'm1', title: 'Material de nome extenso para leitura acadêmica', body: 'Resumo do material', kind: HomeFeedKind.material),
      HomeFeedItem(id: 'm2', title: 'Outro material', body: 'Resumo', kind: HomeFeedKind.material, subjectId: 'subject-b'),
    ])))));
    await tester.pumpAndSettle();
    expect(find.text('Ver resumo'), findsWidgets);
    expect(find.text('Ler conteúdo'), findsNothing);
    for (final widget in tester.widgetList<AnimatedContainer>(find.byType(AnimatedContainer))) {
      expect(widget.duration, Duration.zero);
    }
    expect(tester.takeException(), isNull);
  });
  test('feed accepts published records only from requested room', () async {
    final actions = <String>[];
    const subjectUuid = 'cdec8cb7-d607-454c-9419-3bab559ab63f';
    final feed = await HomeFeed.load(['room-a'], request: (action, payload) async {
      actions.add(action);
      return {
      action == 'list_notices' ? 'notices' : 'materials': [
        {'id': 'one', 'subject_id': subjectUuid, 'room_id': 'room-a', 'title': 'Conteúdo carregado', 'status': 'published', 'body': 'Mensagem', 'created_at': '2026-10-01T12:00:00Z'},
        {'id': 'two', 'room_id': 'room-b', 'title': 'Outra turma', 'status': 'published'},
        {'id': 'three', 'room_id': 'room-a', 'title': 'Rascunho', 'status': 'draft'},
      ],
    };
    });
    expect(actions, ['list_notices', 'list_materials']);
    expect(feed.length, 2);
    expect(feed.every((item) => item.roomId == 'room-a'), isTrue);
    expect(feed.every((item) => item.title == 'Conteúdo carregado'), isTrue);
  });
  test('room containing quimica substring does not trigger fallback without exact default UUID', () async {
    final feed = await HomeFeed.load(['turma-quimica']);
    expect(feed, isEmpty);
  });
  test('unavailable materials are not reported as empty', () async {
    await expectLater(HomeFeed.load(['room-a'], request: (action, payload) async => throw StateError('offline')), throwsStateError);
  });
  test('malformed response is not an authoritative empty list', () async {
    await expectLater(HomeFeed.load(['room-a'], request: (action, payload) async => {}), throwsFormatException);
  });
  test('empty remote result and unrelated rooms never use chemistry fallback', () async {
    expect(await HomeFeed.load(['other-room'], request: (action, payload) async => {'materials': []}), isEmpty);
    expect(await HomeFeed.load([]), isEmpty);
  });
  test('feed loads real Supabase atividades records and maps discipline and room', () async {
    final feed = await HomeFeed.load(['b48bc65f-235b-4c3b-a95f-9d7d6aae330c'], request: (action, payload) async {
      return {
        'atividades': [
          {
            'id': '9b316d46-a425-488d-a4b7-14c92fa4e76d',
            'subject_id': 'ab0bdcdd-5fd0-4291-b1bf-2b3c6881b661',
            'disciplina': 'LÍNGUA PORTUGUESA II',
            'titulo': 'Crase',
            'data': '22/10/2026',
            'caminho': 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c/ab0bdcdd-5fd0-4291-b1bf-2b3c6881b661/1975264-Crase.pptx.pdf',
            'created_at': '2026-10-23T21:06:29.288969+00:00',
          },
          {
            'id': '58f7a70c-364d-4cab-a49d-c46a3afcaf07',
            'disciplina': 'BIOLOGIA II',
            'titulo': 'Reino Animalia',
            'data': '11/08/2026',
            'caminho': 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c/b5009eeb-f488-4833-ad0d-466bb378918d/1962293-ANIMALIA.pdf',
            'created_at': '2026-10-02T21:55:03.998232+00:00',
          },
          {
            'id': 'other-room-doc',
            'disciplina': 'BIOLOGIA II',
            'titulo': 'Documento de Outra Turma',
            'data': '10/08/2026',
            'caminho': 'other-room-id/b5009eeb-f488-4833-ad0d-466bb378918d/doc.pdf',
            'created_at': '2026-10-01T21:55:03.998232+00:00',
          },
        ],
      };
    });

    expect(feed, hasLength(2));
    expect(feed[0].title, 'Crase');
    expect(feed[0].body, 'LÍNGUA PORTUGUESA II • 22/10/2026');
    expect(feed[0].subjectId, 'ab0bdcdd-5fd0-4291-b1bf-2b3c6881b661');
    expect(feed[0].roomId, 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c');

    expect(feed[1].title, 'Reino Animalia');
    expect(feed[1].body, 'BIOLOGIA II • 11/08/2026');
    expect(feed[1].subjectId, 'b5009eeb-f488-4833-ad0d-466bb378918d');
    expect(feed[1].roomId, 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c');
  });
  test('feed handles materials list with atividades schema fields without dropping', () async {
    final feed = await HomeFeed.load(['b48bc65f-235b-4c3b-a95f-9d7d6aae330c'], request: (action, payload) async {
      return {
        'materials': [
          {
            'id': 'mat-atividades-1',
            'titulo': 'Aula - Introdução aos gases',
            'disciplina': 'FÍSICO-QUÍMICA',
            'data': '09/02/2026',
            'caminho': 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c/bf9dc0d3-b014-4641-ae0e-56b7491fd038/1937105-Aula_01_-_Introd_ao_estudo_dos_gases.pdf',
            'created_at': '2026-10-02T21:55:08.589128+00:00',
          },
        ],
      };
    });

    expect(feed, hasLength(1));
    expect(feed.single.title, 'Aula - Introdução aos gases');
    expect(feed.single.body, 'FÍSICO-QUÍMICA • 09/02/2026');
    expect(feed.single.subjectId, 'bf9dc0d3-b014-4641-ae0e-56b7491fd038');
    expect(feed.single.roomId, 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c');
  });
  testWidgets('Home shows material failure and retries without claiming empty', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(home: HomeScreen(
      curateFeed: (_) => const [],
      loadFeed: (_) async {
        if (++attempts == 1) throw StateError('offline');
        return const [];
      },
    )));
    await tester.pumpAndSettle();
    expect(find.text('Materiais indisponíveis'), findsOneWidget);
    expect(find.text('Nenhum material publicado'), findsNothing);
    await tester.scrollUntilVisible(find.text('Tentar novamente'), 100);
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(find.text('Nenhum material publicado'), findsOneWidget);
  });
  testWidgets('carousel has real content and omits absent sources', (tester) async {
    await tester.pumpWidget(MaterialApp(home: HomeScreen(loadFeed: (_) async => const [
      HomeFeedItem(id: 'notice-1', title: 'Aviso carregado', body: 'Texto publicado', kind: HomeFeedKind.notice),
    ])));
    await tester.pumpAndSettle();
    expect(find.text('Aviso carregado'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-feed-carousel')), findsOneWidget);
    await tester.pumpWidget(MaterialApp(home: HomeScreen(curateFeed: (_) => const [], loadFeed: (_) async => const [])));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-feed-carousel')), findsNothing);
    expect(find.text('Sem destaques por enquanto'), findsOneWidget);
  });

  group('HomeFeed Resilience, Privacy & Source Aggregation', () {
    final now = DateTime.utc(2026, 10, 27, 12, 0, 0);

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      AppAuth.resetForTesting();
    });

    tearDown(() {
      AppAuth.resetForTesting();
    });

    test('sucesso avisos + falha atividades preserva avisos live e indica indisponibilidade', () async {
      final feed = await HomeFeed.load(['room-resilience'], request: (action, payload) async {
        if (action == 'list_notices') {
          return {
            'notices': [
              {
                'id': 'notice-live-1',
                'room_id': 'room-resilience',
                'title': 'Aviso Urgente da Turma',
                'status': 'published',
                'created_at': '2026-10-27T10:00:00Z',
              }
            ]
          };
        }
        throw StateError('Falha no servico de atividades');
      });

      expect(feed, isA<HomeFeedResult>());
      final result = feed as HomeFeedResult;
      expect(result.noticesUnavailable, isFalse);
      expect(result.activitiesUnavailable, isTrue);
      expect(result.length, 1);
      expect(result.first.title, 'Aviso Urgente da Turma');
    });

    testWidgets('UI renderiza aviso live e banner de atividades indisponiveis', (tester) async {
      final result = HomeFeedResult(
        items: const [
          HomeFeedItem(
            id: 'n-1',
            title: 'Aviso Importante',
            body: 'Corpo do aviso',
            kind: HomeFeedKind.notice,
          ),
        ],
        noticesUnavailable: false,
        activitiesUnavailable: true,
      );

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: HomeScreen(
            loadFeed: (_) async => result,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Aviso Importante'), findsOneWidget);
      expect(find.text('Materiais e atividades indisponíveis no momento'), findsOneWidget);
    });

    test('falha avisos + sucesso atividades preserva atividades e indica indisponibilidade de avisos', () async {
      final feed = await HomeFeed.load(['room-resilience'], request: (action, payload) async {
        if (action == 'list_notices') {
          throw StateError('Falha no servico de avisos');
        }
        return {
          'materials': [
            {
              'id': 'mat-live-1',
              'room_id': 'room-resilience',
              'title': 'Atividade de Geometria',
              'status': 'published',
              'disciplina': 'MATEMÁTICA',
              'created_at': '2026-10-27T11:00:00Z',
            }
          ]
        };
      });

      expect(feed, isA<HomeFeedResult>());
      final result = feed as HomeFeedResult;
      expect(result.noticesUnavailable, isTrue);
      expect(result.activitiesUnavailable, isFalse);
      expect(result.length, 1);
      expect(result.first.title, 'Atividade de Geometria');
    });

    testWidgets('UI renderiza atividades e banner de avisos indisponiveis', (tester) async {
      final result = HomeFeedResult(
        items: [
          HomeFeedItem(
            id: 'm-1',
            title: 'Atividade de Física',
            body: 'Corpo do material',
            kind: HomeFeedKind.material,
            createdAt: DateTime.now(),
          ),
        ],
        noticesUnavailable: true,
        activitiesUnavailable: false,
      );

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: HomeScreen(
            loadFeed: (_) async => result,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Atividade de Física'), findsOneWidget);
      expect(find.text('Avisos da turma indisponíveis no momento'), findsOneWidget);
    });

    testWidgets('ambos falham nao vira sucesso vazio e renderiza estado de erro na UI', (tester) async {
      final failedResult = HomeFeedResult(
        items: const [],
        noticesUnavailable: true,
        activitiesUnavailable: true,
      );

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: HomeScreen(
            loadFeed: (_) async => failedResult,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Materiais indisponíveis'), findsOneWidget);
      expect(find.text('Nenhum material publicado'), findsNothing);
      expect(find.text('Sem destaques por enquanto'), findsNothing);
    });

    testWidgets('recuperacao: retry recarrega com sucesso apos falha total', (tester) async {
      var attempt = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: HomeScreen(
            loadFeed: (_) async {
              attempt++;
              if (attempt == 1) {
                return HomeFeedResult(
                  items: const [],
                  noticesUnavailable: true,
                  activitiesUnavailable: true,
                );
              }
              return HomeFeedResult(
                items: [
                  HomeFeedItem(
                    id: 'm-recovered',
                    title: 'Material Recuperado',
                    body: 'Carregado com sucesso',
                    kind: HomeFeedKind.material,
                    createdAt: DateTime.now(),
                  ),
                ],
              );
            },
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Materiais indisponíveis'), findsOneWidget);
      expect(find.text('Material Recuperado'), findsNothing);

      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();

      expect(find.text('Materiais indisponíveis'), findsNothing);
      expect(find.text('Material Recuperado'), findsOneWidget);
    });

    test('isolamento: cache e particionado por conta e sala, nunca salva avisos e falha fechado sem auth', () async {
      AppAuth.setSessionForTesting(
        token: 'token-user-a',
        account: {'id': 'user-a', 'student_id': 'student-a'},
      );

      const itemsUserA = [
        HomeFeedItem(
          id: 'mat-user-a',
          title: 'Atividade Privada Aluno A',
          body: '',
          kind: HomeFeedKind.material,
          roomId: 'room-1',
        ),
        HomeFeedItem(
          id: 'notice-confidential',
          title: 'Aviso Confidencial',
          body: '',
          kind: HomeFeedKind.notice,
          roomId: 'room-1',
        ),
      ];

      await HomeFeed.writeCacheForTesting(itemsUserA, {'room-1'});

      final cachedUserA = await HomeFeed.readCacheForTesting({'room-1'});
      expect(cachedUserA, isNotNull);
      expect(cachedUserA!.length, 1);
      expect(cachedUserA.first.id, 'mat-user-a');
      expect(cachedUserA.any((item) => item.kind == HomeFeedKind.notice), isFalse);

      final cachedUserARoom2 = await HomeFeed.readCacheForTesting({'room-2'});
      expect(cachedUserARoom2, isNull);

      AppAuth.setSessionForTesting(
        token: 'token-user-b',
        account: {'id': 'user-b', 'student_id': 'student-b'},
      );
      final cachedUserB = await HomeFeed.readCacheForTesting({'room-1'});
      expect(cachedUserB, isNull);

      AppAuth.setSessionForTesting(token: null, account: null);
      final cachedAnon = await HomeFeed.readCacheForTesting({'room-1'});
      expect(cachedAnon, isNull);

      await HomeFeed.writeCacheForTesting(itemsUserA, {'room-1'});
      expect(await HomeFeed.readCacheForTesting({'room-1'}), isNull);
    });

    test('avisos expirados e nao publicados sao estritamente filtrados', () async {
      final feed = await HomeFeed.load(['room-1'], request: (action, payload) async {
        if (action == 'list_notices') {
          return {
            'notices': [
              {
                'id': 'notice-expired',
                'room_id': 'room-1',
                'title': 'Aviso Expirado',
                'status': 'published',
                'publish_at': '2026-10-27T08:00:00Z',
                'expires_at': '2026-10-27T10:00:00Z',
              },
              {
                'id': 'notice-future',
                'room_id': 'room-1',
                'title': 'Aviso Futuro',
                'status': 'published',
                'publish_at': '2026-10-27T15:00:00Z',
              },
              {
                'id': 'notice-active',
                'room_id': 'room-1',
                'title': 'Aviso Vigente',
                'status': 'published',
                'publish_at': '2026-10-27T09:00:00Z',
                'expires_at': '2026-10-27T18:00:00Z',
              },
            ]
          };
        }
        return {'materials': []};
      }, now: now);

      expect(feed.length, 1);
      expect(feed.single.id, 'notices:notice-active');
      expect(feed.single.title, 'Aviso Vigente');

      final curated = HomeFeed.curateHighlights(
        items: [
          HomeFeedItem(
            id: 'expired-in-list',
            title: 'Expirado',
            body: '',
            kind: HomeFeedKind.notice,
            expiresAt: now.subtract(const Duration(minutes: 5)),
          ),
          HomeFeedItem(
            id: 'active-in-list',
            title: 'Ativo',
            body: '',
            kind: HomeFeedKind.notice,
            expiresAt: now.add(const Duration(hours: 1)),
          ),
        ],
        now: now,
        includeAppUpdate: false,
      );

      expect(curated.length, 1);
      expect(curated.single.id, 'active-in-list');
    });
  });
}
