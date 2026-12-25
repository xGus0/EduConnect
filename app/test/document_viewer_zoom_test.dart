import 'dart:io';
import 'dart:typed_data';

import 'package:educonnect/screens/document_viewer_screen.dart';
import 'package:educonnect/services/material_files.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pdfrx/pdfrx.dart';

Uint8List createValidPdfBytes() {
  const pdf = '%PDF-1.4\n'
      '1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n'
      '2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n'
      '3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 300] /Resources <<>> >>\nendobj\n'
      'xref\n0 4\n0000000000 65535 f \n0000000010 00000 n \n0000000059 00000 n \n0000000116 00000 n \n'
      'trailer\n<< /Size 4 /Root 1 0 R >>\nstartxref\n201\n%%EOF\n';
  return Uint8List.fromList(pdf.codeUnits);
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    Pdfrx.cacheDirectoryPath = Directory.systemTemp.path;
    await pdfrxInitialize();
  });

  group('DocumentViewerScreen Redesign 1.7b5 (Zoom & External removal)', () {
    testWidgets('renders PDF zoom controls and verifies real zoom changes', (tester) async {
      await binding.setSurfaceSize(const Size(600, 800));
      addTearDown(() => binding.setSurfaceSize(null));

      final loaded = LoadedMaterialFile(
        createValidPdfBytes(),
        'application/pdf',
        'documento_aula.pdf',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: DocumentViewerScreen(
            title: 'Material de Aula',
            subjectName: 'História',
            initialLoaded: loaded,
          ),
        ),
      );
      await tester.pump();

      // Find PdfViewer and get its controller
      expect(find.byType(PdfViewer), findsOneWidget);
      final pdfViewer = tester.widget<PdfViewer>(find.byType(PdfViewer));
      final controller = pdfViewer.controller!;

      // Wait for controller to be ready and laid out
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        if (controller.isReady) {
          try {
            if (controller.alternativeFitScale != null) break;
          } catch (_) {}
        }
      }
      await tester.pump();

      expect(controller.isReady, isTrue);

      // Controls exist
      expect(find.byTooltip('Diminuir zoom'), findsOneWidget);
      expect(find.byTooltip('Aumentar zoom'), findsOneWidget);
      expect(find.byTooltip('Ajustar à largura'), findsOneWidget);

      final initialZoom = controller.currentZoom;
      final initialPercent = (initialZoom * 100).round();
      expect(find.text('$initialPercent%'), findsOneWidget);

      // Tap zoom in
      await tester.tap(find.byTooltip('Aumentar zoom'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(controller.currentZoom, greaterThan(initialZoom));
      final zoomedInPercent = (controller.currentZoom * 100).round();
      expect(find.text('$zoomedInPercent%'), findsOneWidget);

      // Tap zoom out
      final zoomedIn = controller.currentZoom;
      await tester.tap(find.byTooltip('Diminuir zoom'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(controller.currentZoom, lessThan(zoomedIn));
      final zoomedOutPercent = (controller.currentZoom * 100).round();
      expect(find.text('$zoomedOutPercent%'), findsOneWidget);

      // Tap fit to width
      await tester.tap(find.byTooltip('Ajustar à largura'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final fitMatrix = controller.calcMatrixFitWidthForPage(pageNumber: 1);
      expect(fitMatrix, isNotNull);
      expect((controller.currentZoom - fitMatrix!.zoom).abs(), lessThan(0.05));

      // External open actions must NOT exist anywhere
      expect(find.byTooltip('Abrir em app externo'), findsNothing);
      expect(find.text('Abrir no app externo'), findsNothing);
      expect(find.byIcon(LucideIcons.externalLink), findsNothing);
    });

    testWidgets('double-tap toggles between fit and zoomed states', (tester) async {
      await binding.setSurfaceSize(const Size(600, 800));
      addTearDown(() => binding.setSurfaceSize(null));

      final loaded = LoadedMaterialFile(
        createValidPdfBytes(),
        'application/pdf',
        'documento_aula.pdf',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: DocumentViewerScreen(
            title: 'Material de Aula',
            subjectName: 'História',
            initialLoaded: loaded,
          ),
        ),
      );
      await tester.pump();

      final pdfViewer = tester.widget<PdfViewer>(find.byType(PdfViewer));
      final controller = pdfViewer.controller!;

      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        if (controller.isReady) {
          try {
            if (controller.alternativeFitScale != null) break;
          } catch (_) {}
        }
      }
      await tester.pump();

      expect(controller.isReady, isTrue);

      // Verify onGeneralTap handles double tap
      final onGeneralTap = pdfViewer.params.onGeneralTap!;
      final BuildContext elementContext = tester.element(find.byType(PdfViewer));

      // Ensure we start at fit width
      await tester.tap(find.byTooltip('Ajustar à largura'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      final fitZoom = controller.currentZoom;

      // First double-tap zooms in past fit
      final handled1 = onGeneralTap(
        elementContext,
        controller,
        const PdfViewerGeneralTapHandlerDetails(
          type: PdfViewerGeneralTapType.doubleTap,
          localPosition: Offset(300, 400),
          documentPosition: Offset(150, 150),
          tapOn: PdfViewerPart.background,
        ),
      );
      expect(handled1, isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(controller.currentZoom, greaterThan(fitZoom * 1.5));

      // Second double-tap resets back to fit zoom
      final handled2 = onGeneralTap(
        elementContext,
        controller,
        const PdfViewerGeneralTapHandlerDetails(
          type: PdfViewerGeneralTapType.doubleTap,
          localPosition: Offset(300, 400),
          documentPosition: Offset(150, 150),
          tapOn: PdfViewerPart.background,
        ),
      );
      expect(handled2, isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(controller.currentZoom, closeTo(fitZoom, 0.05));
    });

    testWidgets('legacy format displays honest message without external action', (tester) async {
      final bytes = Uint8List.fromList([0xD0, 0xCF, 0x11, 0xE0]);
      final loaded = LoadedMaterialFile(bytes, 'application/msword', 'trabalho.doc');

      await tester.pumpWidget(
        MaterialApp(
          home: DocumentViewerScreen(
            title: 'Trabalho Escolar',
            subjectName: 'História',
            initialLoaded: loaded,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Honest explanation for unsupported formats
      expect(
        find.textContaining('Este formato não é exibido no app. Baixe ou compartilhe para abrir onde preferir.'),
        findsOneWidget,
      );

      // Must NOT contain external opening option
      expect(find.text('Abrir no app externo'), findsNothing);
      expect(find.byTooltip('Abrir em app externo'), findsNothing);
      expect(find.byIcon(LucideIcons.externalLink), findsNothing);

      // Download and share actions preserved
      expect(find.text('Download'), findsOneWidget);
      expect(find.text('Compartilhar'), findsOneWidget);
    });

    testWidgets('error state does not expose technical raw exception details', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: DocumentViewerScreen(
            title: 'Documento Quebrado',
            subjectName: 'Física',
            // No fileRef or fileUrl => indisponível
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Does not show external button
      expect(find.byTooltip('Abrir em app externo'), findsNothing);
      expect(find.byIcon(LucideIcons.externalLink), findsNothing);

      // Clean message
      expect(find.textContaining('Arquivo original indisponível'), findsOneWidget);
      // Ensure no raw exception strings leaked
      expect(find.textContaining('Exception:'), findsNothing);
      expect(find.textContaining('Error:'), findsNothing);
    });
  });
}
