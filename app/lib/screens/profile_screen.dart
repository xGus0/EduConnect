import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../services/app_auth.dart';
import '../services/app_version.dart';
import '../services/attendance_service.dart';
import '../services/quimica_data.dart';
import '../services/text_cleaner.dart';
import '../widgets/edu_animated_icon.dart';
import 'app_download_screen.dart';

typedef ProfileAttendanceSummaryLoader = Future<Map<String, dynamic>> Function({
  required String roomId,
  String? accountId,
});

class ProfileScreen extends StatefulWidget {
  final String? roomId;
  final String? accountId;
  final ProfileAttendanceSummaryLoader? loadAttendanceSummary;

  const ProfileScreen({
    super.key,
    this.roomId,
    this.accountId,
    this.loadAttendanceSummary,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late Future<Map<String, dynamic>> _attendanceSummary;

  @override
  void initState() {
    super.initState();
    _loadSummary();
  }

  @override
  void didUpdateWidget(ProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.roomId != widget.roomId ||
        oldWidget.accountId != widget.accountId ||
        oldWidget.loadAttendanceSummary != widget.loadAttendanceSummary) {
      _loadSummary();
    }
  }

  void _loadSummary() {
    final effectiveRoomId =
        widget.roomId ?? 'b48bc65f-235b-4c3b-a95f-9d7d6aae330c';
    final effectiveAccountId = widget.accountId ??
        AppAuth.currentAccount?['student_id']?.toString() ??
        AppAuth.currentId;

    final loader = widget.loadAttendanceSummary;
    if (loader != null) {
      _attendanceSummary = loader(
        roomId: effectiveRoomId,
        accountId: effectiveAccountId,
      );
    } else {
      _attendanceSummary = AttendanceService.loadSummary(
        roomId: effectiveRoomId,
        accountId: effectiveAccountId,
      );
    }
  }

  void _copyToClipboard(BuildContext context, String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copiado para a área de transferência.'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: EduAnimatedIcon(
          iconName: 'log-out',
          size: 32,
          color: Theme.of(ctx).colorScheme.error,
        ),
        title: const Text('Sair da conta?'),
        content: const Text(
          'Você precisará do seu ID público e senha para acessar o EduConnect novamente.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            child: const Text('Sair'),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      await AppAuth.signOut();
      if (context.mounted) {
        context.go('/login');
      }
    }
  }

  Future<void> _checkUpdates(BuildContext context) async {
    final scaffold = ScaffoldMessenger.of(context);
    scaffold.showSnackBar(
      const SnackBar(
        content: Text('Verificando atualizações...'),
        duration: Duration(seconds: 1),
      ),
    );
    final update = await AppUpdateService.checkForUpdate();
    if (!context.mounted) return;
    scaffold.hideCurrentSnackBar();
    if (update != null) {
      AppUpdateService.showUpdateAvailableDialog(context, update);
    } else {
      scaffold.showSnackBar(
        const SnackBar(
          content: Text(
            'Você já está na versão mais recente (v${AppVersion.current}).',
          ),
          duration: Duration(seconds: 3),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    final name = TextCleaner.singleLine(AppAuth.currentName ?? 'Usuário');
    final publicId = AppAuth.currentId ?? '—';
    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'E';
    final isDev = AppAuth.isDeveloper;
    final isAdmin = AppAuth.isAdmin;

    Widget content = SafeArea(
      child: CustomScrollView(
        physics: const ClampingScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                // 1. User Header Credential Card
                Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.28),
                width: 1.2,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Avatar Squircle com gradiente e status ativo
                    Stack(
                      children: [
                        Container(
                          width: 66,
                          height: 66,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                scheme.primaryContainer,
                                scheme.tertiaryContainer,
                              ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(22),
                          ),
                          child: Center(
                            child: Text(
                              initial,
                              style: TextStyle(
                                fontFamily: 'PlusJakartaSans',
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                                color: scheme.onPrimaryContainer,
                                height: 1.0,
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: scheme.surfaceContainerLow,
                                width: 2.5,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 14),
                    // Identificação do Usuário & Credencial
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: text.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              fontSize: 17,
                              color: scheme.onSurface,
                              letterSpacing: -0.3,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            isDev
                                ? 'Desenvolvedor • Aluno'
                                : (isAdmin
                                    ? 'Administrador da Escola'
                                    : 'Estudante Técnico'),
                            style: text.bodySmall?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 8),
                          // ID Institucional Chip com Cópia Rápida
                          InkWell(
                            onTap: () => _copyToClipboard(
                                context, publicId, 'ID Institucional'),
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHighest
                                    .withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: scheme.outlineVariant
                                      .withValues(alpha: 0.2),
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(LucideIcons.idCard,
                                      size: 13,
                                      color: scheme.onSurfaceVariant),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      'ID: $publicId',
                                      style: text.labelSmall?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.3,
                                        fontSize: 11,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Icon(LucideIcons.copy,
                                      size: 11,
                                      color: scheme.onSurfaceVariant),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 2. Quick Stats Row (Disciplinas, Horários, Presença)
          Row(
            children: [
              Expanded(
                child: _StatCard(
                  icon: LucideIcons.bookOpen,
                  value: '16',
                  label: 'Disciplinas',
                  color: scheme.primary,
                  bgColor: scheme.primaryContainer.withValues(alpha: 0.7),
                  onTap: () => context.go('/subjects'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StatCard(
                  icon: LucideIcons.clock,
                  iconWidget: EduAnimatedIcon(
                    iconName: 'clock',
                    size: 17,
                    color: scheme.secondary,
                  ),
                  value: '${QuimicaData.weeklySlots.length}',
                  label: 'Aulas / Sem.',
                  color: scheme.secondary,
                  bgColor: scheme.secondaryContainer.withValues(alpha: 0.7),
                  onTap: () => context.go('/agenda'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FutureBuilder<Map<String, dynamic>>(
                  future: _attendanceSummary,
                  builder: (context, snapshot) {
                    final summary = snapshot.data;
                    final rawTotal = summary?['total'];
                    final total = rawTotal is Map ? rawTotal : null;
                    final rawPct = total?['frequencia_pct'];
                    final pct = rawPct is num ? rawPct.toDouble() : null;
                    final denominator = total?['aluno_aulas_total'];
                    final isAvailable = summary?['is_available'] == true &&
                        !snapshot.hasError;
                    final validDenominator = denominator is num &&
                        denominator.isFinite && denominator >= 0 &&
                        denominator == denominator.roundToDouble();
                    final empty = isAvailable && validDenominator && denominator == 0;
                    final valid = isAvailable && validDenominator && denominator > 0 &&
                        pct != null && pct.isFinite && pct >= 0 && pct <= 100;
                    final loading = snapshot.connectionState != ConnectionState.done;
                    final unavailable = !loading && !empty && !valid;
                    final valueText = loading ? 'Carregando' : empty ? 'Sem registros' :
                        valid ? '${pct.toStringAsFixed(0)}%' : 'Indisponível';

                    return Tooltip(
                      message: unavailable ? 'Tentar novamente: presença' : 'Presença',
                      child: _StatCard(
                      icon: LucideIcons.checkCircle2,
                      iconWidget: EduAnimatedIcon(
                        iconName: 'confirm-square-twotone',
                        size: 17,
                        color: scheme.tertiary,
                      ),
                      value: valueText,
                      label: 'Presença',
                      color: scheme.tertiary,
                      bgColor: scheme.tertiaryContainer.withValues(alpha: 0.7),
                      onTap: unavailable
                          ? () => setState(_loadSummary)
                          : loading ? null : () => context.push('/attendance'),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 3. Ficha Acadêmica
          Text(
            'Informações Acadêmicas',
            style: text.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
              fontSize: 13.5,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.25),
                width: 1,
              ),
            ),
            child: Column(
              children: [
                _InfoRow(
                  icon: LucideIcons.school,
                  title: 'Instituição de Ensino',
                  value:
                      'Instituto Federal de Educação, Ciência e Tecnologia do Ceará | Campus Maracanaú',
                  iconColor: scheme.primary,
                ),
                Divider(
                  height: 1,
                  color: scheme.outlineVariant.withValues(alpha: 0.15),
                ),
                _InfoRow(
                  icon: LucideIcons.flaskConical,
                  title: 'Curso Técnico',
                  value: 'Técnico em Química (Integrado)',
                  iconColor: scheme.secondary,
                ),
                Divider(
                  height: 1,
                  color: scheme.outlineVariant.withValues(alpha: 0.15),
                ),
                _InfoRow(
                  icon: LucideIcons.users,
                  title: 'Turma',
                  value: '2 Química',
                  iconColor: scheme.tertiary,
                ),
                Divider(
                  height: 1,
                  color: scheme.outlineVariant.withValues(alpha: 0.15),
                ),
                const _InfoRow(
                  icon: LucideIcons.calendar,
                  title: 'Ano Letivo & Período',
                  value: '2026 • Turno Integral',
                  iconColor: Color(0xFFFFB74D),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 4. Versão & Atualizações
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Versão & Atualizações',
                  style: text.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                    color: scheme.onSurface,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'v${AppVersion.current}',
                  style: text.labelSmall?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.w800,
                    fontSize: 9.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.25),
                width: 1,
              ),
            ),
            child: Column(
              children: [
                if (kIsWeb) ...[
                  _ActionRow(
                    icon: LucideIcons.download,
                    title: 'Baixar Aplicativo Android (APK)',
                    subtitle:
                        'EduConnect v${AppVersion.current} (${AppVersion.sizeMb} MB)',
                    iconColor: scheme.primary,
                    onTap: () => context.push('/download'),
                  ),
                  Divider(
                    height: 1,
                    color: scheme.outlineVariant.withValues(alpha: 0.15),
                  ),
                ],
                _ActionRow(
                  icon: LucideIcons.refreshCw,
                  title: 'Verificar Atualizações',
                  subtitle: 'Consultar nova versão no servidor',
                  iconColor: scheme.secondary,
                  onTap: () => _checkUpdates(context),
                ),
                Divider(
                  height: 1,
                  color: scheme.outlineVariant.withValues(alpha: 0.15),
                ),
                _ActionRow(
                  icon: LucideIcons.sparkles,
                  title: 'Novidades da Versão',
                  subtitle: 'Ver o que mudou nesta versão do app',
                  iconColor: const Color(0xFFFFB74D),
                  onTap: () => AppUpdateService.showWhatsNewDialog(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // 6. Sair da Conta
          OutlinedButton.icon(
            onPressed: () => _confirmSignOut(context),
            icon: EduAnimatedIcon(
              iconName: 'log-out',
              size: 16,
              color: scheme.error,
            ),
            label: Text(
              'Sair da Conta',
              style: TextStyle(
                color: scheme.error,
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
              ),
            ),
            style: OutlinedButton.styleFrom(
              side: BorderSide(
                color: scheme.error.withValues(alpha: 0.4),
                width: 1.2,
              ),
              backgroundColor: scheme.error.withValues(alpha: 0.06),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        ]),
      ),
    ),

  ],
),
);

    if (kIsWeb) {
      return DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const Text(
              'Meu Perfil',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            actions: [
              IconButton(
                tooltip: 'Configurações',
                icon: EduAnimatedIcon(
                  iconName: 'cog',
                  size: 22,
                  color: scheme.onSurface,
                ),
                onPressed: () => context.push('/settings'),
              ),
            ],
            bottom: TabBar(
              indicatorSize: TabBarIndicatorSize.tab,
              tabs: [
                Tab(
                  icon: EduAnimatedIcon(
                    iconName: 'account',
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                  text: 'Perfil',
                ),
                const Tab(icon: Icon(LucideIcons.download, size: 18), text: 'Baixar App'),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              content,
              const SafeArea(
                child: AppDownloadView(),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Meu Perfil',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Configurações',
            icon: EduAnimatedIcon(
              iconName: 'cog',
              size: 22,
              color: scheme.onSurface,
            ),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: content,
    );
  }
}

class _StatCard extends StatelessWidget {
  final IconData? icon;
  final Widget? iconWidget;
  final String value;
  final String label;
  final Color color;
  final Color bgColor;
  final VoidCallback? onTap;

  const _StatCard({
    this.icon,
    this.iconWidget,
    required this.value,
    required this.label,
    required this.color,
    required this.bgColor,
    this.onTap,
  }) : assert(icon != null || iconWidget != null);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.22),
              width: 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: bgColor,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Center(
                  child: iconWidget ?? Icon(icon, color: color, size: 17),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                value,
                style: text.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  color: scheme.onSurface,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: text.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final Color? iconColor;

  const _InfoRow({
    required this.icon,
    required this.title,
    required this.value,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final resolvedColor = iconColor ?? scheme.primary;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            margin: const EdgeInsets.only(top: 2),
            decoration: BoxDecoration(
              color: resolvedColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 16, color: resolvedColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: text.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: text.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                    fontSize: 12.5,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  final IconData? icon;
  final Widget? iconWidget;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Color? iconColor;

  const _ActionRow({
    this.icon,
    this.iconWidget,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.iconColor,
  }) : assert(icon != null || iconWidget != null);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final resolvedColor = iconColor ?? scheme.primary;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: resolvedColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Center(
                  child: iconWidget ?? Icon(icon, color: resolvedColor, size: 18),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: text.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                LucideIcons.chevronRight,
                size: 18,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
