import 'package:educonnect/models/classroom.dart';
import 'package:educonnect/screens/holmium_screen.dart';
import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/services/holmium_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const roomId = 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c';
  const sampleClassroom = Classroom(
    id: roomId,
    name: '2 Química',
    period: 'Ano Letivo 2026',
    studentCount: 30,
    accentColor: Colors.deepPurple,
    teacherName: 'Prof. Coordenador',
    roomCode: 'QUI-2',
    subjectCount: 16,
    status: 'active',
  );

  Widget createSubjectUnderTest({
    HolmiumService? service,
    Future<Map<String, dynamic>> Function(String, Map<String, dynamic>)?
        academicRequest,
    Future<List<Classroom>> Function()? loadRooms,
    String? initialRoomId,
    double textScaleFactor = 1.0,
    Size size = const Size(800, 1000),
  }) {
    return MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScaleFactor),
        ),
        child: HolmiumScreen(
          loadRooms: loadRooms ?? (() async => [sampleClassroom]),
          initialRoomId: initialRoomId ?? roomId,
          holmiumService: service ??
              HolmiumService(
                  chatAccess: const HolmiumChatAccess(
                      remoteServicesEnabled: true,
                      chatEnabled: true,
                      authorized: true,
                      textOnly: false)),
          academicRequest: academicRequest,
        ),
      ),
    );
  }

  group('HolmiumScreen', () {
    testWidgets('empty and whitespace messages do not open consent or call AI',
        (tester) async {
      var requests = 0;
      final service = HolmiumService(
          chatAccess: const HolmiumChatAccess(
              remoteServicesEnabled: true,
              chatEnabled: true,
              authorized: true,
              textOnly: false),
          request: (action, payload) async {
            requests++;
            return {'text': 'Resposta'};
          });
      await tester.pumpWidget(createSubjectUnderTest(service: service));
      await tester.pumpAndSettle();
      for (final text in ['', '   ']) {
        await tester.enterText(find.byType(TextField), text);
        await tester.tap(find.byTooltip('Enviar'));
        await tester.pumpAndSettle();
        expect(find.text('Aviso de Privacidade'), findsNothing);
      }
      expect(requests, 0);
    });
    testWidgets('failed classroom lookup is not a successful empty list',
        (tester) async {
      await tester.pumpWidget(createSubjectUnderTest(
          loadRooms: () async => throw Exception('offline')));
      await tester.pumpAndSettle();
      expect(find.text('Não foi possível carregar as turmas.'), findsOneWidget);
      expect(
          find.text('Nenhuma turma disponível para consulta.'), findsNothing);
    });
    testWidgets('renders HolMium title and auto-selects single room',
        (tester) async {
      await tester.pumpWidget(createSubjectUnderTest());
      await tester.pumpAndSettle();

      expect(find.text('HolMium'), findsOneWidget);
      expect(find.textContaining('2 Química'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('requires external-AI consent before sending first message',
        (tester) async {
      var sent = false;
      final service = HolmiumService(
        chatAccess: const HolmiumChatAccess(
            remoteServicesEnabled: true,
            chatEnabled: true,
            authorized: true,
            textOnly: false),
        request: (action, payload) async {
          sent = true;
          return {'text': 'Resposta'};
        },
      );

      await tester.pumpWidget(createSubjectUnderTest(service: service));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Olá HolMium');
      await tester.tap(find.byTooltip('Enviar'));
      await tester.pumpAndSettle();

      // Consent accurately discloses external processing.
      expect(find.textContaining('Aviso de Privacidade'), findsOneWidget);
      expect(find.textContaining('provedor externo'), findsOneWidget);
      expect(
          find.textContaining('Nenhum dado pessoal protegido'), findsNothing);
      expect(sent, isFalse);

      // Confirm consent
      expect(find.text('Concordar e continuar'), findsOneWidget);
      await tester.tap(find.text('Concordar e continuar'));
      await tester.pumpAndSettle();

      expect(sent, isTrue);
      expect(find.text('Resposta'), findsOneWidget);
    });

    testWidgets('renders single reference as full card with contextual action',
        (tester) async {
      final service = HolmiumService(
        chatAccess: const HolmiumChatAccess(
            remoteServicesEnabled: true,
            chatEnabled: true,
            authorized: true,
            textOnly: false),
        request: (action, payload) async => {
          'text': 'Encontrei este evento na sua turma:',
          'references': [
            {
              'type': 'event',
              'id': '11111111-2222-4333-8444-555555555555',
              'room_id': roomId,
              'title': 'Prova de Físico-Química',
              'date': '2026-11-10',
              'description': 'Termoquímica e Cinética',
            }
          ],
        },
      );

      await tester.pumpWidget(createSubjectUnderTest(service: service));
      await tester.pumpAndSettle();

      // Bypass consent by confirming
      await tester.enterText(find.byType(TextField), 'Quando é a prova?');
      await tester.tap(find.byTooltip('Enviar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Concordar e continuar'));
      await tester.pumpAndSettle();

      expect(find.text('Prova de Físico-Química'), findsOneWidget);
      expect(find.text('2026-11-10'), findsOneWidget);
      expect(find.text('Termoquímica e Cinética'), findsOneWidget);
      expect(find.text('Ver evento'), findsOneWidget);
      // "Ver todos" should NOT appear for single reference
      expect(find.text('Ver todos'), findsNothing);
    });

    testWidgets(
        'renders multiple references in carousel with Ver todos button and opens modal list',
        (tester) async {
      final service = HolmiumService(
        chatAccess: const HolmiumChatAccess(
            remoteServicesEnabled: true,
            chatEnabled: true,
            authorized: true,
            textOnly: false),
        request: (action, payload) async => {
          'text': 'Encontrei os seguintes avisos e materiais:',
          'references': [
            {
              'type': 'notice',
              'id': '22222222-3333-4444-8555-666666666666',
              'room_id': roomId,
              'title': 'Reunião de Turma',
              'date': '2026-11-03',
            },
            {
              'type': 'material',
              'id': '33333333-4444-4555-8666-777777777777',
              'room_id': roomId,
              'title': 'Guia de Laboratório 2026',
              'description': 'Normas de segurança',
            },
          ],
        },
      );

      await tester.pumpWidget(createSubjectUnderTest(service: service));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Avisos e materiais');
      await tester.tap(find.byTooltip('Enviar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Concordar e continuar'));
      await tester.pumpAndSettle();

      // Multiple items show "Ver todos"
      expect(find.text('Ver todos'), findsOneWidget);
      expect(find.text('Reunião de Turma'), findsOneWidget);

      // Tap "Ver todos" to open modal vertical list
      await tester.tap(find.text('Ver todos'));
      await tester.pumpAndSettle();

      // Inside modal sheet
      expect(find.text('Referências da resposta'), findsOneWidget);
      expect(find.text('Reunião de Turma'), findsWidgets);
      expect(find.text('Guia de Laboratório 2026'), findsWidgets);
    });

    testWidgets(
        're-fetches via academicRequest before navigating and handles denial',
        (tester) async {
      var academicCalled = false;
      String? requestedAction;
      Map<String, dynamic>? requestedPayload;

      final service = HolmiumService(
        chatAccess: const HolmiumChatAccess(
            remoteServicesEnabled: true,
            chatEnabled: true,
            authorized: true,
            textOnly: false),
        request: (action, payload) async => {
          'text': 'Aqui está o aviso:',
          'references': [
            {
              'type': 'notice',
              'id': '22222222-3333-4444-8555-666666666666',
              'room_id': roomId,
              'title': 'Aviso Importante',
            }
          ],
        },
      );

      Future<Map<String, dynamic>> failingAcademic(
          String action, Map<String, dynamic> payload) async {
        academicCalled = true;
        requestedAction = action;
        requestedPayload = payload;
        throw const AuthFailure('Acesso negado');
      }

      await tester.pumpWidget(createSubjectUnderTest(
        service: service,
        academicRequest: failingAcademic,
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Aviso');
      await tester.tap(find.byTooltip('Enviar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Concordar e continuar'));
      await tester.pumpAndSettle();

      expect(find.text('Ver aviso'), findsOneWidget);
      await tester.tap(find.text('Ver aviso'));
      await tester.pumpAndSettle();

      expect(academicCalled, isTrue);
      expect(requestedAction, 'get_notice');
      expect(requestedPayload!['notice_id'],
          '22222222-3333-4444-8555-666666666666');
      expect(requestedPayload!['room_id'], roomId);
      // Denied shows feedback, does not crash or navigate
      expect(find.textContaining('indisponível ou acesso não autorizado'),
          findsOneWidget);
    });

    testWidgets('shows honest error and retry button when AI service fails',
        (tester) async {
      var callCount = 0;
      final service = HolmiumService(
        chatAccess: const HolmiumChatAccess(
            remoteServicesEnabled: true,
            chatEnabled: true,
            authorized: true,
            textOnly: false),
        request: (action, payload) async {
          callCount++;
          if (callCount == 1) {
            throw const AuthFailure('Provedor indisponível',
                errorCode: 'provider_unavailable');
          }
          return {'text': 'Agora funcionou!'};
        },
      );

      await tester.pumpWidget(createSubjectUnderTest(service: service));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Teste erro');
      await tester.tap(find.byTooltip('Enviar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Concordar e continuar'));
      await tester.pumpAndSettle();

      expect(
          find.textContaining(
              'provedor de inteligência artificial está indisponível'),
          findsOneWidget);
      expect(find.text('Tentar novamente'), findsOneWidget);

      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();

      expect(find.text('Agora funcionou!'), findsOneWidget);
    });

    testWidgets(
        'displays write proposals strictly as unexecuted drafts without publishing for students',
        (tester) async {
      final service = HolmiumService(
        chatAccess: const HolmiumChatAccess(
            remoteServicesEnabled: true,
            chatEnabled: true,
            authorized: true,
            textOnly: false),
        request: (action, payload) async => {
          'text': 'Sugeri esta alteração:',
          'proposals': [
            {
              'id': '33333333-4444-4555-8666-777777777777',
              'tool': 'calendar_draft_create',
              'arguments': {'title': 'Seminário de Química'},
              'status': 'pending',
            }
          ],
        },
      );

      await tester.pumpWidget(createSubjectUnderTest(service: service));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Criar evento');
      await tester.tap(find.byTooltip('Enviar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Concordar e continuar'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Proposta (Rascunho)'), findsOneWidget);
      expect(find.textContaining('Seminário de Química'), findsOneWidget);
      // Student cannot publish
      expect(find.text('Publicar'), findsNothing);
      expect(find.text('Confirmar publicação'), findsNothing);
    });

    testWidgets('clears chat history on account switch', (tester) async {
      final service = HolmiumService(
        chatAccess: const HolmiumChatAccess(
            remoteServicesEnabled: true,
            chatEnabled: true,
            authorized: true,
            textOnly: false),
        request: (action, payload) async =>
            {'text': 'Mensagem da primeira conta'},
      );

      await tester.pumpWidget(createSubjectUnderTest(service: service));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Olá');
      await tester.tap(find.byTooltip('Enviar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Concordar e continuar'));
      await tester.pumpAndSettle();

      expect(find.text('Mensagem da primeira conta'), findsOneWidget);

      // Trigger auth switch
      AppAuth.changes.changed();
      await tester.pumpAndSettle();

      // Messages should be cleared
      expect(find.text('Mensagem da primeira conta'), findsNothing);
    });

    testWidgets(
        'does not overflow on small viewport (320dp) with large font scale',
        (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final service = HolmiumService(
        chatAccess: const HolmiumChatAccess(
            remoteServicesEnabled: true,
            chatEnabled: true,
            authorized: true,
            textOnly: false),
        request: (action, payload) async => {
          'text':
              'Texto longo de resposta sobre as tarefas da semana em Química.',
          'references': [
            {
              'type': 'material',
              'id': '44444444-5555-4666-8777-888888888888',
              'room_id': roomId,
              'title':
                  'Título Extremamente Longo de Material Didático para Estudo',
              'description':
                  'Descrição completa com detalhes sobre o conteúdo programático',
            }
          ],
        },
      );

      await tester.pumpWidget(createSubjectUnderTest(
        service: service,
        size: const Size(320, 600),
        textScaleFactor: 1.5,
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Consulta pequena tela');
      await tester.tap(find.byTooltip('Enviar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Concordar e continuar'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining('Título Extremamente Longo'), findsOneWidget);
    });
  });
}
