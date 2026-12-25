import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../theme/app_colors.dart';
import 'edu_animated_icon.dart';

class BottomNav extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  const BottomNav({super.key, required this.currentIndex, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final indicator = isDark ? const Color(0xFF32285E) : AppColors.purpleLight;

    return NavigationBar(
      elevation: 0,
      selectedIndex: currentIndex,
      onDestinationSelected: onTap,
      indicatorColor: indicator,
      animationDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      destinations: const [
        NavigationDestination(
          icon: EduAnimatedIcon(iconName: 'home-md', size: 22),
          selectedIcon: EduAnimatedIcon(iconName: 'home-md', size: 22),
          label: 'Início',
        ),
        NavigationDestination(
          icon: Icon(LucideIcons.layoutGrid, size: 22),
          selectedIcon: Icon(LucideIcons.layoutGrid, size: 22),
          label: 'Turmas',
        ),
        NavigationDestination(
          icon: EduAnimatedIcon(iconName: 'calendar-twotone', size: 22),
          selectedIcon: EduAnimatedIcon(iconName: 'calendar-twotone', size: 22),
          label: 'Agenda',
        ),
        if (kIsWeb)
          NavigationDestination(
            icon: EduAnimatedIcon(iconName: 'downloading-loop', size: 22),
            selectedIcon: EduAnimatedIcon(iconName: 'downloading-loop', size: 22),
            label: 'Baixar App',
          ),
        NavigationDestination(
          icon: EduAnimatedIcon(iconName: 'account', size: 22),
          selectedIcon: EduAnimatedIcon(iconName: 'account', size: 22),
          label: 'Perfil',
        ),
      ],
    );
  }
}

