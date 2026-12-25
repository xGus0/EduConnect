import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/services/academic_activities_catalog.dart';
import 'package:educonnect/services/home_feed.dart';

void main() {
  group('AcademicActivitiesCatalog - Subject and Room Resolution', () {
    test('resolves subjectId from explicit UUID', () {
      const uuid = 'b5009eeb-f488-4833-ad0d-466bb378918d';
      expect(AcademicActivitiesCatalog.resolveSubjectId(subjectId: uuid), uuid);
    });

    test('resolves subjectId from disciplina name', () {
      expect(
        AcademicActivitiesCatalog.resolveSubjectId(disciplina: 'BIOLOGIA II'),
        'b5009eeb-f488-4833-ad0d-466bb378918d',
      );
      expect(
        AcademicActivitiesCatalog.resolveSubjectId(disciplina: 'Físico-Química'),
        'bf9dc0d3-b014-4641-ae0e-56b7491fd038',
      );
      expect(
        AcademicActivitiesCatalog.resolveSubjectId(disciplina: 'LÍNGUA PORTUGUESA II'),
        'ab0bdcdd-5fd0-4291-b1bf-2b3c6881b661',
      );
      expect(
        AcademicActivitiesCatalog.resolveSubjectId(disciplina: 'REDAÇÃO II'),
        'f4a7737b-a7b4-47a1-bee8-143a023e39a2',
      );
    });

    test('resolves subjectId from caminho path segments', () {
      const caminho =
          'b48bc65f-235b-4c3b-a95f-9d7d6aae330c/bf9dc0d3-b014-4641-ae0e-56b7491fd038/1937105-Aula.pdf';
      expect(
        AcademicActivitiesCatalog.resolveSubjectId(caminho: caminho),
        'bf9dc0d3-b014-4641-ae0e-56b7491fd038',
      );
    });

    test('returns null for unresolvable subject, never empty string', () {
      expect(AcademicActivitiesCatalog.resolveSubjectId(subjectId: null), isNull);
      expect(AcademicActivitiesCatalog.resolveSubjectId(subjectId: ''), isNull);
      expect(AcademicActivitiesCatalog.resolveSubjectId(subjectId: '   '), isNull);
      expect(AcademicActivitiesCatalog.resolveSubjectId(disciplina: 'Desconhecida'), isNull);
    });

    test('rejects invalid explicit UUID and ambiguous partial disciplina', () {
      expect(AcademicActivitiesCatalog.resolveSubjectId(subjectId: 'not-a-uuid'), isNull);
      expect(AcademicActivitiesCatalog.resolveSubjectId(subjectId: '12345'), isNull);
      expect(AcademicActivitiesCatalog.resolveSubjectId(disciplina: 'II'), isNull);
      expect(
        AcademicActivitiesCatalog.resolveSubjectId(disciplina: 'Física'),
        '06544ff4-e059-4c81-bbc7-4ae089831893',
      );
      expect(
        AcademicActivitiesCatalog.resolveSubjectId(disciplina: 'Educação Física'),
        '7cd14b4d-c6c1-4bcc-b9d3-29dc4bd5e6d5',
      );
    });

    test('contradictory room_id and caminho does not authorize', () {
      const roomA = 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c';
      const roomB = '22222222-2222-2222-2222-222222222222';
      final contradictoryRow = {
        'room_id': roomB,
        'caminho': '$roomA/bf9dc0d3-b014-4641-ae0e-56b7491fd038/doc.pdf',
      };
      expect(AcademicActivitiesCatalog.matchesRoom(contradictoryRow, roomA), isFalse);
      expect(AcademicActivitiesCatalog.matchesRoom(contradictoryRow, roomB), isFalse);
    });

    test('matches room correctly from room_id or caminho', () {
      const roomId = 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c';
      expect(
        AcademicActivitiesCatalog.matchesRoom(
          {'room_id': roomId},
          roomId,
        ),
        isTrue,
      );
      expect(
        AcademicActivitiesCatalog.matchesRoom(
          {
            'caminho':
                '$roomId/bf9dc0d3-b014-4641-ae0e-56b7491fd038/doc.pdf',
          },
          roomId,
        ),
        isTrue,
      );
      expect(
        AcademicActivitiesCatalog.matchesRoom(
          {
            'caminho':
                'other-room/bf9dc0d3-b014-4641-ae0e-56b7491fd038/doc.pdf',
          },
          roomId,
        ),
        isFalse,
      );
    });
  });

  group('AcademicActivitiesCatalog - Parsing and Normalization', () {
    test('parses Supabase public.atividades row into HomeFeedItem', () {
      final row = {
        'id': '9b316d46-a425-488d-a4b7-14c92fa4e76d',
        'subject_id': 'ab0bdcdd-5fd0-4291-b1bf-2b3c6881b661',
        'disciplina': 'LÍNGUA PORTUGUESA II',
        'titulo': 'Crase',
        'data': '22/10/2026',
        'caminho':
            'b48bc65f-235b-4c3b-a95f-9d7d6aae330c/ab0bdcdd-5fd0-4291-b1bf-2b3c6881b661/1975264-Crase.pptx.pdf',
        'created_at': '2026-10-23T21:06:29.288969+00:00',
      };

      final item = AcademicActivitiesCatalog.fromRow(
        row,
        defaultRoomId: 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c',
      );

      expect(item, isNotNull);
      expect(item!.id, 'material:9b316d46-a425-488d-a4b7-14c92fa4e76d');
      expect(item.title, 'Crase');
      expect(item.body, 'LÍNGUA PORTUGUESA II • 22/10/2026');
      expect(item.kind, HomeFeedKind.material);
      expect(item.roomId, 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c');
      expect(item.subjectId, 'ab0bdcdd-5fd0-4291-b1bf-2b3c6881b661');
      expect(item.createdAt, DateTime.parse('2026-10-23T21:06:29.288969+00:00'));
    });

    test('parses Edge Function materials row into HomeFeedItem', () {
      final row = {
        'id': 'edge-material-1',
        'room_id': 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c',
        'subject_id': 'bf9dc0d3-b014-4641-ae0e-56b7491fd038',
        'title': 'Lista de Exercícios',
        'body': 'Material complementar',
        'status': 'published',
        'created_at': '2026-10-20T10:00:00Z',
      };

      final item = AcademicActivitiesCatalog.fromRow(
        row,
        defaultRoomId: 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c',
      );

      expect(item, isNotNull);
      expect(item!.id, 'materials:edge-material-1');
      expect(item.title, 'Lista de Exercícios');
      expect(item.body, 'Material complementar');
      expect(item.roomId, 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c');
      expect(item.subjectId, 'bf9dc0d3-b014-4641-ae0e-56b7491fd038');
    });

    test('ignores archived items', () {
      final row = {
        'id': 'archived-item',
        'title': 'Arquivo antigo',
        'status': 'archived',
        'room_id': 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c',
      };
      expect(
        AcademicActivitiesCatalog.fromRow(
          row,
          defaultRoomId: 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c',
        ),
        isNull,
      );
    });

    test('fromRow enforces published-only status contract and rejects pending/deleted/unknown', () {
      const room = 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c';
      for (final badStatus in ['pending', 'deleted', 'unknown', 'draft', 'archived']) {
        final row = {
          'id': 'edge-1',
          'room_id': room,
          'title': 'Material',
          'status': badStatus,
        };
        expect(AcademicActivitiesCatalog.fromRow(row, defaultRoomId: room), isNull);
      }
    });

    test('fromRow accepts legacy row without status only when real titulo and caminho exist', () {
      const room = 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c';
      final missingCaminho = {
        'id': 'legacy-1',
        'titulo': 'Sem caminho',
      };
      expect(AcademicActivitiesCatalog.fromRow(missingCaminho, defaultRoomId: room), isNull);

      final missingTitulo = {
        'id': 'legacy-2',
        'caminho': '$room/sub/doc.pdf',
      };
      expect(AcademicActivitiesCatalog.fromRow(missingTitulo, defaultRoomId: room), isNull);
    });
  });
}
