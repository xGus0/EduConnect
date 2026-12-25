import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:educonnect/services/material_files.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List createZip(Map<String, String> files) {
  final archive = Archive();
  for (final entry in files.entries) {
    final bytes = utf8.encode(entry.value);
    archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  group('MaterialFiles format support and detection', () {
    test('MaterialFiles.types contains all 9 formats (pdf, images, office, txt, md)', () {
      expect(MaterialFiles.types['pdf'], 'application/pdf');
      expect(MaterialFiles.types['png'], 'image/png');
      expect(MaterialFiles.types['jpg'], 'image/jpeg');
      expect(MaterialFiles.types['jpeg'], 'image/jpeg');
      expect(MaterialFiles.types['webp'], 'image/webp');
      expect(MaterialFiles.types['docx'], 'application/vnd.openxmlformats-officedocument.wordprocessingml.document');
      expect(MaterialFiles.types['pptx'], 'application/vnd.openxmlformats-officedocument.presentationml.presentation');
      expect(MaterialFiles.types['xlsx'], 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
      expect(MaterialFiles.types['odt'], 'application/vnd.oasis.opendocument.text');
      expect(MaterialFiles.types['txt'], 'text/plain');
      expect(MaterialFiles.types['md'], 'text/plain');
    });

    test('detect identifies PDF, PNG, JPEG, WEBP', () {
      final pdf = Uint8List.fromList(utf8.encode('%PDF-1.4 test'));
      final png = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, 0, 0]);
      final jpg = Uint8List.fromList([255, 216, 255, 224, 0, 16]);
      final webp = Uint8List.fromList([...utf8.encode('RIFF'), 0, 0, 0, 0, ...utf8.encode('WEBP')]);

      expect(MaterialFiles.detect(pdf), 'application/pdf');
      expect(MaterialFiles.detect(png), 'image/png');
      expect(MaterialFiles.detect(jpg), 'image/jpeg');
      expect(MaterialFiles.detect(webp), 'image/webp');
    });

    test('detect identifies DOCX via word/document.xml in zip', () {
      final docxBytes = createZip({'word/document.xml': '<w:document><w:body><w:p/></w:body></w:document>'});
      expect(MaterialFiles.detect(docxBytes), 'application/vnd.openxmlformats-officedocument.wordprocessingml.document');
    });

    test('detect identifies PPTX via ppt/presentation.xml in zip', () {
      final pptxBytes = createZip({'ppt/presentation.xml': '<p:presentation></p:presentation>'});
      expect(MaterialFiles.detect(pptxBytes), 'application/vnd.openxmlformats-officedocument.presentationml.presentation');
    });

    test('detect identifies XLSX via xl/workbook.xml in zip', () {
      final xlsxBytes = createZip({'xl/workbook.xml': '<workbook></workbook>'});
      expect(MaterialFiles.detect(xlsxBytes), 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    });

    test('detect identifies ODT via mimetype entry in zip', () {
      final odtBytes = createZip({'mimetype': 'application/vnd.oasis.opendocument.text', 'content.xml': '<office:document-content/>'});
      expect(MaterialFiles.detect(odtBytes), 'application/vnd.oasis.opendocument.text');
    });

    test('detect identifies plain text and markdown', () {
      final txtBytes = Uint8List.fromList(utf8.encode('Olá, este é um arquivo de texto simples.\nCom acentuação e linhas.'));
      expect(MaterialFiles.detect(txtBytes), 'text/plain');
    });

    test('detect rejects arbitrary ZIP without office markers', () {
      final genericZip = createZip({'file.txt': 'hello'});
      expect(MaterialFiles.detect(genericZip), isNull);
    });

    test('detect rejects binary data with null bytes claiming to be text', () {
      final binary = Uint8List.fromList([72, 101, 108, 108, 111, 0, 1, 2, 3]);
      expect(MaterialFiles.detect(binary), isNull);
    });

    test('detect anti-abuse: rejects ZIP exceeding 2000 entries', () {
      final entries = <String, String>{};
      for (int i = 0; i < 2001; i++) {
        entries['file_$i.txt'] = 'a';
      }
      entries['word/document.xml'] = '<w:document/>';
      final bytes = createZip(entries);
      expect(MaterialFiles.detect(bytes), isNull);
    });

    test('detect anti-abuse: rejects ZIP with path traversal', () {
      final bytes = createZip({
        'word/document.xml': '<w:document/>',
        '../evil.txt': 'danger',
      });
      expect(MaterialFiles.detect(bytes), isNull);
    });

    test('detect anti-abuse: rejects ODT if mimetype entry exceeds 100 bytes', () {
      final bigMime = 'application/vnd.oasis.opendocument.text${'x' * 200}';
      final bytes = createZip({
        'mimetype': bigMime,
        'content.xml': '<office:document-content/>',
      });
      expect(MaterialFiles.detect(bytes), isNull);
    });
  });
}
