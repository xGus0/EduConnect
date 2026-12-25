import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/screens/document_viewer_screen.dart';

void main() {
  testWidgets('renders document viewer screen with headers and content',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: DocumentViewerScreen(
          title: 'Plano de Ensino 2026',
          subjectName: 'BIOLOGIA II',
          uploadDate: '04/02/2026',
          fileSize: '1.2 MB',
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify Title & Badges
    expect(find.text('Plano de Ensino 2026'), findsOneWidget);
    expect(find.text('BIOLOGIA II'), findsOneWidget);
    expect(find.text('Publicado em 04/02/2026 • 1.2 MB'), findsOneWidget);

    // Acesso externo removido de todos os formatos
    expect(find.byTooltip('Abrir em app externo'), findsNothing);
    expect(find.textContaining('Arquivo original indisponível'), findsOneWidget);
    expect(find.textContaining('EMENTA E ORIENTAÇÕES'), findsNothing);
  });
}
