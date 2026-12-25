import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../models/classroom.dart';
import '../services/app_auth.dart';
import '../services/app_notifications.dart';
import '../services/app_version.dart';
import '../services/attendance_service.dart';
import '../services/home_feed.dart';
import '../widgets/donut_chart.dart';
import '../widgets/edu_animated_icon.dart';
import '../widgets/home_feed_carousel.dart';
import '../widgets/role_speed_dial.dart';

/// Supply an authenticated room read from the router; no sample rooms are used.
typedef RoomListLoader = Future<List<Classroom>> Function();
typedef AttendanceSummaryLoader = Future<Map<String, dynamic>> Function(
  String roomId, {
  String? accountId,
});

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.loadRooms,
    this.loadFeed,
    this.loadAttendanceSummary,
    this.curateFeed,
  });
  final RoomListLoader? loadRooms;
  final HomeFeedLoader? loadFeed;
  final AttendanceSummaryLoader? loadAttendanceSummary;
  final List<HomeFeedItem> Function(List<HomeFeedItem> items)? curateFeed;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  late Future<List<Classroom>> _rooms;
  late Future<List<HomeFeedItem>> _feed;
  late Future<Map<String, dynamic>> _attendanceSummary;
  late AnimationController _animController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;
  late Animation<double> _gaugeAnimation;
  int _currentHighlightIndex = 0;

  @override
  void initState() {
    super.initState();
    AppAuth.changes.addListener(_onAuthChanged);
    if (AppAuth.isSignedIn && !AppAuth.hasDiscoveredStaffRoles) {
      AppAuth.discoverStaffRoles().catchError((_) => <String>[]);
    }
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.04),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
    ));
    _gaugeAnimation = CurvedAnimation(
      parent: _animController,
      curve: const Interval(0.24, 0.85, curve: Curves.easeOutCubic),
    );
    _animController.forward();
    _reload();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppUpdateService.notifyWhatsNewIfUpdated();
      try {
        AppNotifications.instance.requestPermission();
      } catch (_) {}
    });
  }

  Widget _cascadeSection({
    required Widget child,
    required double start,
    required double end,
    required bool reduced,
  }) {
    if (reduced) return child;
    final animation = CurvedAnimation(
      parent: _animController,
      curve: Interval(start, end, curve: Curves.easeOutCubic),
    );
    return FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.05),
          end: Offset.zero,
        ).animate(animation),
        child: child,
      ),
    );
  }

  @override
  void dispose() {
    AppAuth.changes.removeListener(_onAuthChanged);
    _animController.dispose();
    super.dispose();
  }

  void _onAuthChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.loadRooms != widget.loadRooms || oldWidget.loadFeed != widget.loadFeed) _reload();
  }

  void _reload() {
    _currentHighlightIndex = 0;
    final loader = widget.loadRooms;
    _rooms = loader != null ? loader() : Future.value(const <Classroom>[]);
    _feed = _rooms.then(
      (rooms) => widget.loadFeed?.call(rooms.map((room) => room.id).toList()) ?? Future.value(const <HomeFeedItem>[]),
      onError: (_) => const <HomeFeedItem>[],
    );
    _attendanceSummary = _rooms.then(
      (rooms) {
        if (rooms.isEmpty) return <String, dynamic>{'is_available': false};
        final accountId = AppAuth.currentAccount?['student_id']?.toString() ??
            AppAuth.currentId;
        final loader = widget.loadAttendanceSummary;
        if (loader != null) {
          return loader(rooms.first.id, accountId: accountId);
        }
        return AttendanceService.loadSummary(
          roomId: rooms.first.id,
          accountId: accountId,
        );
      },
      onError: (_) => <String, dynamic>{'is_available': false},
    );
  }

  Future<void> _refresh() async {
    setState(_reload);
    try {
      await _rooms;
    } catch (_) {}
  }

  String _getFormattedDate() {
    final now = DateTime.now();
    const weekdays = [
      'Segunda-feira',
      'Terça-feira',
      'Quarta-feira',
      'Quinta-feira',
      'Sexta-feira',
      'Sábado',
      'Domingo'
    ];
    const months = [
      'janeiro',
      'fevereiro',
      'março',
      'abril',
      'maio',
      'junho',
      'julho',
      'agosto',
      'setembro',
      'outubro',
      'novembro',
      'dezembro'
    ];
    final weekday = weekdays[now.weekday - 1];
    final month = months[now.month - 1];
    return '$weekday, ${now.day} de $month';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final rawName = AppAuth.currentName?.trim();
    final firstName = (rawName != null && rawName.isNotEmpty)
        ? rawName.split(' ').first
        : '';
    final greeting = firstName.isEmpty ? 'Boas-vindas' : 'Olá, $firstName';
    final reduced = MediaQuery.disableAnimationsOf(context);
    final hasRoleActions = AppAuth.isAdmin || AppAuth.isDeveloper ||
        AppAuth.isTeacher || AppAuth.isLeader || AppAuth.canAccessStaffHub;

    Widget content = ListView(
      key: const PageStorageKey('home-scroll'),
      // Only reserve the dial's footprint at the end of the list: no global
      // content shift or narrowed carousel, and its date remains reachable.
      padding: EdgeInsets.fromLTRB(14, 4, 14, hasRoleActions ? 80 : 12),
      children: [
        _cascadeSection(
          start: 0.0,
          end: 0.38,
          reduced: reduced,
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: scheme.primary.withValues(alpha: 0.25),
                    width: 1.5,
                  ),
                ),
                child: Center(
                  child: Text(
                    (rawName != null && rawName.isNotEmpty)
                        ? rawName.substring(0, 1).toUpperCase()
                        : 'G',
                    style: text.titleMedium?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            _getFormattedDate(),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: text.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                              fontSize: 10.5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color: scheme.tertiary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      greeting,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                        fontSize: 16,
                      ),
                    ),
                    ],
                    ),
                    ),
                    IconButton.filledTonal(
                      tooltip: 'Conversar com HolMium',
                      onPressed: () => context.push('/holmium'),
                      icon: const Icon(LucideIcons.sparkles),
                    ),
                    ],
                    ),
                    ),
                    const SizedBox(height: 14),
        _cascadeSection(
          start: 0.12,
          end: 0.55,
          reduced: reduced,
          child: FutureBuilder<List<Classroom>>(
            future: _rooms,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                return _InformationPanel(
                  icon: LucideIcons.wifiOff,
                  svgIcon: 'wifi-fade-loading',
                  title: 'Não foi possível carregar as turmas',
                  message: 'Confira sua conexão e tente novamente.',
                  action: TextButton.icon(
                      onPressed: _refresh,
                      icon: const Icon(LucideIcons.refreshCw),
                      label: const Text('Tentar novamente')),
                );
              }
              final rooms = snapshot.data ?? const <Classroom>[];
              if (rooms.isEmpty) {
                return const _InformationPanel(
                  icon: LucideIcons.bookOpen,
                  title: 'Nenhuma turma por aqui ainda',
                  message:
                      'Quando você tiver acesso a uma turma, ela aparecerá aqui.',
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    rooms.length == 1 ? 'Minha turma' : 'Minhas turmas',
                    style: text.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final room in rooms)
                    _ClassroomCard(room: room),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        // 3. Painel de Frequência Escolar com Grade Integrada (Square Gauge + Matriz de Métricas)
        _cascadeSection(
          start: 0.24,
          end: 0.72,
          reduced: reduced,
          child: FutureBuilder<Map<String, dynamic>>(
            future: _attendanceSummary,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const SizedBox.shrink();
              }
              final summary = snapshot.data;
              final isAvailable = summary != null &&
                  summary.isNotEmpty &&
                  summary['is_available'] != false &&
                  !snapshot.hasError;

              if (!isAvailable) {
                return Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 4),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.25),
                        width: 1,
                      ),
                    ),
                    child: Wrap(
                      spacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: scheme.errorContainer.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            LucideIcons.alertCircle,
                            size: 20,
                            color: scheme.error,
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 150,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Frequência Escolar',
                                style: text.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: scheme.onSurface,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Frequência indisponível',
                                style: text.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _refresh,
                          icon: const Icon(LucideIcons.refreshCw, size: 14),
                          label: const Text('Recarregar frequência',
                              style: TextStyle(fontSize: 11)),
                          style: TextButton.styleFrom(
                            foregroundColor: scheme.primary,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final total = summary['total'] as Map<String, dynamic>?;
              final totalPct = (total?['frequencia_pct'] as num?)?.toDouble();
              final presentes = (total?['presentes'] as num?)?.toInt() ?? 0;
              final aulasDadas = (total?['aulas_dadas'] as num?)?.toInt() ?? 0;
              final alunoAulasTotal =
                  (total?['aluno_aulas_total'] as num?)?.toInt() ?? aulasDadas;
              final ausentes = (total?['ausentes'] as num?)?.toInt() ??
                  (aulasDadas - presentes).clamp(0, aulasDadas);
              final isRoomScope = summary['escopo'] == 'room';

              if (aulasDadas == 0 || totalPct == null) {
                return Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 4),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.25),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color:
                                scheme.tertiaryContainer.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: EduAnimatedIcon(
                            iconName: 'confirm-square-twotone',
                            size: 20,
                            color: scheme.tertiary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Frequência Escolar',
                                style: text.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: scheme.onSurface,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Nenhuma chamada registrada ainda',
                                style: text.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => context.push('/attendance'),
                          icon: const Icon(LucideIcons.arrowRight, size: 14),
                          label:
                              const Text('Abrir', style: TextStyle(fontSize: 11)),
                          style: TextButton.styleFrom(
                            foregroundColor: scheme.primary,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final faltas = ausentes;
              final denominator = isRoomScope
                  ? (alunoAulasTotal > 0 ? alunoAulasTotal : aulasDadas)
                  : aulasDadas;
              final presencaRatio = denominator > 0
                  ? (presentes / denominator).clamp(0.0, 1.0)
                  : 0.0;
              final faltaRatio = denominator > 0
                  ? (faltas / denominator).clamp(0.0, 1.0)
                  : 0.0;

              return AnimatedBuilder(
                animation: _gaugeAnimation,
                builder: (context, _) {
                  final animProgress = reduced ? 1.0 : _gaugeAnimation.value;
                  final animPct = totalPct * animProgress;
                  final scopeLabel = isRoomScope ? 'Turma' : 'Geral';

                  return Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 6,
                              children: [
                                EduAnimatedIcon(
                                  iconName: 'confirm-square-twotone',
                                  size: 16,
                                  color: scheme.tertiary,
                                  replayOnTap: true,
                                ),
                                Text(
                                  'Frequência Escolar',
                                  style: text.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: scheme.onSurface,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ],
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => context.push('/attendance'),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: scheme.tertiaryContainer,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '${animPct.toStringAsFixed(0)}% $scopeLabel',
                                  style: text.labelSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: scheme.onTertiaryContainer,
                                    fontSize: 9.5,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        // Grade integrada de frequência: Visualizador quadrado + Matriz de métricas
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            InkWell(
                              borderRadius: BorderRadius.circular(18),
                              onTap: () => context.push('/attendance'),
                              child: Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: scheme.surfaceContainerLow,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: scheme.outlineVariant
                                        .withValues(alpha: 0.25),
                                    width: 1,
                                  ),
                                ),
                                child: SquareGaugeChart(
                                  percentage: (totalPct / 100.0) * animProgress,
                                  size: 78,
                                  strokeWidth: 6.5,
                                  cornerRadius: 16,
                                  color: scheme.tertiary,
                                  centerLabel: '${animPct.toStringAsFixed(0)}%',
                                  centerSubLabel: 'presença',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: _FrequencyGridTile(
                                          label: isRoomScope
                                              ? 'Aluno-aulas'
                                              : 'Aulas dadas',
                                          value: isRoomScope
                                              ? '$alunoAulasTotal'
                                              : '$aulasDadas',
                                          svgIconName: 'calendar-twotone',
                                          accentColor: scheme.primary,
                                          ratio: 1.0,
                                          animProgress: animProgress,
                                          onTap: () =>
                                              context.push('/attendance'),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: _FrequencyGridTile(
                                          label: 'Presenças',
                                          value: '$presentes',
                                          svgIconName: 'confirm-square-twotone',
                                          accentColor: scheme.tertiary,
                                          ratio: presencaRatio,
                                          animProgress: animProgress,
                                          onTap: () =>
                                              context.push('/attendance'),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: _FrequencyGridTile(
                                          label: 'Faltas',
                                          value: '$faltas',
                                          svgIconName: 'close-square-twotone',
                                          accentColor: faltas > 0
                                              ? scheme.error
                                              : scheme.secondary,
                                          ratio: faltaRatio,
                                          animProgress: animProgress,
                                          onTap: () =>
                                              context.push('/attendance'),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: _FrequencyGridTile(
                                          label: 'Status Geral',
                                          value: totalPct >= 75
                                              ? 'Regular'
                                              : 'Atenção',
                                          icon: LucideIcons.award,
                                          accentColor: totalPct >= 75
                                              ? scheme.tertiary
                                              : scheme.error,
                                          isHighlight: true,
                                          ratio: (totalPct / 100.0).clamp(0.0, 1.0),
                                          animProgress: animProgress,
                                          onTap: () =>
                                              context.push('/attendance'),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        _cascadeSection(
          start: 0.38,
          end: 0.90,
          reduced: reduced,
          child: FutureBuilder<List<HomeFeedItem>>(
            future: _feed,
            builder: (context, snapshot) {
              final isDone = snapshot.connectionState == ConnectionState.done;
              final rawData = snapshot.data;
              final feedResult = rawData is HomeFeedResult ? rawData : null;
              final allFailed = isDone &&
                  (snapshot.hasError ||
                      (feedResult != null &&
                          feedResult.allUnavailable &&
                          feedResult.isEmpty));

              final rawItems = rawData ?? const <HomeFeedItem>[];
              final items = isDone
                  ? (widget.curateFeed?.call(rawItems) ??
                      HomeFeed.curateHighlights(items: rawItems))
                  : const <HomeFeedItem>[];

              final currentHighlight = items.isNotEmpty
                  ? items[_currentHighlightIndex.clamp(0, items.length - 1)]
                  : null;

              final isActivity = currentHighlight?.kind == HomeFeedKind.material;
              final isUpdate = currentHighlight?.kind == HomeFeedKind.update;

              final String buttonText = isActivity ? 'Ver disciplina' : 'Ver todos';
              final String semanticLabel = isActivity
                  ? 'Ver disciplina da atividade'
                  : (isUpdate
                      ? 'Ver novidades da versão'
                      : 'Ver todos os avisos da turma');

              Future<void> handleAction() async {
                if (isUpdate) {
                  AppUpdateService.showWhatsNewDialog(context);
                  return;
                }

                String? roomId = currentHighlight?.roomId;
                List<Classroom> rooms = const [];
                try {
                  rooms = await _rooms;
                } catch (_) {}
                if (roomId == null || roomId.isEmpty) {
                  if (rooms.length == 1) {
                    roomId = rooms.single.id;
                  }
                }
                if (!context.mounted) return;

                if (isActivity) {
                  final subjectId = currentHighlight?.subjectId;
                  if (subjectId != null && subjectId.isNotEmpty) {
                    final query = (roomId != null && roomId.isNotEmpty)
                        ? '?roomId=${Uri.encodeQueryComponent(roomId)}'
                        : '';
                    context.push(
                      '/subject/${Uri.encodeComponent(subjectId)}$query',
                      extra: {
                        if (roomId != null && roomId.isNotEmpty) 'roomId': roomId,
                      },
                    );
                  } else if (roomId != null && roomId.isNotEmpty) {
                    context.push('/subjects/${Uri.encodeComponent(roomId)}');
                  } else if (rooms.isNotEmpty) {
                    context.push('/subjects');
                  }
                  return;
                }

                if (roomId != null && roomId.isNotEmpty) {
                  context.push('/subjects/${Uri.encodeComponent(roomId)}/notices');
                } else if (rooms.isNotEmpty) {
                  context.push('/subjects');
                }
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'Destaques',
                          style: text.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Semantics(
                        button: true,
                        label: semanticLabel,
                        child: TextButton(
                          key: const ValueKey('home-feed-view-all'),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
                            minimumSize: const Size(44, 32),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: handleAction,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                buttonText,
                                style: text.labelSmall?.copyWith(
                                  color: scheme.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(width: 2),
                              Icon(LucideIcons.chevronRight, size: 12, color: scheme.primary),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  if (!isDone)
                    const LinearProgressIndicator()
                  else if (allFailed)
                    _InformationPanel(
                      icon: LucideIcons.wifiOff,
                      title: 'Materiais indisponíveis',
                      message: 'Não foi possível carregar os materiais. Tente novamente.',
                      action: TextButton(onPressed: _refresh, child: const Text('Tentar novamente')),
                    )
                  else if (items.isEmpty) ...[
                    if (feedResult != null && feedResult.hasPartialFailure) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Sem destaques disponíveis',
                              style: text.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              feedResult.noticesUnavailable
                                  ? 'Avisos da turma indisponíveis no momento.'
                                  : 'Materiais e atividades indisponíveis no momento.',
                              style: text.bodySmall?.copyWith(
                                color: scheme.error,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Sem destaques por enquanto',
                              style: text.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Nenhum material publicado',
                              style: text.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ] else ...[
                    if (feedResult != null && feedResult.isFromCache)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Atividades exibidas do cache offline',
                          style: text.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      )
                    else if (feedResult != null && feedResult.activitiesUnavailable)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Materiais e atividades indisponíveis no momento',
                          style: text.labelSmall?.copyWith(
                            color: scheme.error,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      )
                    else if (feedResult != null && feedResult.noticesUnavailable)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Avisos da turma indisponíveis no momento',
                          style: text.labelSmall?.copyWith(
                            color: scheme.error,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      )
                    else if (AppAuth.isOffline)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Modo offline: exibindo histórico local',
                          style: text.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ),
                    NotificationListener<ScrollNotification>(
                      onNotification: (notification) {
                        if (notification.metrics.axis == Axis.horizontal && items.isNotEmpty) {
                          final double? pageValue;
                          if (notification.metrics is PageMetrics) {
                            pageValue = (notification.metrics as PageMetrics).page;
                          } else {
                            final itemExtent = notification.metrics.viewportDimension * 0.92;
                            pageValue = itemExtent > 0 ? notification.metrics.pixels / itemExtent : 0;
                          }
                          if (pageValue != null) {
                            final targetPage = pageValue.round().clamp(0, items.length - 1);
                            if (_currentHighlightIndex != targetPage) {
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (mounted && _currentHighlightIndex != targetPage) {
                                  setState(() {
                                    _currentHighlightIndex = targetPage;
                                  });
                                }
                              });
                            }
                          }
                        }
                        return false;
                      },
                      child: HomeFeedCarousel(items: items),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );

    if (!reduced) {
      content = FadeTransition(
        opacity: _fadeAnimation,
        child: SlideTransition(
          position: _slideAnimation,
          child: content,
        ),
      );
    }

    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(child: content),
      floatingActionButton: hasRoleActions ? const RoleSpeedDial() : null,
    );
  }
}

class _InformationPanel extends StatelessWidget {
  const _InformationPanel(
      {this.icon,
      this.svgIcon,
      required this.title,
      required this.message,
      this.action});
  final IconData? icon;
  final String? svgIcon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(16)),
      child: Column(children: [
        if (svgIcon != null)
          Stack(
            alignment: Alignment.center,
            children: [
              if (icon != null)
                Opacity(opacity: 0.0, child: Icon(icon, size: 30)),
              EduAnimatedIcon(
                iconName: svgIcon!,
                size: 32,
                color: scheme.primary,
              ),
            ],
          )
        else if (icon != null)
          Icon(icon, size: 30, color: scheme.primary),
        const SizedBox(height: 16),
        Text(title,
            textAlign: TextAlign.center,
            style: text.titleMedium?.copyWith(
                color: scheme.onSurface, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text(message,
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
        if (action != null) ...[const SizedBox(height: 16), action!],
      ]),
    );
  }
}

class _ClassroomCard extends StatelessWidget {
  const _ClassroomCard({required this.room});

  final Classroom room;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.35),
          width: 1.2,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () {
          try {
            context.push('/subjects/${Uri.encodeComponent(room.id)}');
          } catch (_) {}
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: scheme.primary.withValues(alpha: 0.3),
                        width: 1,
                      ),
                    ),
                    child: Center(
                      child: Icon(
                        LucideIcons.graduationCap,
                        size: 20,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          room.name,
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: scheme.onSurface,
                            fontSize: 16.5,
                          ),
                        ),
                        if (room.period.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            room.period,
                            style: text.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Icon(
                    LucideIcons.chevronRight,
                    color: scheme.onSurfaceVariant,
                    size: 18,
                  ),
                ],
              ),
              if (room.subjectCount > 0) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _MetaChip(
                      icon: LucideIcons.bookOpen,
                      label:
                          '${room.subjectCount} ${room.subjectCount == 1 ? 'disciplina' : 'disciplinas'}',
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.4),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 14,
            color: scheme.primary,
          ),
          const SizedBox(width: 6),
          Flexible(child: Text(
            label,
            style: text.labelSmall?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
          )),
        ],
      ),
    );
  }
}

class _FrequencyGridTile extends StatelessWidget {
  const _FrequencyGridTile({
    required this.label,
    required this.value,
    this.icon,
    this.svgIconName,
    required this.accentColor,
    required this.onTap,
    this.isHighlight = false,
    this.ratio = 1.0,
    this.animProgress = 1.0,
  });

  final String label;
  final String value;
  final IconData? icon;
  final String? svgIconName;
  final Color accentColor;
  final VoidCallback onTap;
  final bool isHighlight;
  final double ratio;
  final double animProgress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Material(
      color: Colors.transparent,
      elevation: 0,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isHighlight
                  ? accentColor.withValues(alpha: 0.3)
                  : scheme.outlineVariant.withValues(alpha: 0.2),
              width: 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Center(
                      child: svgIconName != null
                          ? EduAnimatedIcon(
                              iconName: svgIconName!,
                              size: 13,
                              color: accentColor,
                              replayOnTap: true,
                            )
                          : (icon != null
                              ? Icon(icon, size: 13, color: accentColor)
                              : const SizedBox.shrink()),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          value,
                          style: text.labelMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: isHighlight ? accentColor : scheme.onSurface,
                            fontSize: 12,
                            height: 1.1,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          label,
                          style: text.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            height: 1.1,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3.5),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: Container(
                  height: 2.5,
                  width: double.infinity,
                  color: accentColor.withValues(alpha: 0.12),
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: (ratio * animProgress).clamp(0.0, 1.0),
                    child: Container(
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.8),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}



