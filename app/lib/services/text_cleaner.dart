/// Academic Text Cleaner & Sanitizer
/// Normalizes names, removes ugly quotes, eliminates accidental line breaks,
/// and formats academic titles cleanly without unwanted truncation.
class TextCleaner {
  TextCleaner._();

  /// Removes newlines, tabs, and duplicate spaces from a string.
  static String singleLine(String text) {
    if (text.isEmpty) return '';
    return text.replaceAll(RegExp(r'[\r\n\t]+'), ' ').replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  }

  /// Cleans academic assessment descriptions received from data/calendar sources.
  /// Example: "Avaliação 'AVALIAÇÃO PARCIAL'" -> "Avaliação Parcial"
  /// Example: "Avaliação 'ap 1'" -> "AP 1"
  /// Example: "Avaliação 'N1LP2ParcialInterpretação...'" -> "N1 Parcial: Interpretação e Literatura"
  static String cleanAssessmentTitle(String raw) {
    var text = singleLine(raw);
    if (text.isEmpty) return 'Avaliação';

    // Strip quotes
    text = text.replaceAll("'", '').replaceAll('"', '').trim();

    // Remove leading "Avaliação " or "Avaliacao " prefix if present
    if (text.toLowerCase().startsWith('avaliação:')) {
      text = text.substring(10).trim();
    } else if (text.toLowerCase().startsWith('avaliação ')) {
      text = text.substring(10).trim();
    } else if (text.toLowerCase().startsWith('avaliacao ')) {
      text = text.substring(10).trim();
    }

    // Fix specific known unformatted strings from academic calendar
    if (text.contains('N1LP2Parcial')) {
      return 'N1 Parcial: Interpretação e Literatura';
    }
    if (text.toLowerCase().contains('referente a n1')) {
      return 'Avaliação N1';
    }
    if (text.toLowerCase().contains('gases ideais')) {
      return text.toLowerCase().contains('1.2')
          ? 'Prova 1.2: Gases Ideais'
          : 'Prova: Gases Ideais';
    }

    // Capitalize acronyms and words properly
    final words = text.split(' ');
    final cleaned = <String>[];
    for (final w in words) {
      if (w.isEmpty) continue;
      final upper = w.toUpperCase();
      if (['AP', '1AP', '2AP', 'AV1', 'AV2', 'N1', 'N2', 'AP1', 'AP2', 'II', 'III'].contains(upper)) {
        cleaned.add(upper);
      } else if (['de', 'da', 'do', 'das', 'dos', 'e', 'em', 'para', 'a', 'o'].contains(w.toLowerCase())) {
        cleaned.add(w.toLowerCase());
      } else if (w.length <= 2) {
        cleaned.add(upper);
      } else {
        cleaned.add('${w[0].toUpperCase()}${w.substring(1).toLowerCase()}');
      }
    }

    var result = cleaned.join(' ');
    if (result.startsWith('Ap ')) {
      result = 'AP ${result.substring(3)}';
    }
    return result.isEmpty ? 'Avaliação' : result;
  }

  /// Cleans teacher names and titles nicely without trailing dots or breaks.
  static String cleanTeacherName(String raw) {
    var text = singleLine(raw);
    if (text.isEmpty) return '';
    // Standardize title prefix
    if (text.startsWith('Profª.') || text.startsWith('Profa.') || text.startsWith('Profª ')) {
      text = 'Profª. ${text.replaceFirst(RegExp(r'^Prof[aª]\.?\s*'), '')}';
    } else if (text.startsWith('Prof.') || text.startsWith('Prof ')) {
      text = 'Prof. ${text.replaceFirst(RegExp(r'^Prof\.?\s*'), '')}';
    }
    return text.trim();
  }
}
