import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/utils/pdf_generator.dart';

void main() {
  group('PdfGenerator tests', () {
    test('generates valid PDF 1.4 header and trailer bytes', () {
      final bytes = PdfGenerator.generate(
        'Plano de Ensino 2026',
        'Conteúdo programático da disciplina de Físico-Química.\nAulas práticas e teóricas.',
      );

      expect(bytes.isNotEmpty, isTrue);
      // Valid PDF starts with %PDF-
      final header = String.fromCharCodes(bytes.take(5));
      expect(header, equals('%PDF-'));

      // Valid PDF ends with %%EOF
      final trailer = String.fromCharCodes(bytes.skip(bytes.length - 6));
      expect(trailer.contains('%%EOF'), isTrue);
    });

    test('handles empty lines, special characters and accentuation safely', () {
      final bytes = PdfGenerator.generate(
        'Química Orgânica (120H)',
        'Linha com acentos: Introdução, Carga Horária, Termoquímica (N1 & N2)\n\nLinha final.',
      );

      expect(bytes.length, greaterThan(200));
    });

    test('paginated: uma pagina quando o conteudo cabe', () {
      final bytes = PdfGenerator.generatePaginated(
        'Frequencia - 2 Quimica',
        List<String>.generate(10, (i) => 'Linha $i'),
        linesPerPage: 40,
      );
      final text = String.fromCharCodes(bytes);
      expect(String.fromCharCodes(bytes.take(5)), equals('%PDF-'));
      expect(text.contains('/Count 1'), isTrue);
      expect(text.contains('pagina 1 de 1'), isTrue);
      expect(text.trimRight().endsWith('%%EOF'), isTrue);
    });

    test('paginated: cria multiplas paginas e numera o rodape', () {
      final lines =
          List<String>.generate(90, (i) => 'Registro de frequencia $i');
      final bytes = PdfGenerator.generatePaginated(
        'Relatorio de Frequencia',
        lines,
        linesPerPage: 30,
      );
      final text = String.fromCharCodes(bytes);
      expect(text.contains('/Count 3'), isTrue);
      expect(text.contains('pagina 1 de 3'), isTrue);
      expect(text.contains('pagina 3 de 3'), isTrue);
      expect(RegExp(r'/Type /Page ').allMatches(text).length, equals(3));
      expect(text.trimRight().endsWith('%%EOF'), isTrue);
    });

    test('paginated: quebra linhas longas sem estourar a margem', () {
      final longLine = '${'A' * 40} ${'B' * 200}';
      final bytes = PdfGenerator.generatePaginated(
        'Relatorio',
        [longLine],
        linesPerPage: 40,
        fontSize: 11,
      );
      final text = String.fromCharCodes(bytes);
      expect(RegExp(r'\) Tj T\*').allMatches(text).length, greaterThan(1));
      expect(text.contains('B' * 200), isFalse);
    });

    test('paginated: conteudo vazio ainda gera PDF valido', () {
      final bytes = PdfGenerator.generatePaginated('Vazio', const []);
      final text = String.fromCharCodes(bytes);
      expect(String.fromCharCodes(bytes.take(5)), equals('%PDF-'));
      expect(text.contains('/Count 1'), isTrue);
      expect(text.trimRight().endsWith('%%EOF'), isTrue);
    });
  });
}
