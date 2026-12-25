import 'package:educonnect/services/holmium_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const roomId = 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c';
  final uuidRegex = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  group('HolmiumService', () {
    test('malformed successful text is rejected with domain error', () async {
      final service = HolmiumService(
          chatAccess: const HolmiumChatAccess(
              remoteServicesEnabled: true,
              chatEnabled: true,
              authorized: true,
              textOnly: false),
          request: (_, __) async => {'text': 42});
      await expectLater(service.sendMessage(roomId: roomId, text: 'Olá'),
          throwsA(isA<HolmiumException>()));
    });
    test('malformed reference is ignored without losing valid response',
        () async {
      final service = HolmiumService(
          chatAccess: const HolmiumChatAccess(
              remoteServicesEnabled: true,
              chatEnabled: true,
              authorized: true,
              textOnly: false),
          request: (_, __) async => {
                'text': 'Resposta',
                'references': [
                  {'type': 42, 'id': false}
                ],
              });
      final result = await service.sendMessage(roomId: roomId, text: 'Olá');
      expect(result.references, isEmpty);
    });
    test('sends chat request with valid UUID request_id and room_id', () async {
      String? capturedAction;
      Map<String, dynamic>? capturedPayload;

      final service = HolmiumService(
        chatAccess: const HolmiumChatAccess(
            remoteServicesEnabled: true,
            chatEnabled: true,
            authorized: true,
            textOnly: false),
        request: (action, payload) async {
          capturedAction = action;
          capturedPayload = payload;
          return {
            'text': 'Olá! Em que posso ajudar?',
            'references': [],
          };
        },
      );

      final response = await service.sendMessage(
        roomId: roomId,
        text: 'Quais são as tarefas de hoje?',
      );

      expect(capturedAction, 'chat');
      expect(capturedPayload!['room_id'], roomId);
      expect(capturedPayload!['text'], 'Quais são as tarefas de hoje?');
      expect(
          uuidRegex.hasMatch(capturedPayload!['request_id'] as String), isTrue);
      expect(response.text, 'Olá! Em que posso ajudar?');
      expect(response.references, isEmpty);
    });

    test('parses single and multiple references matching selected room',
        () async {
      const eventId = '11111111-2222-4333-8444-555555555555';
      const noticeId = '22222222-3333-4444-8555-666666666666';

      final service = HolmiumService(
        chatAccess: const HolmiumChatAccess(
            remoteServicesEnabled: true,
            chatEnabled: true,
            authorized: true,
            textOnly: false),
        request: (action, payload) async => {
          'text': 'Aqui estão os registros encontrados:',
          'references': [
            {
              'type': 'event',
              'id': eventId,
              'room_id': roomId,
              'title': 'Prova de Química Orgânica',
              'subject_id': 'quim-qorg-2',
              'date': '2026-11-05',
              'description': 'Capítulo 4 e 5',
            },
            {
              'type': 'notice',
              'id': noticeId,
              'room_id': roomId,
              'title': 'Aviso sobre Feira de Ciências',
              'date': '2026-11-02',
            },
          ],
        },
      );

      final response = await service.sendMessage(
        roomId: roomId,
        text: 'O que temos nesta semana?',
      );

      expect(response.references.length, 2);
      expect(response.references[0].type, 'event');
      expect(response.references[0].id, eventId);
      expect(response.references[0].title, 'Prova de Química Orgânica');
      expect(response.references[0].subjectId, 'quim-qorg-2');
      expect(response.references[0].date, '2026-11-05');
      expect(response.references[0].description, 'Capítulo 4 e 5');

      expect(response.references[1].type, 'notice');
      expect(response.references[1].id, noticeId);
      expect(response.references[1].title, 'Aviso sobre Feira de Ciências');
    });

    test('rejects cross-room and malformed references strictly', () async {
      const validId = '11111111-2222-4333-8444-555555555555';
      const otherRoom = '99999999-9999-4999-8999-999999999999';

      final service = HolmiumService(
        chatAccess: const HolmiumChatAccess(
            remoteServicesEnabled: true,
            chatEnabled: true,
            authorized: true,
            textOnly: false),
        request: (action, payload) async => {
          'text': 'Resultados filtrados:',
          'references': [
            // Valid reference
            {
              'type': 'material',
              'id': validId,
              'room_id': roomId,
              'title': 'Apostila de Termoquímica',
            },
            // Cross-room: wrong room_id
            {
              'type': 'event',
              'id': 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
              'room_id': otherRoom,
              'title': 'Evento de outra turma',
            },
            // Malformed id (not UUID)
            {
              'type': 'notice',
              'id': 'invalid-uuid-123',
              'room_id': roomId,
              'title': 'Aviso malformado',
            },
            // Invalid type
            {
              'type': 'random_type',
              'id': 'bbbbbbbb-cccc-4ddd-8eee-ffffffffffff',
              'room_id': roomId,
              'title': 'Tipo desconhecido',
            },
            // Missing title
            {
              'type': 'material',
              'id': 'cccccccc-dddd-4eee-8fff-000000000000',
              'room_id': roomId,
              'title': '',
            },
          ],
        },
      );

      final response = await service.sendMessage(
        roomId: roomId,
        text: 'Materiais',
      );

      expect(response.references.length, 1);
      expect(response.references.first.title, 'Apostila de Termoquímica');
    });

    test('throws HolmiumException when assistant returns empty response',
        () async {
      final service = HolmiumService(
        chatAccess: const HolmiumChatAccess(
            remoteServicesEnabled: true,
            chatEnabled: true,
            authorized: true,
            textOnly: false),
        request: (action, payload) async => {
          'text': '   ',
          'references': [],
          'proposals': [],
        },
      );

      expect(
        () => service.sendMessage(roomId: roomId, text: 'Olá'),
        throwsA(isA<HolmiumException>()),
      );
    });

    test('throws HolmiumException on server error or unavailable state',
        () async {
      final service = HolmiumService(
        chatAccess: const HolmiumChatAccess(
            remoteServicesEnabled: true,
            chatEnabled: true,
            authorized: true,
            textOnly: false),
        request: (action, payload) async =>
            throw Exception('503 Service Unavailable'),
      );

      expect(
        () => service.sendMessage(roomId: roomId, text: 'Olá'),
        throwsA(isA<HolmiumException>()),
      );
    });

    test('parses write proposals as unexecuted drafts', () async {
      const proposalId = '33333333-4444-4555-8666-777777777777';
      final service = HolmiumService(
        chatAccess: const HolmiumChatAccess(
            remoteServicesEnabled: true,
            chatEnabled: true,
            authorized: true,
            textOnly: false),
        request: (action, payload) async => {
          'text': 'Posso criar um rascunho de aviso se você quiser.',
          'proposals': [
            {
              'id': proposalId,
              'tool': 'notices_draft_publish',
              'arguments': {
                'title': 'Rascunho de Aviso',
                'body': 'Corpo do aviso proposto',
              },
              'status': 'pending',
            }
          ],
        },
      );

      final response =
          await service.sendMessage(roomId: roomId, text: 'Crie um aviso');
      expect(response.proposals.length, 1);
      expect(response.proposals.first.id, proposalId);
      expect(response.proposals.first.tool, 'notices_draft_publish');
      expect(response.proposals.first.status, 'pending');
    });

    test('improves text using clean_text / correct_calendar action', () async {
      final service = HolmiumService(
        request: (action, payload) async {
          expect(action, 'clean_text');
          expect(payload['room_id'], roomId);
          expect(payload['text'], 'texto com   erros');
          expect(payload['purpose'], 'calendar');
          return {'text': 'Texto corrigido e formatado.'};
        },
      );

      final result = await service.improveText(
        action: 'clean_text',
        roomId: roomId,
        text: 'texto com   erros',
        purpose: 'calendar',
      );

      expect(result, 'Texto corrigido e formatado.');
    });
  });
}
