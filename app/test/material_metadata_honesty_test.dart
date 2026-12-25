import 'package:educonnect/models/subject.dart';
import 'package:educonnect/screens/document_viewer_screen.dart';
import 'package:educonnect/screens/subject_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _subject = Subject(
  id: 'quimica',
  name: 'Química',
  teacherName: '',
  progress: 0,
  color: Colors.teal,
  icon: Icons.book,
);

void main() {
  for (final missing in ['', '   ', 'Não informado', 'Não informada']) {
    for (final present in ['', 'date', 'size']) {
      testWidgets('viewer filters [$missing] with $present present',
          (tester) async {
        await tester.pumpWidget(MaterialApp(
            home: DocumentViewerScreen(
          title: 'Material',
          subjectName: 'Química',
          kind: missing,
          uploadDate: present == 'date' ? '04/02/2026' : missing,
          fileSize: present == 'size' ? '1.2 MB' : missing,
          fileUrl: 'https://example.com/original',
        )));
        final labels = tester
            .widgetList<Text>(find.byType(Text))
            .map((text) => text.data)
            .whereType<String>()
            .toList();
        expect(
            labels.any((label) => label.toLowerCase().contains('não informad')),
            isFalse);
        expect(labels, isNot(contains('Publicado em $missing • $missing')));
        expect(labels, isNot(contains('')));
        expect(find.textContaining('•'), findsNothing);
        if (present == 'date') {
          expect(find.text('Publicado em 04/02/2026'), findsOneWidget);
        }
        if (present == 'size') {
          expect(find.text('1.2 MB'), findsOneWidget);
        }
        expect(find.byTooltip('Abrir em app externo'), findsNothing);
        expect(find.textContaining('Arquivo original indisponível'), findsOneWidget);
        expect(find.text('Download'), findsNothing);
        expect(find.text('Compartilhar'), findsNothing);
      });
    }
  }
  for (final missing in ['', '   ', 'Não informado', 'Não informada']) {
    testWidgets(
        'material omits missing metadata [$missing] and keeps original access',
        (tester) async {
      Uri? opened;
      await tester.pumpWidget(MaterialApp(
          home: SubjectDetailScreen(
        subjectId: _subject.id,
        subject: _subject,
        scheduleItems: const [],
        materials: [
          SubjectMaterial(
              id: 'm',
              title: 'Material original',
              uploadDate: missing,
              fileSize: missing,
              url: 'https://example.com/original')
        ],
        onOpenUrl: (uri) async {
          opened = uri;
        },
      )));
      await tester.pumpAndSettle();
      final card = find.byType(Card);
      final labels = tester
          .widgetList<Text>(
              find.descendant(of: card, matching: find.byType(Text)))
          .map((text) => text.data)
          .whereType<String>()
          .toList();
      expect(labels, isNot(contains(missing)));
      expect(labels, isNot(contains('PDF')));
      expect(labels, isNot(contains('•')));
      // Acesso ao original agora está no menu do material, não num botão fixo.
      await tester.tap(find.byKey(const ValueKey('material-menu-m')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Baixar arquivo'));
      await tester.pumpAndSettle();
      expect(opened.toString(), 'https://example.com/original');
    });
  }
}
