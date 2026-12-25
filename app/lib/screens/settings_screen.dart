import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../theme/theme_controller.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<ThemeController>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final icon = isDark ? LucideIcons.moon : LucideIcons.sun;
    return Scaffold(
      appBar: AppBar(title: const Text('Configurações')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('Aparência', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text('Escolha como o EduConnect deve aparecer.',
              style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 18),
          LayoutBuilder(builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            return SegmentedButton<ThemeChoice>(
              direction: constraints.maxWidth < 360 * scale
                  ? Axis.vertical
                  : Axis.horizontal,
              segments: const [
                ButtonSegment(
                    value: ThemeChoice.system,
                    label: Text('Sistema'),
                    icon: Icon(LucideIcons.smartphone)),
                ButtonSegment(
                    value: ThemeChoice.light,
                    label: Text('Claro'),
                    icon: Icon(LucideIcons.sun)),
                ButtonSegment(
                    value: ThemeChoice.dark,
                    label: Text('Escuro'),
                    icon: Icon(LucideIcons.moon)),
              ],
              selected: {controller.choice},
              onSelectionChanged: (selection) =>
                  controller.setChoice(selection.first),
            );
          }),
          const SizedBox(height: 24),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 420),
            switchInCurve: Curves.easeOutBack,
            switchOutCurve: Curves.easeIn,
            transitionBuilder: (child, animation) => RotationTransition(
              turns: Tween<double>(begin: 0.82, end: 1).animate(animation),
              child: ScaleTransition(scale: animation, child: child),
            ),
            child: Icon(icon,
                key: ValueKey(isDark),
                size: 52,
                color:
                    isDark ? const Color(0xFFFFD166) : const Color(0xFFFFA726)),
          ),
          const SizedBox(height: 8),
          Center(
              child: Text(isDark ? 'Tema escuro ativo' : 'Tema claro ativo')),
        ],
      ),
    );
  }
}
