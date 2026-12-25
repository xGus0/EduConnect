import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../models/classroom.dart';
import '../services/classroom_notices.dart';
import 'notices_screen.dart';
import '../models/subject.dart';
import '../widgets/classroom_card.dart';
import '../widgets/subject_card.dart';
import '../widgets/edu_animated_icon.dart';

/// Read the exact room by server ID; never substitute another room.
typedef RoomLoader = Future<Classroom?> Function(String classroomId);
typedef SubjectListLoader = Future<List<Subject>> Function(String classroomId);
typedef RoomsLoader = Future<List<Classroom>> Function();

class SubjectsScreen extends StatefulWidget {
  const SubjectsScreen({
    super.key,
    required this.classroomId,
    this.loadRooms,
    this.loadRoom,
    this.loadSubjects,
    this.loadNotices = ClassroomNotices.load,
    this.initialNotices = false,
  });

  /// The room index uses an empty ID; parent must update the shell route.
  final String classroomId;
  final bool initialNotices;
  final ClassroomNoticesLoader loadNotices;
  final RoomsLoader? loadRooms;
  final RoomLoader? loadRoom;
  final SubjectListLoader? loadSubjects;

  @override
  State<SubjectsScreen> createState() => _SubjectsScreenState();
}

class _SubjectsScreenState extends State<SubjectsScreen> {
  late Future<Classroom?> _room;
  late bool _showNotices;
  late Future<List<Classroom>> _rooms;
  late Future<List<Subject>> _subjects;

  @override
  void initState() {
    super.initState();
    _showNotices = widget.initialNotices;
    _reload();
  }

  @override
  void didUpdateWidget(covariant SubjectsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.classroomId != widget.classroomId || oldWidget.initialNotices != widget.initialNotices) {
      _showNotices = widget.initialNotices;
    }
    if (widget.classroomId != oldWidget.classroomId ||
        widget.loadRooms != oldWidget.loadRooms ||
        widget.loadRoom != oldWidget.loadRoom ||
        widget.loadSubjects != oldWidget.loadSubjects) {
      _reload();
    }
  }

  void _reload() {
    _rooms = widget.loadRooms != null
        ? Future.sync(() => widget.loadRooms!())
        : Future.error(StateError('Serviço de turmas indisponível.'));
    _rooms.ignore();

    _room = widget.classroomId.isNotEmpty && widget.loadRoom != null
        ? Future.sync(() => widget.loadRoom!(widget.classroomId))
        : (widget.classroomId.isNotEmpty
            ? Future.error(StateError('Serviço da turma indisponível.'))
            : Future.value(null));
    _room.ignore();

    _subjects = widget.classroomId.isNotEmpty && widget.loadSubjects != null
        ? Future.sync(() => widget.loadSubjects!(widget.classroomId))
        : (widget.classroomId.isNotEmpty
            ? Future.error(StateError('Serviço de disciplinas indisponível.'))
            : Future.value(const <Subject>[]));
    _subjects.ignore();
  }

  Future<void> _refresh() async {
    setState(_reload);
    try {
      await Future.wait<dynamic>([_rooms, _room, _subjects]);
    } catch (_) {/* FutureBuilder shows the error. */}
  }

  void _navigateToRoom(BuildContext context, String roomId) {
    try {
      context.push('/subjects/${Uri.encodeComponent(roomId)}');
    } catch (_) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SubjectsScreen(
            classroomId: roomId,
            loadRoom: widget.loadRoom,
            loadSubjects: widget.loadSubjects,
          ),
        ),
      );
    }
  }

  void _navigateToSubject(BuildContext context, String subjectId) {
    try {
      context.push('/subject/${Uri.encodeComponent(subjectId)}');
    } catch (_) {}
  }

  void _navigateToAgenda(BuildContext context) {
    try {
      context.push('/agenda');
    } catch (_) {}
  }

  void _navigateToNotices(BuildContext context, String roomId) {
    try {
      context.push('/subjects/${Uri.encodeComponent(roomId)}/notices');
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final isIndex = widget.classroomId.isEmpty;

    if (isIndex) {
      return Scaffold(
        backgroundColor: scheme.surface,
        appBar: AppBar(
          title: const Text('Turmas'),
          centerTitle: true,
        ),
        body: RefreshIndicator(
          onRefresh: _refresh,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                children: [
                  Text(
                    'Minhas turmas',
                    style: text.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurface,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Acompanhe suas salas e disciplinas',
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 14),
                  FutureBuilder<List<Classroom>>(
                    future: _rooms,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 60),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      if (snapshot.hasError) {
                        return _Status(
                          icon: LucideIcons.wifiOff,
                          svgIcon: 'wifi-fade-loading',
                          title: 'Não foi possível carregar as turmas',
                          description:
                              'O serviço acadêmico está indisponível. Confira sua conexão ou tente novamente mais tarde.',
                          onRetry: _refresh,
                        );
                      }
                      final rooms = snapshot.data ?? const <Classroom>[];
                      if (rooms.isEmpty) {
                        return const _Status(
                          icon: LucideIcons.bookOpen,
                          title: 'Nenhuma turma por aqui ainda',
                          description:
                              'Quando você tiver acesso a uma turma, ela aparecerá aqui.',
                        );
                      }

                      if (rooms.length == 1) {
                        final room = rooms.first;
                        return _SingleRoomHeroView(
                          room: room,
                          onTapRoom: () => _navigateToRoom(context, room.id),
                          onTapDisciplinas: () =>
                              _navigateToRoom(context, room.id),
                          onTapGrade: () => _navigateToAgenda(context),
                          onTapAvisos: () => _navigateToNotices(context, room.id),
                        );
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final room in rooms)
                            ClassroomCard(
                              classroom: room,
                              onTap: () => _navigateToRoom(context, room.id),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return DefaultTabController(
      key: ValueKey(widget.classroomId), length: 2, initialIndex: widget.initialNotices ? 1 : 0,
      child: Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        title: FutureBuilder<Classroom?>(
          future: _room,
          builder: (_, snapshot) =>
              Text(snapshot.data?.name ?? 'Turma'),
        ),
        centerTitle: true,
        bottom: TabBar(onTap: (index) => setState(() => _showNotices = index == 1), tabs: const [Tab(text: 'Disciplinas'), Tab(text: 'Avisos')]),
        leading: IconButton(
          tooltip: 'Voltar',
          icon: const Icon(LucideIcons.arrowLeft),
          onPressed: () {
            try {
              if (context.canPop()) { context.pop(); } else { context.go(widget.initialNotices ? '/subjects/${Uri.encodeComponent(widget.classroomId)}' : '/subjects'); }
            } catch (_) {
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              }
            }
          },
        ),
      ),
      body: IndexedStack(index: _showNotices ? 1 : 0, children: [
      RefreshIndicator(
        onRefresh: _refresh,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              children: [
                FutureBuilder<Classroom?>(
                  future: _room,
                  builder: (context, roomSnapshot) {
                    if (roomSnapshot.connectionState != ConnectionState.done) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 60),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    if (roomSnapshot.hasError) {
                      return _Status(
                        icon: LucideIcons.wifiOff,
                        svgIcon: 'wifi-fade-loading',
                        title: 'Não foi possível carregar a turma',
                        description: 'O serviço acadêmico está indisponível. Confira sua conexão ou tente novamente mais tarde.',
                        onRetry: _refresh,
                      );
                    }
                    final room = roomSnapshot.data;
                    if (room == null) {
                      return const _Status(
                        icon: LucideIcons.bookOpen,
                        title: 'Turma indisponível',
                        description:
                            'Esta turma não foi encontrada ou você não tem acesso a ela.',
                      );
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          room.name,
                          style: text.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: scheme.onSurface,
                            letterSpacing: -0.2,
                          ),
                        ),
                        if (room.status.isNotEmpty ||
                            room.period.isNotEmpty ||
                            room.roomCode.isNotEmpty ||
                            room.studentCount > 0 ||
                            room.teacherName.trim().isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              if (room.status.isNotEmpty)
                                _ChipBadge(
                                  icon: LucideIcons.circleCheck,
                                  label: room.status,
                                  isHighlight: true,
                                ),
                              if (room.roomCode.isNotEmpty)
                                _ChipBadge(
                                  icon: LucideIcons.mapPin,
                                  label: room.roomCode,
                                ),
                              if (room.period.isNotEmpty)
                                _ChipBadge(
                                  icon: LucideIcons.calendarDays,
                                  label: room.period,
                                ),
                              if (room.studentCount > 0)
                                _ChipBadge(
                                  icon: LucideIcons.users,
                                  label: '${room.studentCount} alunos',
                                ),
                              if (room.teacherName.trim().isNotEmpty)
                                _ChipBadge(
                                  icon: LucideIcons.graduationCap,
                                  label: 'Prof. ${room.teacherName}',
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 16),
                        const SizedBox(height: 10),
                        FutureBuilder<List<Subject>>(
                          future: _subjects,
                          builder: (context, snapshot) {
                            if (snapshot.connectionState !=
                                ConnectionState.done) {
                              return const Padding(
                                padding: EdgeInsets.symmetric(vertical: 40),
                                child:
                                    Center(child: CircularProgressIndicator()),
                              );
                            }
                            if (snapshot.hasError) {
                              return _Status(
                                icon: LucideIcons.wifiOff,
                                svgIcon: 'wifi-fade-loading',
                                title:
                                    'Não foi possível carregar as disciplinas',
                                description:
                                    'O serviço acadêmico está indisponível. Confira sua conexão ou tente novamente mais tarde.',
                                onRetry: _refresh,
                              );
                            }
                            final subjects =
                                snapshot.data ?? const <Subject>[];
                            if (subjects.isEmpty) {
                              return const _Status(
                                icon: LucideIcons.bookOpen,
                                title: 'Sem disciplinas cadastradas',
                                description:
                                    'As disciplinas desta turma aparecerão aqui quando forem cadastradas.',
                              );
                            }
                            return Column(
                              children: [
                                for (final subject in subjects)
                                  SubjectCard(
                                    subject: subject,
                                    onTap: () => _navigateToSubject(
                                        context, subject.id),
                                  ),
                              ],
                            );
                          },
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
      NoticesScreen(key: ValueKey(widget.classroomId), classroomId: widget.classroomId, loadNotices: widget.loadNotices),
      ]),
    ));
  }
}

class _SingleRoomHeroView extends StatelessWidget {
  final Classroom room;
  final VoidCallback onTapRoom;
  final VoidCallback onTapDisciplinas;
  final VoidCallback onTapGrade;
  final VoidCallback onTapAvisos;

  const _SingleRoomHeroView({
    required this.room,
    required this.onTapRoom,
    required this.onTapDisciplinas,
    required this.onTapGrade,
    required this.onTapAvisos,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClassroomCard(
          classroom: room,
          onTap: onTapRoom,
        ),
        const SizedBox(height: 14),
        Text(
          'Acesso rápido',
          style: text.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
            letterSpacing: -0.1,
          ),
        ),
        const SizedBox(height: 8),
        _QuickActionTile(
          icon: LucideIcons.bookOpen,
          iconWidget: EduAnimatedIcon(
            iconName: 'file-document-plus-filled',
            size: 20,
            color: scheme.primary,
          ),
          iconColor: scheme.primary,
          iconBackgroundColor: scheme.primaryContainer.withValues(alpha: 0.7),
          title: 'Disciplinas',
          subtitle: room.subjectCount > 0
              ? 'Ver todas as ${room.subjectCount} disciplinas'
              : 'Ver disciplinas e conteúdos da turma',
          onTap: onTapDisciplinas,
        ),
        _QuickActionTile(
          icon: LucideIcons.calendarDays,
          iconColor: scheme.secondary,
          iconBackgroundColor:
              scheme.secondaryContainer.withValues(alpha: 0.7),
          title: 'Ver Grade',
          subtitle: 'Horários das aulas e agenda semanal',
          onTap: onTapGrade,
        ),
        _QuickActionTile(
          icon: LucideIcons.bell,
          iconColor: scheme.tertiary,
          iconBackgroundColor:
              scheme.tertiaryContainer.withValues(alpha: 0.7),
          title: 'Avisos da Turma',
          subtitle: 'Comunicados e novidades da escola',
          onTap: onTapAvisos,
        ),
      ],
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  final IconData? icon;
  final Widget? iconWidget;
  final Color? iconColor;
  final Color? iconBackgroundColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _QuickActionTile({
    this.icon,
    this.iconWidget,
    this.iconColor,
    this.iconBackgroundColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  }) : assert(icon != null || iconWidget != null);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final fg = iconColor ?? scheme.primary;
    final bg =
        iconBackgroundColor ?? scheme.primaryContainer.withValues(alpha: 0.7);

    return Semantics(
      button: true,
      label: '$title, $subtitle',
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.28),
            width: 1.2,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                      child: iconWidget ?? Icon(icon, color: fg, size: 20),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: text.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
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

class _ChipBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isHighlight;

  const _ChipBadge({
    required this.icon,
    required this.label,
    this.isHighlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    if (isHighlight) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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
            Icon(icon, size: 12, color: scheme.tertiary),
            const SizedBox(width: 5),
            Text(
              label,
              style: text.labelSmall?.copyWith(
                color: scheme.onTertiaryContainer,
                fontWeight: FontWeight.w700,
                fontSize: 11,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.2),
          width: 1,
        ),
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

class _Status extends StatelessWidget {
  const _Status({
    required this.icon,
    this.svgIcon,
    required this.title,
    required this.description,
    this.onRetry,
  });

  final IconData icon;
  final String? svgIcon;
  final String title;
  final String description;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.28),
          width: 1.2,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: 0.65),
              shape: BoxShape.circle,
              border: Border.all(
                color: scheme.primary.withValues(alpha: 0.2),
                width: 1,
              ),
            ),
            child: Center(
              child: svgIcon != null
                  ? Stack(
                      alignment: Alignment.center,
                      children: [
                        Opacity(
                          opacity: 0.0,
                          child: Icon(icon, size: 28),
                        ),
                        EduAnimatedIcon(
                          iconName: svgIcon!,
                          size: 28,
                          color: scheme.primary,
                        ),
                      ],
                    )
                  : Icon(icon, size: 28, color: scheme.primary),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            title,
            textAlign: TextAlign.center,
            style: text.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            description,
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 20),
            FilledButton.tonalIcon(
              onPressed: onRetry,
              icon: const Icon(LucideIcons.refreshCw, size: 16),
              label: const Text('Tentar novamente'),
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
