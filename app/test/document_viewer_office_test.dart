import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:educonnect/screens/document_viewer_screen.dart';
import 'package:educonnect/services/material_files.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List makeZip(Map<String, String> files) {
  final archive = Archive();
  for (final entry in files.entries) {
    final bytes = utf8.encode(entry.value);
    archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  group('DocumentViewerScreen Office & Text rendering', () {
    testWidgets('renders DOCX with simplified reading banner and structured blocks', (tester) async {
      const docxXml = '''<?xml version="1.0" encoding="UTF-8"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p>
      <w:pPr><w:pStyle w:val="Heading1"/></w:pPr>
      <w:r><w:t>Termoquímica Básica</w:t></w:r>
    </w:p>
    <w:p>
      <w:r><w:t>A entalpia padrão de formação é definida a 25 °C e 1 atm.</w:t></w:r>
    </w:p>
  </w:body>
</w:document>''';
      final bytes = makeZip({'word/document.xml': docxXml});
      final loaded = LoadedMaterialFile(
        bytes,
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'termoquimica.docx',
      );

      await tester.pumpWidget(MaterialApp(
        home: DocumentViewerScreen(
          title: 'Termoquímica',
          subjectName: 'Química',
          initialLoaded: loaded,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Termoquímica'), findsOneWidget);
      expect(find.text('Química'), findsOneWidget);
      expect(find.textContaining('Leitura simplificada'), findsOneWidget);
      expect(find.text('Termoquímica Básica'), findsOneWidget);
      expect(find.text('A entalpia padrão de formação é definida a 25 °C e 1 atm.'), findsOneWidget);
    });

    testWidgets('renders PPTX with slide counter and next/prev navigation', (tester) async {
      const s1 = '''<?xml version="1.0"?>
<p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
  <p:cSld><p:spTree><p:sp>
    <p:nvSpPr><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr>
    <p:txBody><a:p><a:r><a:t>Slide Inicial</a:t></a:r></a:p></p:txBody>
  </p:sp></p:spTree></p:cSld>
</p:sld>''';

      const s2 = '''<?xml version="1.0"?>
<p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
  <p:cSld><p:spTree><p:sp>
    <p:nvSpPr><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr>
    <p:txBody><a:p><a:r><a:t>Slide Final</a:t></a:r></a:p></p:txBody>
  </p:sp></p:spTree></p:cSld>
</p:sld>''';

      final bytes = makeZip({'ppt/slides/slide1.xml': s1, 'ppt/slides/slide2.xml': s2});
      final loaded = LoadedMaterialFile(
        bytes,
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
        'apresentacao.pptx',
      );

      await tester.pumpWidget(MaterialApp(
        home: DocumentViewerScreen(
          title: 'Apresentação',
          subjectName: 'Química',
          initialLoaded: loaded,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('Slide 1 de 2'), findsOneWidget);
      expect(find.text('Slide Inicial'), findsOneWidget);

      // Tap Next
      await tester.tap(find.byTooltip('Próximo slide'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Slide 2 de 2'), findsOneWidget);
      expect(find.text('Slide Final'), findsOneWidget);
    });

    testWidgets('renders XLSX with sheet tab and cells', (tester) async {
      const wb = '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheets><sheet name="Tabela 1" sheetId="1"/></sheets></workbook>';
      const ws = '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData><row r="1"><c r="A1"><v>Elemento</v></c><c r="B1"><v>Massa</v></c></row><row r="2"><c r="A2"><v>Carbono</v></c><c r="B2"><v>12</v></c></row></sheetData></worksheet>';
      final bytes = makeZip({'xl/workbook.xml': wb, 'xl/worksheets/sheet1.xml': ws});

      final loaded = LoadedMaterialFile(
        bytes,
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'dados.xlsx',
      );

      await tester.pumpWidget(MaterialApp(
        home: DocumentViewerScreen(
          title: 'Dados Químicos',
          subjectName: 'Química',
          initialLoaded: loaded,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Tabela 1'), findsOneWidget);
      expect(find.text('Elemento'), findsOneWidget);
      expect(find.text('Massa'), findsOneWidget);
      expect(find.text('Carbono'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
    });

    testWidgets('renders XLSX with uneven/sparse row widths without Table assertion error', (tester) async {
      const wb = '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheets><sheet name="Notas" sheetId="1"/></sheets></workbook>';
      // Row 1 has 3 columns, Row 2 has 1 column
      const ws = '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData><row r="1"><c r="A1"><v>Nome</v></c><c r="B1"><v>N1</v></c><c r="C1"><v>N2</v></c></row><row r="2"><c r="A2"><v>Carlos</v></c></row></sheetData></worksheet>';
      final bytes = makeZip({'xl/workbook.xml': wb, 'xl/worksheets/sheet1.xml': ws});

      final loaded = LoadedMaterialFile(
        bytes,
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'notas.xlsx',
      );

      await tester.pumpWidget(MaterialApp(
        home: DocumentViewerScreen(
          title: 'Notas',
          subjectName: 'Química',
          initialLoaded: loaded,
        ),
      ));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Carlos'), findsOneWidget);
    });

    testWidgets('renders plain text files cleanly', (tester) async {
      final bytes = Uint8List.fromList(utf8.encode('Linha de texto explicativa sobre reações.'));
      final loaded = LoadedMaterialFile(bytes, 'text/plain', 'resumo.txt');

      await tester.pumpWidget(MaterialApp(
        home: DocumentViewerScreen(
          title: 'Resumo',
          subjectName: 'Química',
          initialLoaded: loaded,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Linha de texto explicativa sobre reações.'), findsOneWidget);
    });

    testWidgets('renders honest legacy fallback for .doc / .xls / .ppt files', (tester) async {
      final bytes = Uint8List.fromList([0xD0, 0xCF, 0x11, 0xE0]);
      final loaded = LoadedMaterialFile(bytes, 'application/msword', 'antigo.doc');

      await tester.pumpWidget(MaterialApp(
        home: DocumentViewerScreen(
          title: 'Arquivo Antigo',
          subjectName: 'Química',
          initialLoaded: loaded,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('Este formato não é exibido no app'), findsOneWidget);
      expect(find.text('Abrir no app externo'), findsNothing);
      expect(find.text('Download'), findsOneWidget);
      expect(find.text('Compartilhar'), findsOneWidget);
    });
  });
}
