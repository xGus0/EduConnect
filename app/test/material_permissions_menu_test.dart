import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/models/subject.dart';
import 'package:educonnect/screens/subject_detail_screen.dart';
import 'package:educonnect/services/material_files.dart';

const _roomId = 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c';
const _subjectId = '02cc9e87-97c0-449c-9bd6-3f798f5889c7';

SubjectMaterial _replacedMaterial() => const SubjectMaterial(
      id: 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
      title: 'Apostila de Termoquímica',
      uploadDate: '27/10/2026',
      fileSize: '2.5 MB',
      fileSizeBytes: 2621440,
      mimeType: 'application/pdf',
      storagePath: '$_roomId/u1/original.pdf',
      fileRef: MaterialFileRef(
        materialId: 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
        roomId: _roomId,
        subjectId: _subjectId,
        accountId: 'acc-1',
        version: 3,
        storageBucket: 'materiais',
        storagePath: '$_roomId/u1/original.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 2621440,
        fileName: 'original.pdf',
      ),
    );

Widget _screen({required bool canManage}) => MaterialApp(
      home: SubjectDetailScreen(
        subjectId: _subjectId,
        roomId: _roomId,
        subject: const Subject(
          id: _subjectId,
          name: 'FÍSICO-QUÍMICA',
          teacherName: 'Karyna Oliveira Lucena',
          progress: 0,
          color: Colors.transparent,
          icon: Icons.science_outlined,
          roomCode: 'SALA 11 B1',
          weeklyClasses: 3,
        ),
        materials: [_replacedMaterial()],
        scheduleItems: const [],
        canManageMaterials: canManage,
      ),
    );

void main() {
  testWidgets('sem permissão o menu não oferece editar/substituir/remover',
      (tester) async {
    await tester.pumpWidget(_screen(canManage: false));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(
        const ValueKey('material-menu-aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee')));
    await tester.pumpAndSettle();

    // Sem o item "Abrir no app": abrir é papel do botão "Ler no App".
    expect(find.text('Abrir no app'), findsNothing);
    expect(find.text('Baixar arquivo'), findsOneWidget);
    expect(find.text('Substituir arquivo'), findsNothing);
    expect(find.text('Remover material'), findsNothing);
    expect(find.text('Mover para outra matéria'), findsNothing);
  });

  testWidgets('líder/dev vê substituir, mover e remover no menu',
      (tester) async {
    await tester.pumpWidget(_screen(canManage: true));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(
        const ValueKey('material-menu-aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee')));
    await tester.pumpAndSettle();

    expect(find.text('Substituir arquivo'), findsOneWidget);
    expect(find.text('Mover para outra matéria'), findsOneWidget);
    expect(find.text('Remover material'), findsOneWidget);
  });

  testWidgets('remover pede confirmação antes de arquivar', (tester) async {
    await tester.pumpWidget(_screen(canManage: true));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(
        const ValueKey('material-menu-aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remover material'));
    await tester.pumpAndSettle();

    expect(find.text('Remover material'), findsOneWidget); // título do diálogo
    expect(find.textContaining('sairá da lista da disciplina'), findsOneWidget);
    expect(find.text('Cancelar'), findsOneWidget);
    // Cancelar não dispara rede nem remove o card.
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('Apostila de Termoquímica'), findsWidgets);
  });

  testWidgets('o botão de celular e as setas saíram do card', (tester) async {
    await tester.pumpWidget(_screen(canManage: true));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Baixar Apostila de Termoquímica'), findsNothing);
    expect(find.byIcon(Icons.smartphone), findsNothing);
    expect(find.byKey(const ValueKey('move-material-aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee')),
        findsNothing);
  });
}
