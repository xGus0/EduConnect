import '../models/calendar_event.dart';

/// UI-only assessment text. Never changes the canonical event or provenance.
class AgendaEventPresentation {
  const AgendaEventPresentation(this.title, this.subject);
  final String title;
  final String? subject;

  static AgendaEventPresentation assessment(
    CalendarEvent event, {
    required Iterable<String> subjects,
    String? roomName,
  }) {
    var title = event.title.trim();
    String? subject;
    for (final name in subjects) {
      final prefix = '$name:';
      if (title.toLowerCase().startsWith(prefix.toLowerCase()) &&
          title.substring(prefix.length).trim().isNotEmpty) {
        subject = name;
        title = title.substring(prefix.length).trim();
        break;
      }
    }
    // Only remove a verified room suffix when that room is already labelled.
    if (roomName != null && roomName.isNotEmpty) {
      final suffix = ' - Turma $roomName';
      if (title.toLowerCase().endsWith(suffix.toLowerCase())) {
        title = title.substring(0, title.length - suffix.length).trim();
      }
    }
    // The generated import wrapper is presentation noise, not free-form prose.
    final wrapped =
        RegExp(r'''^Avalia[çc][ãa]o\s+(['"])(.+)\1$''', caseSensitive: false)
            .firstMatch(title);
    if (wrapped != null) title = wrapped.group(2)!;
    if (RegExp(r'^avalia[çc][ãa]o$', caseSensitive: false).hasMatch(title)) {
      title = 'Avaliação';
    }
    return AgendaEventPresentation(title, subject);
  }
}
