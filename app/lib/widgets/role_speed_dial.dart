import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../services/app_auth.dart';
import 'edu_animated_icon.dart';

class SpeedDialAction {
  final String label;
  final IconData? icon;
  final String? svgIcon;
  final Color color;
  final VoidCallback onTap;
  final bool isAdminOnly;
  final String? badge;

  const SpeedDialAction({
    required this.label,
    this.icon,
    this.svgIcon,
    required this.color,
    required this.onTap,
    this.isAdminOnly = false,
    this.badge,
  });
}

class _RoleDialRoute extends RawDialogRoute<void> {
  _RoleDialRoute({
    required super.pageBuilder,
    required super.barrierLabel,
    required super.transitionDuration,
    required super.transitionBuilder,
  }) : super(barrierDismissible: true, barrierColor: Colors.transparent);

  @override
  Duration get reverseTransitionDuration => transitionDuration == Duration.zero
      ? Duration.zero
      : const Duration(milliseconds: 180);
}

class RoleSpeedDial extends StatefulWidget {
  final VoidCallback? onAttendance;
  final VoidCallback? onAddMaterial;
  final VoidCallback? onSendAnnouncement;
  final VoidCallback? onNotifyStudent;
  final VoidCallback? onCreateRoom;
  final VoidCallback? onStaffHub;

  const RoleSpeedDial({
    super.key,
    this.onAttendance,
    this.onAddMaterial,
    this.onSendAnnouncement,
    this.onNotifyStudent,
    this.onCreateRoom,
    this.onStaffHub,
  });

  @override
  State<RoleSpeedDial> createState() => _RoleSpeedDialState();
}

class _RoleSpeedDialState extends State<RoleSpeedDial> {
  final _anchorKey = GlobalKey();
  final _triggerFocus = FocusNode(debugLabel: 'Ações');
  RawDialogRoute<void>? _menuRoute;

  void _toggle() {
    if (_menuRoute != null) {
      _close();
      return;
    }
    final navigator = Navigator.of(context, rootNavigator: true);
    final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
    final anchor = _anchorKey.currentContext!.findRenderObject()! as RenderBox;
    final rect =
        anchor.localToGlobal(Offset.zero, ancestor: overlay) & anchor.size;
    final actions = _buildActions(context);
    final themes = InheritedTheme.capture(from: context, to: navigator.context);
    final route = _RoleDialRoute(
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      transitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      pageBuilder: (dialogContext, animation, secondaryAnimation) =>
          themes.wrap(AnimatedBuilder(
        animation: animation,
        builder: (context, child) {
          final progress = Curves.easeOutCubic.transform(animation.value);
          return Stack(children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _close,
                child: ClipRect(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(
                        sigmaX: 4 * progress, sigmaY: 4 * progress),
                    child: ColoredBox(
                      key: const ValueKey('role-dial-dim'),
                      color: Colors.black.withValues(alpha: 0.28 * progress),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: overlay.size.width - rect.right,
              bottom: overlay.size.height - rect.top + 12,
              width: (rect.right - 16).clamp(0.0, 360.0),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight:
                      (rect.top - MediaQuery.paddingOf(dialogContext).top - 24)
                          .clamp(0.0, overlay.size.height),
                ),
                child: SingleChildScrollView(
                  reverse: true,
                  child: _actionList(dialogContext, actions, animation),
                ),
              ),
            ),
            Positioned.fromRect(
                rect: rect,
                child: _mainButton(dialogContext,
                    open: true, animation: animation)),
          ]);
        },
      )),
      transitionBuilder: (context, animation, secondaryAnimation, child) =>
          child,
    );
    setState(() => _menuRoute = route);
    navigator.push(route).whenComplete(() {
      if (mounted && identical(_menuRoute, route)) {
        setState(() => _menuRoute = null);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _triggerFocus.requestFocus();
        });
      }
    });
  }

  void _close() {
    final route = _menuRoute;
    if (route != null && route.isCurrent) route.navigator?.pop();
  }

  @override
  void dispose() {
    final route = _menuRoute;
    if (route != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
    _triggerFocus.dispose();
    super.dispose();
  }

  IconData _iconForRole() {
    final role = AppAuth.effectiveRole;
    if (AppAuth.isAdmin || AppAuth.isDeveloper) {
      return LucideIcons.shieldCheck;
    }
    if (AppAuth.canAccessStaffHub) {
      return LucideIcons.sparkles;
    }
    if (role == 'teacher') {
      return LucideIcons.graduationCap;
    }
    if (role == 'leader' || role == 'vice_leader') {
      return LucideIcons.zap;
    }
    return LucideIcons.sparkles;
  }

  List<SpeedDialAction> _buildActions(BuildContext context) {
    final isAdmin = AppAuth.isAdmin || AppAuth.isDeveloper;
    final isTeacher = AppAuth.isTeacher;
    final isLeader = AppAuth.isLeader;
    final canAccessStaff = AppAuth.canAccessStaffHub;
    final scheme = Theme.of(context).colorScheme;

    final actions = <SpeedDialAction>[];

    void add(String label, IconData icon, Color color, VoidCallback callback,
        {String? badge, String? svgIcon}) {
      actions.add(SpeedDialAction(
        label: label,
        icon: icon,
        svgIcon: svgIcon,
        color: color,
        badge: badge,
        onTap: () {
          _close();
          callback();
        },
      ));
    }

    if (isAdmin || isTeacher || isLeader) {
      add('Fazer Frequência', LucideIcons.userCheck, Colors.green.shade700,
          widget.onAttendance ?? () => context.push('/attendance'),
          svgIcon: 'confirm-square-twotone');
      if (widget.onAddMaterial != null) {
        add('Adicionar Material', LucideIcons.fileUp, scheme.primary,
            widget.onAddMaterial!,
            svgIcon: 'file-document-plus-filled');
      }
      if (widget.onSendAnnouncement != null) {
        add('Enviar Aviso', LucideIcons.megaphone, Colors.amber.shade800,
            widget.onSendAnnouncement!,
            svgIcon: 'account-alert');
      }
      if (widget.onNotifyStudent != null) {
        add('Notificar Aluno', LucideIcons.bellRing, Colors.purple.shade700,
            widget.onNotifyStudent!,
            svgIcon: 'account-alert');
      }
    }

    if (canAccessStaff) {
      add(
        'Central da Equipe',
        LucideIcons.users,
        const Color(0xFF6750A4),
        widget.onStaffHub ?? () => context.push('/staff'),
        badge: AppAuth.isDeveloper
            ? 'Desenvolvedor'
            : (AppAuth.isProgrammer ? 'Programador' : 'Tester'),
      );
    }

    // Creating a class is a developer capability, not a global admin role.
    if (AppAuth.isDeveloper && widget.onCreateRoom != null) {
      add('Criar Turma', LucideIcons.school, Colors.indigo.shade700,
          widget.onCreateRoom!,
          badge: 'Desenvolvedor');
    }
    return actions;
  }

  Widget _actionList(BuildContext context, List<SpeedDialAction> actions,
      Animation<double> animation) {
    final scheme = Theme.of(context).colorScheme;
    final disableAnim = MediaQuery.disableAnimationsOf(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(actions.length, (index) {
        final action = actions[index];
        final reverseIndex = actions.length - 1 - index;
        final curved = disableAnim
            ? kAlwaysCompleteAnimation
            : CurvedAnimation(
                parent: animation,
                curve: Interval(
                  (reverseIndex * 0.06).clamp(0.0, 0.6),
                  (0.45 + reverseIndex * 0.08).clamp(0.0, 1.0),
                  curve: Curves.easeOutCubic,
                ),
              );

        final itemWidget = Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Flexible(
                child: Material(
                  color: scheme.surfaceContainerHigh,
                  elevation: 0,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    onTap: action.onTap,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 12),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              action.label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (action.badge != null) ...[
                            const SizedBox(width: 8),
                            Text(
                              action.badge!,
                              style: TextStyle(
                                fontSize: 10,
                                color: scheme.primary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 56,
                child: Center(
                  child: FloatingActionButton.small(
                    focusElevation: 0,
                    hoverElevation: 0,
                    highlightElevation: 0,
                    disabledElevation: 0,
                    heroTag: 'dial-${action.label}',
                    tooltip: action.label,
                    backgroundColor: action.color,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    onPressed: action.onTap,
                    child: action.svgIcon != null
                        ? EduAnimatedIcon(
                            iconName: action.svgIcon!,
                            size: 20,
                            color: Colors.white,
                          )
                        : Icon(action.icon, size: 20),
                  ),
                ),
              ),
            ],
          ),
        );

        if (disableAnim) return itemWidget;

        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.0, 0.20),
              end: Offset.zero,
            ).animate(curved),
            child: itemWidget,
          ),
        );
      }),
    );
  }

  Widget _mainButton(BuildContext context,
      {bool open = false, Animation<double>? animation}) {
    final scheme = Theme.of(context).colorScheme;
    final disableAnim = MediaQuery.disableAnimationsOf(context);

    Widget icon = Icon(open ? LucideIcons.x : _iconForRole(), size: 24);
    if (open && animation != null && !disableAnim) {
      icon = RotationTransition(
        turns: Tween<double>(begin: -0.25, end: 0.0).animate(
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        ),
        child: icon,
      );
    }

    return FloatingActionButton(
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      disabledElevation: 0,
      heroTag: 'role-main-fab',
      tooltip: open ? 'Fechar ações' : 'Ações',
      focusNode: open ? null : _triggerFocus,
      backgroundColor: open ? scheme.surfaceContainerHighest : scheme.primary,
      foregroundColor: open ? scheme.onSurface : scheme.onPrimary,
      onPressed: _toggle,
      child: icon,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_buildActions(context).isEmpty) return const SizedBox.shrink();
    return SizedBox(
      key: _anchorKey,
      width: 56,
      height: 56,
      child: _menuRoute == null ? _mainButton(context) : null,
    );
  }
}
