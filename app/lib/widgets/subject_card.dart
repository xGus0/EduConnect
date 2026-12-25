import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../models/subject.dart';

class SubjectCard extends StatelessWidget {
  final Subject subject;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? margin;

  const SubjectCard({
    super.key,
    required this.subject,
    this.onTap,
    this.margin,
  });

  static IconData resolveIcon(Subject subject) {
    if (subject.icon != Icons.book_outlined &&
        subject.icon != Icons.book &&
        subject.icon != LucideIcons.bookOpen) {
      return subject.icon;
    }
    final name = subject.name.toLowerCase();
    if (name.contains('química') || name.contains('quimica')) {
      return LucideIcons.flaskConical;
    }
    if (name.contains('física') || name.contains('fisica')) {
      return LucideIcons.atom;
    }
    if (name.contains('matemática') ||
        name.contains('matematica') ||
        name.contains('álgebra') ||
        name.contains('calculo')) {
      return LucideIcons.calculator;
    }
    if (name.contains('história') || name.contains('historia')) {
      return LucideIcons.landmark;
    }
    if (name.contains('geografia')) {
      return LucideIcons.globe;
    }
    if (name.contains('biologia') ||
        name.contains('ciência') ||
        name.contains('ciencia')) {
      return LucideIcons.dna;
    }
    if (name.contains('português') ||
        name.contains('portugues') ||
        name.contains('redação') ||
        name.contains('literatura') ||
        name.contains('inglês') ||
        name.contains('ingles') ||
        name.contains('espanhol') ||
        name.contains('língua') ||
        name.contains('lingua')) {
      return LucideIcons.bookOpen;
    }
    if (name.contains('arte') || name.contains('desenho')) {
      return LucideIcons.palette;
    }
    if (name.contains('educação física') ||
        name.contains('ed. física') ||
        name.contains('ed física') ||
        name.contains('esporte')) {
      return LucideIcons.activity;
    }
    if (name.contains('filosofia') || name.contains('sociologia')) {
      return LucideIcons.lightbulb;
    }
    if (name.contains('comput') ||
        name.contains('informática') ||
        name.contains('program') ||
        name.contains('sistema') ||
        name.contains('web')) {
      return LucideIcons.code;
    }
    return LucideIcons.bookOpen;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final iconData = resolveIcon(subject);

    final semanticLabel = StringBuffer('Disciplina ${subject.name}');
    if (subject.teacherName.trim().isNotEmpty) {
      semanticLabel.write(', professor ${subject.teacherName.trim()}');
    } else if (subject.roomCode.trim().isNotEmpty) {
      semanticLabel.write(', sala ${subject.roomCode.trim()}');
    }
    if (subject.weeklyClasses > 0) {
      semanticLabel.write(', ${subject.weeklyClasses} aulas semanais');
    }
    if (subject.progress > 0) {
      semanticLabel.write(', ${(subject.progress * 100).toInt()}% concluído');
    }

    final hasCustomColor = subject.color != Colors.transparent &&
        subject.color.a > 0;
    final iconColor = hasCustomColor ? subject.color : scheme.primary;
    final iconBgColor = hasCustomColor
        ? subject.color.withValues(alpha: 0.15)
        : scheme.primaryContainer.withValues(alpha: 0.7);

    final borderRadius = BorderRadius.circular(20);

    final subText = subject.teacherName.trim().isNotEmpty
        ? subject.teacherName.trim()
        : (subject.roomCode.trim().isNotEmpty
            ? subject.roomCode.trim()
            : (subject.weeklyClasses > 0
                ? '${subject.weeklyClasses} aulas semanais'
                : ''));

    final subIcon = subject.teacherName.trim().isNotEmpty
        ? LucideIcons.user
        : (subject.roomCode.trim().isNotEmpty
            ? LucideIcons.mapPin
            : LucideIcons.clock);

    return Semantics(
      button: onTap != null,
      enabled: onTap != null,
      label: semanticLabel.toString(),
      child: Container(
        margin: margin ?? const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: borderRadius,
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.28),
            width: 1.2,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: borderRadius,
          child: InkWell(
            onTap: onTap,
            borderRadius: borderRadius,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: iconBgColor,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: iconColor.withValues(alpha: 0.2),
                        width: 1,
                      ),
                    ),
                    child: Center(
                      child: Icon(iconData, color: iconColor, size: 22),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          subject.name,
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                            letterSpacing: -0.2,
                            fontSize: 15,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (subText.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                subIcon,
                                size: 12,
                                color: scheme.primary,
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  subText,
                                  style: text.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (subject.progress > 0) ...[
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: subject.progress.clamp(0.0, 1.0),
                              minHeight: 5,
                              backgroundColor: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                              valueColor: AlwaysStoppedAnimation<Color>(
                                hasCustomColor ? subject.color : scheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Icon(
                        LucideIcons.chevronRight,
                        size: 16,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
