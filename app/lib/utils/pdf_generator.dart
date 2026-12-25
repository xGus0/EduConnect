import 'dart:convert';
import 'dart:typed_data';

class PdfGenerator {
  PdfGenerator._();

  /// Gera um arquivo PDF 1.4 válido contendo o título e o texto fornecido.
  static Uint8List generate(String title, String text) {
    final lines = text.replaceAll('\r', '').split('\n');

    final streamBuffer = StringBuffer();
    streamBuffer.writeln('BT');
    streamBuffer.writeln('/F1 12 Tf');
    streamBuffer.writeln('50 780 Td');
    streamBuffer.writeln('16 TL');

    // Título em destaque
    final safeTitle = _sanitizePdfString(title);
    streamBuffer.writeln('($safeTitle) Tj T*');
    streamBuffer.writeln('T*');

    // Linhas de conteúdo
    for (final rawLine in lines) {
      if (rawLine.trim().isEmpty) {
        streamBuffer.writeln('T*');
        continue;
      }
      final safeLine = _sanitizePdfString(rawLine);
      streamBuffer.writeln('($safeLine) Tj T*');
    }
    streamBuffer.writeln('ET');

    final streamBytes = latin1.encode(streamBuffer.toString());

    final body = BytesBuilder();
    body.add(ascii.encode('%PDF-1.4\n'));

    final offsets = <int>[];

    void addObj(List<int> bytes) {
      offsets.add(body.length);
      body.add(bytes);
      body.add(ascii.encode('\n'));
    }

    addObj(ascii.encode('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj'));
    addObj(ascii.encode('2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj'));
    addObj(ascii.encode(
        '3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>\nendobj'));
    
    final obj4Header = ascii.encode('4 0 obj\n<< /Length ${streamBytes.length} >>\nstream\n');
    final obj4Footer = ascii.encode('\nendstream\nendobj');
    final obj4 = <int>[...obj4Header, ...streamBytes, ...obj4Footer];
    addObj(obj4);

    addObj(ascii.encode(
        '5 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\nendobj'));

    final xrefOffset = body.length;
    final xref = StringBuffer();
    xref.writeln('xref');
    xref.writeln('0 6');
    xref.writeln('0000000000 65535 f ');
    for (final off in offsets) {
      xref.writeln('${off.toString().padLeft(10, '0')} 00000 n ');
    }
    xref.writeln('trailer');
    xref.writeln('<< /Size 6 /Root 1 0 R >>');
    xref.writeln('startxref');
    xref.writeln(xrefOffset.toString());
    xref.writeln('%%EOF');

    body.add(ascii.encode(xref.toString()));
    return body.toBytes();
  }

  /// Gera um PDF 1.4 paginado, com quebra de linhas longas e rodapé numerado.
  ///
  /// Diferente de [generate], distribui o conteúdo em quantas páginas forem
  /// necessárias. Usado em relatórios cuja quantidade de linhas varia
  /// (frequência por data, listas de alunos).
  static Uint8List generatePaginated(
    String title,
    List<String> lines, {
    int linesPerPage = 44,
    int fontSize = 11,
    String? footerLabel,
  }) {
    final perPage = linesPerPage < 1 ? 1 : linesPerPage;
    final size = fontSize < 6 ? 6 : fontSize;

    // Quebra linhas longas para não estourar a margem direita.
    final maxChars = size <= 9 ? 96 : 88;
    final wrapped = <String>[];
    for (final raw in lines) {
      wrapped.addAll(_wrapLine(raw.replaceAll('\r', ''), maxChars));
    }
    if (wrapped.isEmpty) wrapped.add('');

    final pages = <List<String>>[];
    for (var i = 0; i < wrapped.length; i += perPage) {
      final end = i + perPage > wrapped.length ? wrapped.length : i + perPage;
      pages.add(wrapped.sublist(i, end));
    }

    final totalPages = pages.length;
    final streams = <List<int>>[];
    for (var index = 0; index < totalPages; index++) {
      final buffer = StringBuffer();
      final pageNumber = index + 1;

      buffer.writeln('BT');
      buffer.writeln('/F1 ${size + 4} Tf');
      buffer.writeln('50 792 Td');
      final heading = pageNumber == 1 ? title : '$title (continuacao)';
      buffer.writeln('(${_sanitizePdfString(heading)}) Tj');
      buffer.writeln('ET');

      buffer.writeln('BT');
      buffer.writeln('/F1 $size Tf');
      buffer.writeln('50 764 Td');
      buffer.writeln('${size + 3} TL');
      for (final line in pages[index]) {
        if (line.trim().isEmpty) {
          buffer.writeln('T*');
          continue;
        }
        buffer.writeln('(${_sanitizePdfString(line)}) Tj T*');
      }
      buffer.writeln('ET');

      final footer =
          '${footerLabel ?? 'EduConnect'} - pagina $pageNumber de $totalPages';
      buffer.writeln('BT');
      buffer.writeln('/F1 8 Tf');
      buffer.writeln('50 30 Td');
      buffer.writeln('(${_sanitizePdfString(footer)}) Tj');
      buffer.writeln('ET');

      streams.add(latin1.encode(buffer.toString()));
    }

    return _buildMultiPage(streams);
  }

  /// Quebra uma linha em trechos de até [maxChars], preferindo espaços.
  static List<String> _wrapLine(String line, int maxChars) {
    if (line.length <= maxChars) return [line];
    final result = <String>[];
    var remaining = line;
    while (remaining.length > maxChars) {
      var cut = remaining.lastIndexOf(' ', maxChars);
      if (cut <= 0) cut = maxChars;
      result.add(remaining.substring(0, cut).trimRight());
      remaining = remaining.substring(cut).trimLeft();
    }
    result.add(remaining);
    return result;
  }

  /// Estrutura: 1 Catalog · 2 Pages · 3 Font · (4+2i) Page i · (5+2i) Contents i
  static Uint8List _buildMultiPage(List<List<int>> streams) {
    final pageCount = streams.isEmpty ? 1 : streams.length;
    final objects = <List<int>>[];

    final kids = List.generate(pageCount, (i) => '${4 + 2 * i} 0 R').join(' ');
    objects.add(ascii.encode('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj'));
    objects.add(ascii.encode(
        '2 0 obj\n<< /Type /Pages /Kids [$kids] /Count $pageCount >>\nendobj'));
    objects.add(ascii.encode(
        '3 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\nendobj'));

    for (var i = 0; i < pageCount; i++) {
      final pageId = 4 + 2 * i;
      final contentId = 5 + 2 * i;
      objects.add(ascii.encode(
          '$pageId 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents $contentId 0 R /Resources << /Font << /F1 3 0 R >> >> >>\nendobj'));

      final stream = streams.isEmpty ? const <int>[] : streams[i];
      final header = ascii.encode(
          '$contentId 0 obj\n<< /Length ${stream.length} >>\nstream\n');
      final footer = ascii.encode('\nendstream\nendobj');
      objects.add(<int>[...header, ...stream, ...footer]);
    }

    final body = BytesBuilder();
    body.add(ascii.encode('%PDF-1.4\n'));
    final offsets = <int>[];
    for (final obj in objects) {
      offsets.add(body.length);
      body.add(obj);
      body.add(ascii.encode('\n'));
    }

    final xrefOffset = body.length;
    final xref = StringBuffer();
    xref.writeln('xref');
    xref.writeln('0 ${objects.length + 1}');
    xref.writeln('0000000000 65535 f ');
    for (final off in offsets) {
      xref.writeln('${off.toString().padLeft(10, '0')} 00000 n ');
    }
    xref.writeln('trailer');
    xref.writeln('<< /Size ${objects.length + 1} /Root 1 0 R >>');
    xref.writeln('startxref');
    xref.writeln(xrefOffset.toString());
    xref.writeln('%%EOF');

    body.add(ascii.encode(xref.toString()));
    return body.toBytes();
  }

  static String _sanitizePdfString(String input) {
    final clean = input
        .replaceAll('\\', '\\\\')
        .replaceAll('(', '\\(')
        .replaceAll(')', '\\)');
    // Encode e decode com fallback para caracteres Latin1
    return String.fromCharCodes(
      clean.codeUnits.map((c) => c > 255 ? 63 : c), // 63 = '?'
    );
  }
}
