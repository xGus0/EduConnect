import 'package:educonnect/screens/holmium_screen.dart';
import 'package:educonnect/screens/subjects_screen.dart';
import 'package:educonnect/screens/staff/staff_hub_screen.dart';
import 'package:educonnect/services/staff_portal.dart';
import 'package:educonnect/services/holmium_service.dart';
import 'package:educonnect/widgets/agenda_event_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'Staff failure explains unavailable data and retries without empty sections',
      (tester) async {
    var calls = 0;
    final service = StaffPortalService(transport: (_, __) async {
      calls++;
      throw const StaffPortalException(message: 'offline', isOffline: true);
    });
    await tester
        .pumpWidget(MaterialApp(home: StaffHubScreen(service: service)));
    await tester.pumpAndSettle();
    expect(find.text('Central da Equipe indisponível'), findsOneWidget);
    expect(find.text('Nenhuma versão beta registrada.'), findsNothing);
    expect(find.text('Nenhum dado disponível.'), findsNothing);
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Central da Equipe indisponível'), findsOneWidget);
  });

  for (final access in [
    const HolmiumChatAccess(),
    const HolmiumChatAccess(remoteServicesEnabled: true),
    const HolmiumChatAccess(
        remoteServicesEnabled: true,
        chatEnabled: true,
        authorized: true,
        textOnly: true),
    const HolmiumChatAccess(
        remoteServicesEnabled: true,
        chatEnabled: true,
        authorized: false,
        textOnly: false),
  ]) {
    test(
        'service blocks unauthorized chat without transport (${access.textOnly}/${access.authorized})',
        () async {
      var calls = 0;
      final service = HolmiumService(
          chatAccess: access,
          request: (_, __) async {
            calls++;
            return {'text': 'Resposta'};
          });
      await expectLater(service.sendMessage(roomId: 'room', text: 'Oi'),
          throwsA(isA<HolmiumException>()));
      expect(calls, 0);
    });
  }

  testWidgets(
      'unknown chat skips rooms and disables composer but legacy text improvement works',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var roomCalls = 0;
    var chatCalls = 0;
    await tester.pumpWidget(MaterialApp(
        home: HolmiumScreen(
      loadRooms: () async {
        roomCalls++;
        return [];
      },
      holmiumService: HolmiumService(request: (_, __) async {
        chatCalls++;
        return {'text': 'Resposta'};
      }),
    )));
    await tester.pumpAndSettle();
    expect(roomCalls, 0);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    expect(
        tester
            .widget<IconButton>(find.byWidgetPredicate(
                (w) => w is IconButton && w.tooltip == 'Enviar'))
            .onPressed,
        isNull);
    expect(find.textContaining('Chat indisponível'), findsOneWidget);
    expect(chatCalls, 0);

    var improvements = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AgendaEventEditor(
      roomId: 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c',
      roomName: 'Turma',
      capabilities: const {'room_role': 'leader', 'can_publish_events': true},
      aiRequest: (action, payload) async {
        improvements++;
        expect(action, 'correct_calendar');
        return {'text': 'Texto revisado'};
      },
    ))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('agenda_editor_details_toggle')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('agenda_editor_description_input')),
        'Texto original');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('agenda_editor_ai_improve_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    expect(improvements, 1);
    expect(find.text('Texto revisado'), findsOneWidget);
    expect(chatCalls, 0);
  });

  testWidgets(
      'room lookup failure retries into confirmed empty only after success',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
        home: SubjectsScreen(
            classroomId: '',
            loadRooms: () async {
              calls++;
              if (calls == 1) throw StateError('offline');
              return [];
            })));
    await tester.pumpAndSettle();
    expect(find.text('Não foi possível carregar as turmas'), findsOneWidget);
    expect(find.text('Nenhuma turma por aqui ainda'), findsNothing);
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Nenhuma turma por aqui ainda'), findsOneWidget);
  });

  testWidgets(
      'textOnly chat skips auxiliary reads and blocks keyboard submission',
      (tester) async {
    var requests = 0;
    await tester.pumpWidget(MaterialApp(
        home: HolmiumScreen(
      loadRooms: () async {
        requests++;
        return [];
      },
      academicRequest: (_, __) async {
        requests++;
        return {};
      },
      holmiumService: HolmiumService(
        chatAccess: const HolmiumChatAccess(
            remoteServicesEnabled: true,
            chatEnabled: true,
            authorized: true,
            textOnly: true),
        request: (_, __) async {
          requests++;
          return {'text': 'Resposta'};
        },
      ),
    )));
    await tester.pumpAndSettle();
    final input = tester.widget<TextField>(find.byType(TextField));
    expect(input.enabled, isFalse);
    input.onSubmitted!('Oi');
    await tester.pumpAndSettle();
    expect(requests, 0);
    expect(find.textContaining('somente a melhoria de texto'), findsOneWidget);
    expect(find.text('Aviso de Privacidade'), findsNothing);
  });

  testWidgets('missing room loader is unavailable rather than confirmed empty',
      (tester) async {
    await tester
        .pumpWidget(const MaterialApp(home: SubjectsScreen(classroomId: '')));
    await tester.pumpAndSettle();
    expect(find.text('Não foi possível carregar as turmas'), findsOneWidget);
    expect(find.text('Nenhuma turma por aqui ainda'), findsNothing);
    expect(find.text('Tentar novamente'), findsOneWidget);
  });
}
