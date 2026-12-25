import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:educonnect/services/office_reader.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List createZipArchive(Map<String, List<int>> entries) {
  final archive = Archive();
  for (final entry in entries.entries) {
    archive.addFile(ArchiveFile(entry.key, entry.value.length, entry.value));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  group('OfficeReader', () {
    test('parses DOCX paragraphs, styled headings, bold/italic, and tables', () async {
      const xml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p>
      <w:pPr><w:pStyle w:val="Heading1"/></w:pPr>
      <w:r><w:t>Título da Apostila</w:t></w:r>
    </w:p>
    <w:p>
      <w:r>
        <w:rPr><w:b/><w:i/></w:rPr>
        <w:t>Texto em negrito e itálico.</w:t>
      </w:r>
    </w:p>
    <w:p>
      <w:pPr><w:numPr><w:ilvl w:val="0"/></w:numPr></w:pPr>
      <w:r><w:t>Item de lista 1</w:t></w:r>
    </w:p>
    <w:tbl>
      <w:tr>
        <w:tc><w:p><w:r><w:t>Coluna 1</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>Coluna 2</w:t></w:r></w:p></w:tc>
      </w:tr>
      <w:tr>
        <w:tc><w:p><w:r><w:t>Dado 1</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>Dado 2</w:t></w:r></w:p></w:tc>
      </w:tr>
    </w:tbl>
  </w:body>
</w:document>''';
      final bytes = createZipArchive({'word/document.xml': utf8.encode(xml)});
      final doc = await OfficeReader.read(bytes, 'application/vnd.openxmlformats-officedocument.wordprocessingml.document');

      expect(doc.kind, OfficeKind.text);
      expect(doc.title, 'Título da Apostila');
      expect(doc.blocks.length, 4);

      expect(doc.blocks[0].type, OfficeBlockType.title);
      expect(doc.blocks[0].text, 'Título da Apostila');
      expect(doc.blocks[0].level, 1);

      expect(doc.blocks[1].type, OfficeBlockType.paragraph);
      expect(doc.blocks[1].text, 'Texto em negrito e itálico.');
      expect(doc.blocks[1].isBold, isTrue);
      expect(doc.blocks[1].isItalic, isTrue);

      expect(doc.blocks[2].type, OfficeBlockType.bullet);
      expect(doc.blocks[2].text, 'Item de lista 1');

      expect(doc.blocks[3].type, OfficeBlockType.table);
      expect(doc.blocks[3].table?.rows, [
        ['Coluna 1', 'Coluna 2'],
        ['Dado 1', 'Dado 2'],
      ]);
    });

    test('parses PPTX slides in numerical order with titles and shapes', () async {
      const slide1 = '''<?xml version="1.0" encoding="UTF-8"?>
<p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"
       xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
  <p:cSld>
    <p:spTree>
      <p:sp>
        <p:nvSpPr><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr>
        <p:txBody><a:p><a:r><a:t>Introdução aos Polímeros</a:t></a:r></a:p></p:txBody>
      </p:sp>
      <p:sp>
        <p:txBody><a:p><a:r><a:t>Definição de monômeros e polímeros.</a:t></a:r></a:p></p:txBody>
      </p:sp>
    </p:spTree>
  </p:cSld>
</p:sld>''';

      const slide2 = '''<?xml version="1.0" encoding="UTF-8"?>
<p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"
       xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
  <p:cSld>
    <p:spTree>
      <p:sp>
        <p:nvSpPr><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr>
        <p:txBody><a:p><a:r><a:t>Classificação dos Polímeros</a:t></a:r></a:p></p:txBody>
      </p:sp>
      <p:sp>
        <p:txBody><a:p><a:r><a:t>Termofixos vs Termoplásticos.</a:t></a:r></a:p></p:txBody>
      </p:sp>
    </p:spTree>
  </p:cSld>
</p:sld>''';

      final bytes = createZipArchive({
        'ppt/slides/slide2.xml': utf8.encode(slide2),
        'ppt/slides/slide1.xml': utf8.encode(slide1),
      });

      final doc = await OfficeReader.read(bytes, 'application/vnd.openxmlformats-officedocument.presentationml.presentation');

      expect(doc.kind, OfficeKind.slides);
      expect(doc.slides, isNotNull);
      expect(doc.slides!.length, 2);
      expect(doc.slides![0].index, 1);
      expect(doc.slides![0].title, 'Introdução aos Polímeros');
      expect(doc.slides![0].blocks.map((b) => b.text).toList(), ['Definição de monômeros e polímeros.']);
      expect(doc.slides![1].index, 2);
      expect(doc.slides![1].title, 'Classificação dos Polímeros');
      expect(doc.slides![1].blocks.map((b) => b.text).toList(), ['Termofixos vs Termoplásticos.']);
    });

    test('parses XLSX worksheets, shared strings, and respects limits', () async {
      const workbook = '''<?xml version="1.0" encoding="UTF-8"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheets>
    <sheet name="Notas 1º Bimestre" sheetId="1" r:id="rId1"/>
  </sheets>
</workbook>''';

      const sharedStrings = '''<?xml version="1.0" encoding="UTF-8"?>
<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <si><t>Aluno</t></si>
  <si><t>Nota</t></si>
  <si><t>Gustavo Henderson</t></si>
</sst>''';

      const sheet1 = '''<?xml version="1.0" encoding="UTF-8"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>
    <row r="1">
      <c r="A1" t="s"><v>0</v></c>
      <c r="B1" t="s"><v>1</v></c>
    </row>
    <row r="2">
      <c r="A2" t="s"><v>2</v></c>
      <c r="B2"><v>10</v></c>
    </row>
  </sheetData>
</worksheet>''';

      final bytes = createZipArchive({
        'xl/workbook.xml': utf8.encode(workbook),
        'xl/sharedStrings.xml': utf8.encode(sharedStrings),
        'xl/worksheets/sheet1.xml': utf8.encode(sheet1),
      });

      final doc = await OfficeReader.read(bytes, 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');

      expect(doc.kind, OfficeKind.sheet);
      expect(doc.sheets, isNotNull);
      expect(doc.sheets!.length, 1);
      expect(doc.sheets![0].name, 'Notas 1º Bimestre');
      expect(doc.sheets![0].rows.length, 2);
      expect(doc.sheets![0].rows[0], ['Aluno', 'Nota']);
      expect(doc.sheets![0].rows[1], ['Gustavo Henderson', '10']);
    });

    test('parses ODT paragraphs, headings, and lists', () async {
      const content = '''<?xml version="1.0" encoding="UTF-8"?>
<office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
                         xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0">
  <office:body>
    <office:text>
      <text:h text:outline-level="1">Capítulo 1 - Química Orgânica</text:h>
      <text:p>Estudo dos compostos de carbono.</text:p>
      <text:list>
        <text:list-item><text:p>Hidrocarbonetos</text:p></text:list-item>
        <text:list-item><text:p>Funções oxigenadas</text:p></text:list-item>
      </text:list>
    </office:text>
  </office:body>
</office:document-content>''';

      final bytes = createZipArchive({
        'mimetype': utf8.encode('application/vnd.oasis.opendocument.text'),
        'content.xml': utf8.encode(content),
      });

      final doc = await OfficeReader.read(bytes, 'application/vnd.oasis.opendocument.text');

      expect(doc.kind, OfficeKind.text);
      expect(doc.title, 'Capítulo 1 - Química Orgânica');
      expect(doc.blocks.length, 4);
      expect(doc.blocks[0].type, OfficeBlockType.title);
      expect(doc.blocks[1].type, OfficeBlockType.paragraph);
      expect(doc.blocks[2].type, OfficeBlockType.bullet);
      expect(doc.blocks[2].text, 'Hidrocarbonetos');
      expect(doc.blocks[3].type, OfficeBlockType.bullet);
      expect(doc.blocks[3].text, 'Funções oxigenadas');
    });

    test('parses TXT and MD with UTF-8 and Latin-1 fallback', () async {
      final utf8Bytes = Uint8List.fromList(utf8.encode('Linha 1: Introdução\nLinha 2: Conceito'));
      final doc1 = await OfficeReader.read(utf8Bytes, 'text/plain');
      expect(doc1.kind, OfficeKind.text);
      expect(doc1.blocks.length, 2);
      expect(doc1.blocks[0].text, 'Linha 1: Introdução');
      expect(doc1.blocks[1].text, 'Linha 2: Conceito');

      // Latin-1 fallback (byte 0xE7 is 'ç' in latin-1, invalid in standalone utf-8)
      final latin1Bytes = Uint8List.fromList([76, 105, 110, 104, 97, 32, 231, 227, 111]); // "Linha ção"
      final doc2 = await OfficeReader.read(latin1Bytes, 'text/plain');
      expect(doc2.kind, OfficeKind.text);
      expect(doc2.blocks[0].text, 'Linha ção');
    });

    test('anti-abuse: rejects ZIP with more than 2000 entries', () async {
      final entries = <String, List<int>>{};
      for (int i = 0; i < 2001; i++) {
        entries['file_$i.txt'] = [65];
      }
      final bytes = createZipArchive(entries);
      expect(
        () => OfficeReader.read(bytes, 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'),
        throwsA(isA<OfficeReadException>().having((e) => e.message, 'message', contains('limite de entradas'))),
      );
    });

    test('anti-abuse: rejects ZIP exceeding 12 MiB uncompressed size', () async {
      // 13 MiB uncompressed
      final bigEntry = Uint8List(13 * 1024 * 1024);
      final bytes = createZipArchive({'big.xml': bigEntry});
      expect(
        () => OfficeReader.read(bytes, 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'),
        throwsA(isA<OfficeReadException>().having((e) => e.message, 'message', contains('12 MiB'))),
      );
    });

    test('anti-abuse: rejects XML entry exceeding 1 MiB', () async {
      final bigXml = Uint8List(1024 * 1024 + 10);
      final bytes = createZipArchive({'word/document.xml': bigXml});
      expect(
        () => OfficeReader.read(bytes, 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'),
        throwsA(isA<OfficeReadException>().having((e) => e.message, 'message', contains('1 MiB'))),
      );
    });

    test('anti-abuse: throws OfficeReadException on corrupted ZIP', () async {
      final corruptBytes = Uint8List.fromList([80, 75, 3, 4, 1, 2, 3, 4, 5]);
      expect(
        () => OfficeReader.read(corruptBytes, 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'),
        throwsA(isA<OfficeReadException>()),
      );
    });

    test('anti-abuse: rejects XML with deep nesting (> 32 levels)', () async {
      final sb = StringBuffer();
      for (int i = 0; i < 40; i++) {
        sb.write('<nested$i>');
      }
      sb.write('conteúdo');
      for (int i = 39; i >= 0; i--) {
        sb.write('</nested$i>');
      }
      final xml = '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:r><w:t>${sb.toString()}</w:t></w:r></w:p></w:body></w:document>';
      final bytes = createZipArchive({'word/document.xml': utf8.encode(xml)});
      expect(
        () => OfficeReader.read(bytes, 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'),
        throwsA(isA<OfficeReadException>().having((e) => e.message, 'message', contains('profundidade'))),
      );
    });

    test('anti-abuse: rejects XML with DTD / DOCTYPE / ENTITY declarations', () async {
      const xml = '''<?xml version="1.0"?>
<!DOCTYPE root [
  <!ENTITY test SYSTEM "file:///etc/passwd">
]>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body><w:p><w:r><w:t>&test;</w:t></w:r></w:p></w:body>
</w:document>''';
      final bytes = createZipArchive({'word/document.xml': utf8.encode(xml)});
      expect(
        () => OfficeReader.read(bytes, 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'),
        throwsA(isA<OfficeReadException>().having((e) => e.message, 'message', anyOf(contains('DTD'), contains('não permitidas'), contains('segurança')))),
      );
    });

    test('anti-abuse: rejects ZIP with path traversal entry (e.g. ../secret.txt)', () async {
      final bytes = createZipArchive({
        'word/document.xml': utf8.encode('<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:r><w:t>ok</w:t></w:r></w:p></w:body></w:document>'),
        '../secret.txt': utf8.encode('malicious'),
      });
      expect(
        () => OfficeReader.read(bytes, 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'),
        throwsA(isA<OfficeReadException>().having((e) => e.message, 'message', anyOf(contains('traversal'), contains('inválido'), contains('segurança')))),
      );
    });

    test('PPTX: respects presentation.xml.rels slide ordering over numeric naming', () async {
      // In this test, slide2.xml is the FIRST slide according to presentation.xml and presentation.xml.rels,
      // and slide1.xml is the SECOND slide.
      const presentationXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<p:presentation xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"
                xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <p:sldIdLst>
    <p:sldId id="256" r:id="rIdA"/>
    <p:sldId id="257" r:id="rIdB"/>
  </p:sldIdLst>
</p:presentation>''';

      const relsXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rIdA" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide2.xml"/>
  <Relationship Id="rIdB" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide1.xml"/>
</Relationships>''';

      const slide1Xml = '''<?xml version="1.0" encoding="UTF-8"?>
<p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
  <p:cSld><p:spTree><p:sp>
    <p:nvSpPr><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr>
    <p:txBody><a:p><a:r><a:t>Slide 1 (Segundo na Apresentação)</a:t></a:r></a:p></p:txBody>
  </p:sp></p:spTree></p:cSld>
</p:sld>''';

      const slide2Xml = '''<?xml version="1.0" encoding="UTF-8"?>
<p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
  <p:cSld><p:spTree><p:sp>
    <p:nvSpPr><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr>
    <p:txBody><a:p><a:r><a:t>Slide 2 (Primeiro na Apresentação)</a:t></a:r></a:p></p:txBody>
  </p:sp></p:spTree></p:cSld>
</p:sld>''';

      final bytes = createZipArchive({
        'ppt/presentation.xml': utf8.encode(presentationXml),
        'ppt/_rels/presentation.xml.rels': utf8.encode(relsXml),
        'ppt/slides/slide1.xml': utf8.encode(slide1Xml),
        'ppt/slides/slide2.xml': utf8.encode(slide2Xml),
      });

      final doc = await OfficeReader.read(bytes, 'application/vnd.openxmlformats-officedocument.presentationml.presentation');
      expect(doc.slides, isNotNull);
      expect(doc.slides!.length, 2);
      expect(doc.slides![0].title, 'Slide 2 (Primeiro na Apresentação)');
      expect(doc.slides![1].title, 'Slide 1 (Segundo na Apresentação)');
    });

    test('XLSX: resolves sheets via workbook.xml.rels and handles sparse cell refs', () async {
      const workbookXml = '''<?xml version="1.0" encoding="UTF-8"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
          xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
    <sheet name="Primeira Aba" sheetId="99" r:id="rIdTarget"/>
  </sheets>
</workbook>''';

      const relsXml = '''<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rIdTarget" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/custom_sheet.xml"/>
</Relationships>''';

      // Sparse refs: A1 is Col 0, C1 is Col 2 (B1 is missing/empty).
      // Row 2: only B2 is populated.
      const sheetXml = '''<?xml version="1.0" encoding="UTF-8"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>
    <row r="1">
      <c r="A1" t="inlineStr"><is><t>Nome</t></is></c>
      <c r="C1" t="inlineStr"><is><t>Média</t></is></c>
    </row>
    <row r="2">
      <c r="B2" t="inlineStr"><is><t>Turma A</t></is></c>
    </row>
  </sheetData>
</worksheet>''';

      final bytes = createZipArchive({
        'xl/workbook.xml': utf8.encode(workbookXml),
        'xl/_rels/workbook.xml.rels': utf8.encode(relsXml),
        'xl/worksheets/custom_sheet.xml': utf8.encode(sheetXml),
      });

      final doc = await OfficeReader.read(bytes, 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
      expect(doc.sheets, isNotNull);
      expect(doc.sheets!.length, 1);
      expect(doc.sheets![0].name, 'Primeira Aba');
      final rows = doc.sheets![0].rows;
      expect(rows.length, 2);
      // Row 1 should have 3 columns: ['Nome', '', 'Média']
      expect(rows[0], ['Nome', '', 'Média']);
      // Row 2 should also be normalized to 3 columns: ['', 'Turma A', '']
      expect(rows[1], ['', 'Turma A', '']);
    });

    test('OfficeReader.readCached: does not reuse cached doc if content changed for same key', () async {
      OfficeReader.clearCache();
      final bytes1 = createZipArchive({
        'word/document.xml': utf8.encode('<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:r><w:t>Versão 1</w:t></w:r></w:p></w:body></w:document>'),
      });
      final bytes2 = createZipArchive({
        'word/document.xml': utf8.encode('<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:r><w:t>Versão 2</w:t></w:r></w:p></w:body></w:document>'),
      });

      final doc1 = await OfficeReader.readCached(
        cacheKey: 'same-key',
        bytes: bytes1,
        mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      );
      expect(doc1.blocks.first.text, 'Versão 1');

      final doc2 = await OfficeReader.readCached(
        cacheKey: 'same-key',
        bytes: bytes2,
        mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      );
      expect(doc2.blocks.first.text, 'Versão 2');
    });

    test('anti-abuse: rejects ZIP with duplicate entries in central directory', () async {
      final encoder = ZipEncoder();
      final output = OutputMemoryStream();
      encoder.startEncode(output);
      final xmlBytes = utf8.encode('<w:document/>');
      encoder.add(ArchiveFile('word/document.xml', xmlBytes.length, xmlBytes));
      encoder.add(ArchiveFile('word/document.xml', xmlBytes.length, xmlBytes));
      encoder.endEncode();
      final bytes = output.getBytes();

      expect(
        () => OfficeReader.read(bytes, 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'),
        throwsA(isA<OfficeReadException>().having((e) => e.message, 'message', contains('duplicadas'))),
      );
    });

    test('DOCX: extracts text inside hyperlinks and respects bold w:val="false"', () async {
      const xml = '''<?xml version="1.0" encoding="UTF-8"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
            xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <w:body>
    <w:p>
      <w:pPr><w:pStyle w:val="título 2"/></w:pPr>
      <w:r><w:t>Guia de Estudo</w:t></w:r>
    </w:p>
    <w:p>
      <w:r><w:t>Visite nosso </w:t></w:r>
      <w:hyperlink r:id="rIdLink">
        <w:r>
          <w:rPr><w:b/></w:rPr>
          <w:t>portal acadêmico</w:t>
        </w:r>
      </w:hyperlink>
      <w:r><w:t> para baixar exercícios.</w:t></w:r>
    </w:p>
    <w:p>
      <w:r>
        <w:rPr><w:b w:val="false"/></w:rPr>
        <w:t>Texto explicitamente não negrito.</w:t>
      </w:r>
    </w:p>
  </w:body>
</w:document>''';

      final bytes = createZipArchive({'word/document.xml': utf8.encode(xml)});
      final doc = await OfficeReader.read(bytes, 'application/vnd.openxmlformats-officedocument.wordprocessingml.document');

      expect(doc.blocks.length, 3);
      expect(doc.blocks[0].type, OfficeBlockType.title);
      expect(doc.blocks[0].text, 'Guia de Estudo');
      expect(doc.blocks[0].level, 2);

      expect(doc.blocks[1].text, 'Visite nosso portal acadêmico para baixar exercícios.');
      expect(doc.blocks[1].isBold, isTrue);

      expect(doc.blocks[2].text, 'Texto explicitamente não negrito.');
      expect(doc.blocks[2].isBold, isFalse);
    });
  });
}
