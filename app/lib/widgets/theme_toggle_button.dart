import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../theme/theme_controller.dart';
import 'edu_animated_icon.dart';

/// Botão expressivo de alternância de tema (Claro / Escuro)
/// com microinteração animada e transição suave.
class ThemeToggleButton extends StatefulWidget {
  final double size;
  const ThemeToggleButton({super.key, this.size = 20});

  @override
  State<ThemeToggleButton> createState() => _ThemeToggleButtonState();
}

class _ThemeToggleButtonState extends State<ThemeToggleButton>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _rotationAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _rotationAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeInOutBack,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggleTheme() {
    final controller = context.read<ThemeController>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    _controller.forward(from: 0.0);
    controller.setChoice(isDark ? ThemeChoice.light : ThemeChoice.dark);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final iconName = isDark
        ? 'moon-filled-to-sunny-filled-loop-transition'
        : 'moon-filled-loop';
    final iconColor = isDark ? const Color(0xFFFFD166) : scheme.primary;

    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.2),
        ),
      ),
      child: IconButton(
        tooltip: isDark ? 'Mudar para tema claro' : 'Mudar para tema escuro',
        onPressed: _toggleTheme,
        icon: RotationTransition(
          turns: _rotationAnimation,
          child: EduAnimatedIcon(
            iconName: iconName,
            size: widget.size,
            color: iconColor,
          ),
        ),
      ),
    );
  }
}
