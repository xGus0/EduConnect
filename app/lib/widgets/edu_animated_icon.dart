import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

enum IconAnimType {
  drawIn,
  spin,
  pulse,
  swap,
}

/// Catálogo canônico de ícones do EduConnect.
///
/// Os nomes antigos (`assets/icons/*.svg`) continuam aceitos como chave pública
/// do widget, mas o desenho agora vem da família Lucide: os SVGs originais eram
/// exports "two-tone/loop" com `stroke-dasharray` e `fill-opacity="0"`, que o
/// `flutter_svg` renderizava como contorno tracejado/parcial — o ícone
/// "quebrado". Lucide é traço contínuo, herda a cor do `IconTheme`/`ColorScheme`
/// e desenha igual em Android e Web.
class EduIcons {
  EduIcons._();

  /// Nome legado -> ícone Lucide equivalente.
  static const Map<String, IconData> catalog = <String, IconData>{
    // Navegação principal
    'home-md': LucideIcons.house,
    'home': LucideIcons.house,
    'calendar-twotone': LucideIcons.calendarDays,
    'calendar': LucideIcons.calendarDays,
    'calendar-month': LucideIcons.calendarRange,
    'clock': LucideIcons.clock,
    'cog': LucideIcons.settings,
    'settings': LucideIcons.settings,
    'log-in': LucideIcons.logIn,
    'log-out': LucideIcons.logOut,
    'account': LucideIcons.user,
    'user': LucideIcons.user,
    'account-add': LucideIcons.userPlus,
    'account-remove': LucideIcons.userMinus,
    'account-delete': LucideIcons.userMinus,
    'account-alert': LucideIcons.userX,
    'account-alert-loop': LucideIcons.userX,
    'account-check': LucideIcons.userCheck,
    // Ações e arquivos
    'confirm-square-twotone': LucideIcons.squareCheck,
    'close-square-twotone': LucideIcons.squareX,
    'file-document-plus-filled': LucideIcons.filePlus,
    'downloading-loop': LucideIcons.download,
    'uploading-loop': LucideIcons.upload,
    'hazard-lights-off-loop': LucideIcons.triangleAlert,
    'blocks-shuffle-loading': LucideIcons.blocks,
    // Conexão e tema
    'wifi-fade-loading': LucideIcons.wifi,
    'wifi-off': LucideIcons.wifiOff,
    'moon-filled-loop': LucideIcons.moon,
    'moon-filled-to-sunny-filled-loop-transition': LucideIcons.sunMoon,
    'sun': LucideIcons.sun,
    // Semânticos extras
    'alert': LucideIcons.circleAlert,
    'book': LucideIcons.bookOpen,
    'cap': LucideIcons.graduationCap,
    'chart': LucideIcons.chartColumn,
    'pie': LucideIcons.chartPie,
    'megaphone': LucideIcons.megaphone,
    'message': LucideIcons.messageSquare,
    'palette': LucideIcons.palette,
    'lock': LucideIcons.lock,
    'key': LucideIcons.keyRound,
    'edit': LucideIcons.squarePen,
    'checklist': LucideIcons.listChecks,
    'users': LucideIcons.users,
    'badge-check': LucideIcons.badgeCheck,
    'trash': LucideIcons.trash2,
  };

  /// Ícone para um nome do catálogo; nunca retorna nulo.
  static IconData resolve(String name) {
    final key = name.trim();
    return catalog[key] ??
        catalog[key.replaceAll('.svg', '')] ??
        LucideIcons.circleAlert;
  }
}

/// Widget para renderizar e animar os ícones do EduConnect.
/// Respeita animações reduzidas do sistema e reage ao toque com animação.
class EduAnimatedIcon extends StatefulWidget {
  final String iconName;
  final double size;
  final Color? color;
  final IconAnimType? animType;
  final VoidCallback? onTap;
  final bool loop;
  final bool replayOnTap;

  const EduAnimatedIcon({
    super.key,
    required this.iconName,
    this.size = 24.0,
    this.color,
    this.animType,
    this.onTap,
    this.loop = false,
    this.replayOnTap = false,
  });

  @override
  State<EduAnimatedIcon> createState() => _EduAnimatedIconState();
}

class _EduAnimatedIconState extends State<EduAnimatedIcon>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;
  late IconAnimType _type;

  @override
  void initState() {
    super.initState();
    _type = widget.animType ?? _deduceType(widget.iconName);
    final duration = _type == IconAnimType.spin
        ? const Duration(milliseconds: 1400)
        : const Duration(milliseconds: 450);

    _controller = AnimationController(vsync: this, duration: duration);
    _animation = CurvedAnimation(parent: _controller, curve: Curves.easeInOut);

    if (widget.loop) {
      _controller.repeat();
    } else if (_type == IconAnimType.drawIn) {
      _controller.forward();
    }
  }

  IconAnimType _deduceType(String name) {
    if (name.contains('loop') || name.contains('loading') || name == 'clock' || name == 'cog') {
      if (name.contains('clock') || name == 'cog' || name.contains('downloading') || name.contains('uploading')) {
        return IconAnimType.spin;
      }
      return IconAnimType.pulse;
    }
    if (name.contains('transition')) {
      return IconAnimType.swap;
    }
    return IconAnimType.drawIn;
  }

  @override
  void didUpdateWidget(covariant EduAnimatedIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.iconName != widget.iconName) {
      _type = widget.animType ?? _deduceType(widget.iconName);
      _controller.reset();
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _triggerTap() {
    _controller.forward(from: 0.0);
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final iconTheme = IconTheme.of(context);
    final iconColor = widget.color ?? iconTheme.color ?? scheme.onSurfaceVariant;

    final reduced = MediaQuery.disableAnimationsOf(context);

    Widget icon = Icon(
      EduIcons.resolve(widget.iconName),
      size: widget.size,
      color: iconColor,
    );

    if (!reduced) {
      switch (_type) {
        case IconAnimType.spin:
          icon = RotationTransition(turns: _animation, child: icon);
          break;
        case IconAnimType.pulse:
          icon = ScaleTransition(
            scale: Tween<double>(begin: 0.88, end: 1.12).animate(
              CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
            ),
            child: icon,
          );
          break;
        case IconAnimType.drawIn:
          icon = ScaleTransition(
            scale: Tween<double>(begin: 0.85, end: 1.0).animate(_animation),
            child: FadeTransition(opacity: _animation, child: icon),
          );
          break;
        case IconAnimType.swap:
          icon = RotationTransition(
            turns: Tween<double>(begin: 0.0, end: 0.5).animate(_animation),
            child: icon,
          );
          break;
      }
    }

    if (widget.onTap != null || widget.replayOnTap) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _triggerTap,
        child: icon,
      );
    }

    return icon;
  }
}
