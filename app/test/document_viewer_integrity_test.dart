import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/screens/document_viewer_screen.dart';

void main() {
  testWidgets('missing original shows unavailable, never invented academic text', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: DocumentViewerScreen(title: 'Material original', subjectName: 'Química')));
    expect(find.textContaining('EMENTA E ORIENTAÇÕES'), findsNothing);
    expect(find.textContaining('Arquivo original indisponível'), findsOneWidget);
    expect(find.byTooltip('Abrir em app externo'), findsNothing);
    expect(find.text('Download'), findsNothing);
    expect(find.text('Compartilhar'), findsNothing);
    expect(find.textContaining('PDF gerado'), findsNothing);
  });
}
