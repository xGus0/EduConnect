import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

enum OfficeKind { text, slides, sheet }

enum OfficeBlockType { title, paragraph, bullet, table }

class OfficeTable {
  final List<List<String>> rows;
  const OfficeTable(this.rows);
}

class OfficeBlock {
  final OfficeBlockType type;
  final String text;
  final int level;
  final bool isBold;
  final bool isItalic;
  final OfficeTable? table;

  const OfficeBlock({
    required this.type,
    this.text = '',
    this.level = 0,
    this.isBold = false,
    this.isItalic = false,
    this.table,
  });
}

class OfficeSlide {
  final int index;
  final String? title;
  final List<OfficeBlock> blocks;
  final String? notes;

  const OfficeSlide({
    required this.index,
    this.title,
    required this.blocks,
    this.notes,
  });
}

class OfficeSheet {
  final String name;
  final List<List<String>> rows;
  final bool truncated;

  const OfficeSheet({
    required this.name,
    required this.rows,
    this.truncated = false,
  });
}

class OfficeDocument {
  final OfficeKind kind;
  final String? title;
  final List<OfficeBlock> blocks;
  final List<OfficeSlide>? slides;
  final List<OfficeSheet>? sheets;
  final String warning;

  const OfficeDocument({
    required this.kind,
    this.title,
    this.blocks = const [],
    this.slides,
    this.sheets,
    this.warning = 'Leitura simplificada — o layout original pode variar.',
  });
}

class OfficeReadException implements Exception {
  final String message;
  const OfficeReadException(this.message);

  @override
  String toString() => message;
}

class _OfficeCacheEntry {
  final int fingerprint;
  final int byteLength;
  final OfficeDocument document;

  _OfficeCacheEntry({
    required this.fingerprint,
    required this.byteLength,
    required this.document,
  });
}

class OfficeReader {
  OfficeReader._();

  static const int maxZipEntries = 2000;
  static const int maxTotalBytes = 12 * 1024 * 1024; // 12 MiB
  static const int maxXmlEntryBytes = 1024 * 1024; // 1 MiB
  static const int maxXlsxRows = 500;
  static const int maxXlsxCols = 60;
  static const int maxXmlDepth = 32;
  static const int maxCacheEntries = 30;

  // In-memory bounded cache by storage_path + version with content verification
  static final Map<String, _OfficeCacheEntry> _cache = {};

  static void clearCache() => _cache.clear();

  static int _computeFingerprint(Uint8List bytes) {
    int hash = bytes.length;
    final headLimit = min(bytes.length, 64);
    for (int i = 0; i < headLimit; i++) {
      hash = ((hash * 31) ^ bytes[i]) & 0x7FFFFFFF;
    }
    if (bytes.length > 64) {
      for (int i = bytes.length - 64; i < bytes.length; i++) {
        hash = ((hash * 31) ^ bytes[i]) & 0x7FFFFFFF;
      }
    }
    return hash;
  }

  static Future<OfficeDocument> readCached({
    required String cacheKey,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final fp = _computeFingerprint(bytes);
    final cached = _cache[cacheKey];
    if (cached != null && cached.byteLength == bytes.length && cached.fingerprint == fp) {
      return cached.document;
    }

    final doc = await read(bytes, mimeType);

    if (_cache.length >= maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[cacheKey] = _OfficeCacheEntry(
      fingerprint: fp,
      byteLength: bytes.length,
      document: doc,
    );
    return doc;
  }

  static Future<OfficeDocument> read(Uint8List bytes, String mimeType) async {
    switch (mimeType) {
      case 'application/vnd.openxmlformats-officedocument.wordprocessingml.document':
        return _readDocx(bytes);
      case 'application/vnd.openxmlformats-officedocument.presentationml.presentation':
        return _readPptx(bytes);
      case 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet':
        return _readXlsx(bytes);
      case 'application/vnd.oasis.opendocument.text':
        return _readOdt(bytes);
      case 'text/plain':
        return _readText(bytes);
      default:
        throw OfficeReadException('Formato não suportado para leitura estruturada: $mimeType');
    }
  }

  // ---------------------------------------------------------------------------
  // Safe ZIP Decompression & Anti-Abuse
  // ---------------------------------------------------------------------------
  static Archive _safeDecodeZip(Uint8List bytes) {
    if (bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4B) {
      throw const OfficeReadException('Arquivo compactado inválido ou corrompido.');
    }

    final input = InputMemoryStream(bytes);
    final dir = ZipDirectory();
    try {
      dir.read(input);
    } catch (_) {
      throw const OfficeReadException('Arquivo compactado inválido ou corrompido.');
    }

    if (dir.fileHeaders.isEmpty) {
      throw const OfficeReadException('Arquivo compactado inválido ou corrompido.');
    }

    if (dir.fileHeaders.length > maxZipEntries) {
      throw const OfficeReadException('Arquivo excede o limite de entradas permitidas (máximo 2000).');
    }

    final seenNames = <String>{};
    int declaredTotal = 0;

    for (final header in dir.fileHeaders) {
      final name = header.filename;

      // Anti-abuse: reject path traversal and malicious filenames
      if (name.contains('../') ||
          name.contains(r'..\') ||
          name.startsWith('/') ||
          name.startsWith(r'\') ||
          name.contains('\x00')) {
        throw OfficeReadException('Entrada com caminho inválido ou tentativa de path traversal: $name');
      }

      // Anti-abuse: reject duplicate entries in central directory
      if (!seenNames.add(name)) {
        throw const OfficeReadException('Arquivo compactado contém entradas duplicadas.');
      }

      // Anti-abuse: check central directory declared uncompressed size before decompression
      if (header.uncompressedSize > maxTotalBytes) {
        throw const OfficeReadException('Arquivo descompactado excede o limite de segurança de 12 MiB.');
      }
      declaredTotal += header.uncompressedSize;
      if (declaredTotal > maxTotalBytes) {
        throw const OfficeReadException('Arquivo descompactado excede o limite de segurança de 12 MiB.');
      }
    }

    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes, verify: false);
    } catch (e) {
      throw const OfficeReadException('Arquivo compactado inválido ou corrompido.');
    }

    if (archive.length > maxZipEntries) {
      throw const OfficeReadException('Arquivo excede o limite de entradas permitidas (máximo 2000).');
    }

    int totalBytes = 0;
    for (final file in archive) {
      totalBytes += file.size;
      if (totalBytes > maxTotalBytes) {
        throw const OfficeReadException('Arquivo descompactado excede o limite de segurança de 12 MiB.');
      }
    }

    return archive;
  }

  static ArchiveFile _getXmlFile(Archive archive, String path) {
    final file = archive.findFile(path);
    if (file == null) {
      throw OfficeReadException('Estrutura interna inválida: $path não encontrado.');
    }
    if (file.size > maxXmlEntryBytes) {
      throw OfficeReadException('Entrada XML $path excede o limite de segurança de 1 MiB.');
    }
    return file;
  }

  static String _entryToString(ArchiveFile file) {
    try {
      final dynamic raw = file.content;
      final List<int> content = raw is List<int> ? raw : (file.readBytes() ?? const <int>[]);
      if (content.length > maxXmlEntryBytes) {
        throw OfficeReadException('Entrada XML ${file.name} excede o limite de segurança de 1 MiB.');
      }
      try {
        return utf8.decode(content);
      } catch (_) {
        return latin1.decode(content);
      }
    } on OfficeReadException {
      rethrow;
    } catch (_) {
      throw OfficeReadException('Falha ao descompactar ou ler ${file.name}.');
    }
  }

  // ---------------------------------------------------------------------------
  // Safe XML Parser (DTD / ENTITY prohibition & bounded nesting depth)
  // ---------------------------------------------------------------------------
  static void _validateXmlDepth(String xml, {int maxDepth = maxXmlDepth}) {
    int depth = 0;
    int i = 0;
    final len = xml.length;
    while (i < len) {
      final start = xml.indexOf('<', i);
      if (start == -1) break;
      if (start + 1 >= len) break;
      final nextChar = xml[start + 1];

      // Comments <!-- ... -->
      if (xml.startsWith('<!--', start)) {
        final endComment = xml.indexOf('-->', start + 4);
        i = endComment == -1 ? len : endComment + 3;
        continue;
      }
      // CDATA <![CDATA[ ... ]]>
      if (xml.startsWith('<![CDATA[', start)) {
        final endCdata = xml.indexOf(']]>', start + 9);
        i = endCdata == -1 ? len : endCdata + 3;
        continue;
      }
      // Processing instruction <? ... ?> or <! ... >
      if (nextChar == '?' || nextChar == '!') {
        final endPI = xml.indexOf('>', start + 2);
        i = endPI == -1 ? len : endPI + 1;
        continue;
      }
      // Closing tag </tag>
      if (nextChar == '/') {
        if (depth > 0) depth--;
        final endTag = xml.indexOf('>', start + 2);
        i = endTag == -1 ? len : endTag + 1;
        continue;
      }

      // Opening or self-closing tag: parse through attributes respecting quotes
      int j = start + 1;
      bool inQuote = false;
      int quoteChar = 0;
      bool isSelfClosing = false;

      while (j < len) {
        final c = xml.codeUnitAt(j);
        if (!inQuote) {
          if (c == 34 || c == 39) { // " or '
            inQuote = true;
            quoteChar = c;
          } else if (c == 47 && j + 1 < len && xml.codeUnitAt(j + 1) == 62) { // />
            isSelfClosing = true;
            j++;
            break;
          } else if (c == 62) { // >
            break;
          }
        } else {
          if (c == quoteChar) {
            inQuote = false;
          }
        }
        j++;
      }

      if (!isSelfClosing) {
        depth++;
        if (depth > maxDepth) {
          throw OfficeReadException('Estrutura XML excede a profundidade máxima permitida de $maxDepth níveis.');
        }
      }
      i = j + 1;
    }
  }

  static XmlDocument _safeParseXml(String xmlContent, {int maxDepth = maxXmlDepth}) {
    if (xmlContent.contains(RegExp(r'<!(?:DOCTYPE|ENTITY)', caseSensitive: false))) {
      throw const OfficeReadException('Declarações DTD ou ENTITY não são permitidas no documento XML.');
    }
    _validateXmlDepth(xmlContent, maxDepth: maxDepth);
    try {
      return XmlDocument.parse(xmlContent);
    } catch (_) {
      throw const OfficeReadException('Falha ao processar conteúdo XML do documento.');
    }
  }

  // ---------------------------------------------------------------------------
  // DOCX Parser
  // ---------------------------------------------------------------------------
  static OfficeDocument _readDocx(Uint8List bytes) {
    final archive = _safeDecodeZip(bytes);
    final docFile = _getXmlFile(archive, 'word/document.xml');
    final xmlContent = _entryToString(docFile);

    final doc = _safeParseXml(xmlContent);

    final body = doc.findAllElements('w:body').firstOrNull;
    if (body == null) throw const OfficeReadException('Corpo do documento DOCX não encontrado.');

    final blocks = <OfficeBlock>[];
    String? docTitle;

    for (final node in body.children) {
      if (node is! XmlElement) continue;

      if (node.name.local == 'p') {
        // Paragraph or title or bullet
        final pPr = node.findElements('w:pPr').firstOrNull;
        final pStyle = pPr?.findElements('w:pStyle').firstOrNull?.getAttribute('w:val');
        final numPr = pPr?.findElements('w:numPr').firstOrNull;

        OfficeBlockType type = OfficeBlockType.paragraph;
        int level = 0;

        if (pStyle != null && RegExp(r'(heading|titulo|título|title)', caseSensitive: false).hasMatch(pStyle)) {
          type = OfficeBlockType.title;
          final digit = RegExp(r'\d+').firstMatch(pStyle)?.group(0);
          level = digit != null ? int.tryParse(digit) ?? 1 : 1;
        } else if (numPr != null || (pStyle != null && RegExp(r'(list|lista)', caseSensitive: false).hasMatch(pStyle))) {
          type = OfficeBlockType.bullet;
        }

        // Walk all runs inside paragraph, including runs inside hyperlinks or bookmarks
        final runs = node.findAllElements('w:r');
        final textBuffer = StringBuffer();
        bool isBold = false;
        bool isItalic = false;

        for (final r in runs) {
          final rPr = r.findElements('w:rPr').firstOrNull;
          if (rPr != null) {
            final bEl = rPr.findElements('w:b').firstOrNull;
            if (bEl != null) {
              final bVal = bEl.getAttribute('w:val');
              if (bVal != '0' && bVal != 'false') isBold = true;
            }
            final iEl = rPr.findElements('w:i').firstOrNull;
            if (iEl != null) {
              final iVal = iEl.getAttribute('w:val');
              if (iVal != '0' && iVal != 'false') isItalic = true;
            }
          }
          for (final t in r.findElements('w:t')) {
            textBuffer.write(t.innerText);
          }
        }

        final fullText = textBuffer.toString().trim();
        if (fullText.isNotEmpty) {
          if (type == OfficeBlockType.title && docTitle == null) {
            docTitle = fullText;
          }
          blocks.add(OfficeBlock(
            type: type,
            text: fullText,
            level: level,
            isBold: isBold,
            isItalic: isItalic,
          ));
        }
      } else if (node.name.local == 'tbl') {
        // Table
        final tableRows = <List<String>>[];
        int maxCols = 0;
        for (final tr in node.findElements('w:tr')) {
          final rowCells = <String>[];
          for (final tc in tr.findElements('w:tc')) {
            final cellText = StringBuffer();
            for (final t in tc.findAllElements('w:t')) {
              cellText.write(t.innerText);
            }
            rowCells.add(cellText.toString().trim());
          }
          if (rowCells.isNotEmpty) {
            tableRows.add(rowCells);
            if (rowCells.length > maxCols) maxCols = rowCells.length;
          }
        }
        if (tableRows.isNotEmpty) {
          // Normalize row widths
          final normalizedRows = tableRows.map((r) {
            if (r.length < maxCols) return [...r, ...List.filled(maxCols - r.length, '')];
            return r;
          }).toList();

          blocks.add(OfficeBlock(
            type: OfficeBlockType.table,
            table: OfficeTable(normalizedRows),
          ));
        }
      }
    }

    return OfficeDocument(
      kind: OfficeKind.text,
      title: docTitle,
      blocks: blocks,
    );
  }

  // ---------------------------------------------------------------------------
  // PPTX Parser
  // ---------------------------------------------------------------------------
  static OfficeDocument _readPptx(Uint8List bytes) {
    final archive = _safeDecodeZip(bytes);

    // 1. Try to read slide order from ppt/presentation.xml and ppt/_rels/presentation.xml.rels
    final slideFiles = <ArchiveFile>[];
    final presFile = archive.findFile('ppt/presentation.xml');
    final presRelsFile = archive.findFile('ppt/_rels/presentation.xml.rels');

    if (presFile != null && presRelsFile != null) {
      try {
        final relsDoc = _safeParseXml(_entryToString(presRelsFile));
        final rIdToTarget = <String, String>{};
        for (final rel in relsDoc.findAllElements('Relationship')) {
          final id = rel.getAttribute('Id');
          final target = rel.getAttribute('Target');
          if (id != null && target != null) {
            String normalized = target.replaceAll('\\', '/');
            if (normalized.startsWith('/')) normalized = normalized.substring(1);
            if (!normalized.startsWith('ppt/')) {
              normalized = 'ppt/$normalized';
            }
            rIdToTarget[id] = normalized;
          }
        }

        final presDoc = _safeParseXml(_entryToString(presFile));
        for (final sldId in presDoc.findAllElements('p:sldId')) {
          final rId = sldId.getAttribute('r:id') ?? sldId.getAttribute('id');
          if (rId != null && rIdToTarget.containsKey(rId)) {
            final targetPath = rIdToTarget[rId]!;
            final sf = archive.findFile(targetPath);
            if (sf != null && !slideFiles.contains(sf)) {
              slideFiles.add(sf);
            }
          }
        }
      } catch (_) {}
    }

    // Fallback to numeric ordering if relations did not produce slides
    if (slideFiles.isEmpty) {
      final fallback = archive.where((f) {
        final name = f.name;
        return name.startsWith('ppt/slides/slide') && name.endsWith('.xml');
      }).toList();

      fallback.sort((a, b) {
        final numA = int.tryParse(RegExp(r'\d+').firstMatch(a.name)?.group(0) ?? '0') ?? 0;
        final numB = int.tryParse(RegExp(r'\d+').firstMatch(b.name)?.group(0) ?? '0') ?? 0;
        return numA.compareTo(numB);
      });
      slideFiles.addAll(fallback);
    }

    final slides = <OfficeSlide>[];

    for (int i = 0; i < slideFiles.length; i++) {
      final file = slideFiles[i];
      if (file.size > maxXmlEntryBytes) {
        throw OfficeReadException('Slide ${file.name} excede o limite de segurança de 1 MiB.');
      }
      final xmlString = _entryToString(file);
      XmlDocument slideDoc;
      try {
        slideDoc = _safeParseXml(xmlString);
      } catch (_) {
        continue;
      }

      String? slideTitle;
      final slideBlocks = <OfficeBlock>[];

      for (final sp in slideDoc.findAllElements('p:sp')) {
        final ph = sp.findAllElements('p:ph').firstOrNull;
        final phType = ph?.getAttribute('type');
        final isTitleShape = phType == 'title' || phType == 'ctrTitle';

        final paragraphs = sp.findAllElements('a:p');
        for (final p in paragraphs) {
          final text = p.findAllElements('a:t').map((e) => e.innerText).join('').trim();
          if (text.isEmpty) continue;

          if (isTitleShape && slideTitle == null) {
            slideTitle = text;
          } else {
            slideBlocks.add(OfficeBlock(
              type: OfficeBlockType.paragraph,
              text: text,
            ));
          }
        }
      }

      // Check notes
      String? notes;
      final slideIndex = int.tryParse(RegExp(r'\d+').firstMatch(file.name)?.group(0) ?? '') ?? (i + 1);
      final notesFile = archive.findFile('ppt/notesSlides/notesSlide$slideIndex.xml');
      if (notesFile != null && notesFile.size <= maxXmlEntryBytes) {
        try {
          final notesDoc = _safeParseXml(_entryToString(notesFile));
          final notesText = notesDoc.findAllElements('a:t').map((e) => e.innerText).join(' ').trim();
          if (notesText.isNotEmpty) notes = notesText;
        } catch (_) {}
      }

      slides.add(OfficeSlide(
        index: i + 1,
        title: slideTitle,
        blocks: slideBlocks,
        notes: notes,
      ));
    }

    return OfficeDocument(
      kind: OfficeKind.slides,
      title: slides.firstOrNull?.title,
      slides: slides,
    );
  }

  // ---------------------------------------------------------------------------
  // XLSX Parser
  // ---------------------------------------------------------------------------
  static int _colRefToIndex(String cellRef) {
    final match = RegExp(r'^([A-Za-z]+)').firstMatch(cellRef);
    if (match == null) return -1;
    final letters = match.group(1)!.toUpperCase();
    int col = 0;
    for (int i = 0; i < letters.length; i++) {
      col = col * 26 + (letters.codeUnitAt(i) - 64);
    }
    return col - 1; // 0-indexed
  }

  static OfficeDocument _readXlsx(Uint8List bytes) {
    final archive = _safeDecodeZip(bytes);

    // Shared strings
    final sharedStrings = <String>[];
    final sstFile = archive.findFile('xl/sharedStrings.xml');
    if (sstFile != null) {
      if (sstFile.size > maxXmlEntryBytes) {
        throw const OfficeReadException('Tabela de textos da planilha excede 1 MiB.');
      }
      try {
        final sstDoc = _safeParseXml(_entryToString(sstFile));
        for (final si in sstDoc.findAllElements('si')) {
          final t = si.findAllElements('t').map((e) => e.innerText).join();
          sharedStrings.add(t);
        }
      } catch (_) {}
    }

    // Workbook
    final wbFile = _getXmlFile(archive, 'xl/workbook.xml');
    final wbDoc = _safeParseXml(_entryToString(wbFile));

    // Workbook rels
    final rIdToSheetPath = <String, String>{};
    final wbRelsFile = archive.findFile('xl/_rels/workbook.xml.rels');
    if (wbRelsFile != null) {
      try {
        final relsDoc = _safeParseXml(_entryToString(wbRelsFile));
        for (final rel in relsDoc.findAllElements('Relationship')) {
          final id = rel.getAttribute('Id');
          final target = rel.getAttribute('Target');
          if (id != null && target != null) {
            String normalized = target.replaceAll('\\', '/');
            if (normalized.startsWith('/')) normalized = normalized.substring(1);
            if (!normalized.startsWith('xl/')) {
              normalized = 'xl/$normalized';
            }
            rIdToSheetPath[id] = normalized;
          }
        }
      } catch (_) {}
    }

    final sheets = <OfficeSheet>[];
    final sheetElements = wbDoc.findAllElements('sheet').toList();

    for (int i = 0; i < sheetElements.length; i++) {
      final sheetElem = sheetElements[i];
      final name = sheetElem.getAttribute('name') ?? 'Aba ${i + 1}';
      final sheetId = sheetElem.getAttribute('sheetId') ?? '${i + 1}';
      final rId = sheetElem.getAttribute('r:id') ?? sheetElem.getAttribute('id');

      ArchiveFile? sheetFile;
      if (rId != null && rIdToSheetPath.containsKey(rId)) {
        sheetFile = archive.findFile(rIdToSheetPath[rId]!);
      }
      sheetFile ??= archive.findFile('xl/worksheets/sheet$sheetId.xml') ??
          archive.findFile('xl/worksheets/sheet${i + 1}.xml');

      if (sheetFile == null) continue;
      if (sheetFile.size > maxXmlEntryBytes) {
        throw OfficeReadException('Aba $name excede o limite de segurança de 1 MiB.');
      }

      XmlDocument sheetDoc;
      try {
        sheetDoc = _safeParseXml(_entryToString(sheetFile));
      } catch (_) {
        continue;
      }

      final rawRows = <List<String>>[];
      bool truncated = false;
      int maxColSeen = 0;

      final rowElements = sheetDoc.findAllElements('row');

      for (final row in rowElements) {
        if (rawRows.length >= maxXlsxRows) {
          truncated = true;
          break;
        }

        final cellElements = row.findAllElements('c');
        final rowMap = <int, String>{};
        int fallbackCol = 0;

        for (final c in cellElements) {
          final r = c.getAttribute('r');
          int colIndex = r != null ? _colRefToIndex(r) : fallbackCol;
          if (colIndex < 0) colIndex = fallbackCol;
          fallbackCol = colIndex + 1;

          if (colIndex >= maxXlsxCols) {
            truncated = true;
            continue;
          }

          final t = c.getAttribute('t');
          String val = '';
          if (t == 's') {
            final v = c.findElements('v').firstOrNull?.innerText;
            final idx = v != null ? int.tryParse(v) : null;
            if (idx != null && idx >= 0 && idx < sharedStrings.length) {
              val = sharedStrings[idx];
            }
          } else if (t == 'inlineStr') {
            val = c.findAllElements('t').map((e) => e.innerText).join();
          } else {
            val = c.findElements('v').firstOrNull?.innerText ?? '';
          }

          rowMap[colIndex] = val.trim();
          if (colIndex + 1 > maxColSeen) {
            maxColSeen = colIndex + 1;
          }
        }

        if (rowMap.isNotEmpty) {
          final maxInRow = rowMap.keys.isEmpty ? 0 : (rowMap.keys.reduce(max) + 1);
          final rowList = List<String>.filled(maxInRow, '');
          for (final entry in rowMap.entries) {
            rowList[entry.key] = entry.value;
          }
          rawRows.add(rowList);
        }
      }

      // Normalize all rows to maxColSeen to avoid irregular TableRow errors in Flutter
      final normalizedRows = <List<String>>[];
      final targetCols = min(max(maxColSeen, 1), maxXlsxCols);
      for (final r in rawRows) {
        if (r.length < targetCols) {
          normalizedRows.add([...r, ...List.filled(targetCols - r.length, '')]);
        } else if (r.length > targetCols) {
          normalizedRows.add(r.sublist(0, targetCols));
        } else {
          normalizedRows.add(r);
        }
      }

      sheets.add(OfficeSheet(
        name: name,
        rows: normalizedRows,
        truncated: truncated,
      ));
    }

    return OfficeDocument(
      kind: OfficeKind.sheet,
      title: sheets.firstOrNull?.name,
      sheets: sheets,
    );
  }

  // ---------------------------------------------------------------------------
  // ODT Parser
  // ---------------------------------------------------------------------------
  static OfficeDocument _readOdt(Uint8List bytes) {
    final archive = _safeDecodeZip(bytes);
    final contentFile = _getXmlFile(archive, 'content.xml');
    final xmlContent = _entryToString(contentFile);

    final doc = _safeParseXml(xmlContent);

    final body = doc.findAllElements('office:body').firstOrNull ??
        doc.findAllElements('office:text').firstOrNull;
    if (body == null) throw const OfficeReadException('Corpo do documento ODT não encontrado.');

    final blocks = <OfficeBlock>[];
    String? docTitle;

    void processElement(XmlElement el) {
      final local = el.name.local;
      if (local == 'h') {
        final levelStr = el.getAttribute('text:outline-level') ?? '1';
        final level = int.tryParse(levelStr) ?? 1;
        final text = el.innerText.trim();
        if (text.isNotEmpty) {
          docTitle ??= text;
          blocks.add(OfficeBlock(type: OfficeBlockType.title, text: text, level: level));
        }
      } else if (local == 'p') {
        final text = el.innerText.trim();
        if (text.isNotEmpty) {
          blocks.add(OfficeBlock(type: OfficeBlockType.paragraph, text: text));
        }
      } else if (local == 'list') {
        for (final item in el.findAllElements('text:list-item')) {
          final itemText = item.innerText.trim();
          if (itemText.isNotEmpty) {
            blocks.add(OfficeBlock(type: OfficeBlockType.bullet, text: itemText));
          }
        }
      } else if (local == 'table') {
        final tableRows = <List<String>>[];
        int maxCols = 0;
        for (final tr in el.findAllElements('table:table-row')) {
          final rowCells = <String>[];
          for (final tc in tr.findAllElements('table:table-cell')) {
            rowCells.add(tc.innerText.trim());
          }
          if (rowCells.isNotEmpty) {
            tableRows.add(rowCells);
            if (rowCells.length > maxCols) maxCols = rowCells.length;
          }
        }
        if (tableRows.isNotEmpty) {
          final normalizedRows = tableRows.map((r) {
            if (r.length < maxCols) return [...r, ...List.filled(maxCols - r.length, '')];
            return r;
          }).toList();
          blocks.add(OfficeBlock(type: OfficeBlockType.table, table: OfficeTable(normalizedRows)));
        }
      }
    }

    for (final child in body.children) {
      if (child is XmlElement) {
        if (child.name.local == 'text') {
          for (final sub in child.children) {
            if (sub is XmlElement) processElement(sub);
          }
        } else {
          processElement(child);
        }
      }
    }

    return OfficeDocument(
      kind: OfficeKind.text,
      title: docTitle,
      blocks: blocks,
    );
  }

  // ---------------------------------------------------------------------------
  // TXT / MD Parser
  // ---------------------------------------------------------------------------
  static OfficeDocument _readText(Uint8List bytes) {
    String text;
    try {
      text = utf8.decode(bytes);
    } catch (_) {
      try {
        text = latin1.decode(bytes);
      } catch (_) {
        throw const OfficeReadException('Codificação de texto incompatível.');
      }
    }

    final lines = text.split('\n');
    final blocks = <OfficeBlock>[];
    String? title;

    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty) continue;

      if (line.startsWith('# ')) {
        final heading = line.substring(2).trim();
        title ??= heading;
        blocks.add(OfficeBlock(type: OfficeBlockType.title, text: heading, level: 1));
      } else if (line.startsWith('## ')) {
        final heading = line.substring(3).trim();
        blocks.add(OfficeBlock(type: OfficeBlockType.title, text: heading, level: 2));
      } else if (line.startsWith('- ') || line.startsWith('* ')) {
        blocks.add(OfficeBlock(type: OfficeBlockType.bullet, text: line.substring(2).trim()));
      } else {
        blocks.add(OfficeBlock(type: OfficeBlockType.paragraph, text: line));
      }
    }

    return OfficeDocument(
      kind: OfficeKind.text,
      title: title,
      blocks: blocks,
    );
  }
}
