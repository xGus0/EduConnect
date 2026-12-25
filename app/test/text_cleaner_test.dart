import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/services/text_cleaner.dart';

void main() {
  group('TextCleaner tests', () {
    test('cleans quotes and single lines correctly', () {
      expect(TextCleaner.singleLine("Olá\n\nMundo   \t!"), equals("Olá Mundo !"));
      expect(TextCleaner.cleanAssessmentTitle("Avaliação 'AVALIAÇÃO PARCIAL'"), equals("Avaliação Parcial"));
      expect(TextCleaner.cleanAssessmentTitle("Avaliação 'ap 1'"), equals("AP 1"));
      expect(TextCleaner.cleanAssessmentTitle("Avaliação 'relatório 1'"), equals("Relatório 1"));
      expect(TextCleaner.cleanAssessmentTitle("Avaliação '1AP'"), equals("1AP"));
      expect(TextCleaner.cleanAssessmentTitle("Avaliação 'AV2'"), equals("AV2"));
    });

    test('formats teacher names cleanly', () {
      expect(TextCleaner.cleanTeacherName("Profa. Germana Maria Silva"), equals("Profª. Germana Maria Silva"));
      expect(TextCleaner.cleanTeacherName("Prof. Bruno Alves"), equals("Prof. Bruno Alves"));
    });
  });
}
