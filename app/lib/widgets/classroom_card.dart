import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../models/classroom.dart';

class ClassroomCard extends StatelessWidget {
  final Classroom classroom;
  final VoidCallback? onTap;
  final bool isCompact;
  final EdgeInsetsGeometry? margin;

  const ClassroomCard({
    super.key,
    required this.classroom,
    this.onTap,
    this.isCompact = false,
    this.margin,
  });

  static IconData resolveIcon(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('química') || lower.contains('quimica')) {
      return LucideIcons.flaskConical;
    }
    if (lower.contains('info') ||
        lower.contains('comp') ||
        lower.contains('desenv') ||
        lower.contains('téc') ||
        lower.contains('tec')) {
      return LucideIcons.code;
    }
    if (lower.contains('bio') ||
        lower.contains('saúde') ||
        lower.contains('saude') ||
        lower.contains('enferm')) {
      return LucideIcons.dna;
    }
    if (lower.contains('adm') ||
        lower.contains('gestão') ||
        lower.contains('gestao')) {
      return LucideIcons.landmark;
    }
    return LucideIcons.graduationCap;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final iconData = resolveIcon(classroom.name);

    final semanticLabel = StringBuffer('Turma ${classroom.name}');
    if (classroom.status.isNotEmpty) {
      semanticLabel.write(', ${classroom.status}');
    }
    if (classroom.roomCode.isNotEmpty) {
      semanticLabel.write(', sala ${classroom.roomCode}');
    }
    if (classroom.period.isNotEmpty) {
      semanticLabel.write(', ${classroom.period}');
    }
    if (classroom.subjectCount > 0) {
      semanticLabel.write(', ${classroom.subjectCount} disciplinas');
    }
    if (classroom.studentCount > 0) {
      semanticLabel.write(', ${classroom.studentCount} alunos');
    }

    final shouldShowStatus = classroom.status.isNotEmpty &&
        !classroom.status.toLowerCase().contains('ativa') &&
        !classroom.status.toLowerCase().contains('turma');
    final shouldShowRoomCode = classroom.roomCode.isNotEmpty &&
        !classroom.roomCode.toUpperCase().contains('SALA 11');

    final borderRadius = BorderRadius.circular(16);

    if (isCompact) {
      return Semantics(
        button: onTap != null,
        enabled: onTap != null,
        label: semanticLabel.toString(),
        child: Container(
          margin: margin ?? const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: borderRadius,
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.25),
              width: 1,
            ),
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: borderRadius,
            child: InkWell(
              onTap: onTap,
              borderRadius: borderRadius,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(iconData, color: scheme.primary, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            classroom.name,
                            style: text.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (classroom.period.isNotEmpty ||
                              shouldShowRoomCode) ...[
                            const SizedBox(height: 2),
                            Text(
                              [
                                if (classroom.period.isNotEmpty)
                                  classroom.period,
                                if (shouldShowRoomCode)
                                  classroom.roomCode,
                              ].join(' • '),
                              style: text.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      LucideIcons.chevronRight,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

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
            color: scheme.outlineVariant.withValues(alpha: 0.25),
            width: 1,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: borderRadius,
          child: InkWell(
            onTap: onTap,
            borderRadius: borderRadius,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(iconData, color: scheme.primary, size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (shouldShowStatus) ...[
                              _StatusBadge(status: classroom.status),
                              const SizedBox(height: 4),
                            ],
                            Text(
                              classroom.name,
                              style: text.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: scheme.onSurface,
                                letterSpacing: -0.2,
                              ),
                            ),
                            if (classroom.teacherName.trim().isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                'Prof. ${classroom.teacherName}',
                                style: text.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (onTap != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4, left: 6),
                          child: Icon(
                            LucideIcons.chevronRight,
                            size: 20,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                  if (classroom.roomCode.isNotEmpty ||
                      classroom.subjectCount > 0 ||
                      classroom.period.isNotEmpty ||
                      classroom.studentCount > 0) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (shouldShowRoomCode)
                          _InfoBadge(
                            icon: LucideIcons.mapPin,
                            label: classroom.roomCode,
                          ),
                        if (classroom.subjectCount > 0)
                          _InfoBadge(
                            icon: LucideIcons.layers,
                            label: '${classroom.subjectCount} disciplinas',
                          ),
                        if (classroom.period.isNotEmpty)
                          _InfoBadge(
                            icon: LucideIcons.calendarDays,
                            label: classroom.period,
                          ),
                        if (classroom.studentCount > 0)
                          _InfoBadge(
                            icon: LucideIcons.users,
                            label: '${classroom.studentCount} alunos',
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String status;

  const _StatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: scheme.tertiary.withValues(alpha: 0.3),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: scheme.tertiary,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            status,
            style: text.labelSmall?.copyWith(
              color: scheme.onTertiaryContainer,
              fontWeight: FontWeight.w700,
              fontSize: 11,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoBadge extends StatelessWidget {
  final IconData icon;
  final String label;

  const _InfoBadge({
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: scheme.primary),
          const SizedBox(width: 5),
          Text(
            label,
            style: text.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}
