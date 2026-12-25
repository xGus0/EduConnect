import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ThemeChoice { system, light, dark }

class ThemeController extends ChangeNotifier {
  // Use dark only during the brief preference-loading window. Once loaded,
  // follow the device unless the user previously selected a manual theme.
  ThemeChoice choice = ThemeChoice.dark;
  static const _storageKey = 'educonnect_theme_choice';

  ThemeMode get themeMode => switch (choice) {
        ThemeChoice.system => ThemeMode.system,
        ThemeChoice.light => ThemeMode.light,
        ThemeChoice.dark => ThemeMode.dark,
      };

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    choice = ThemeChoice.values.firstWhere(
      (value) => value.name == prefs.getString(_storageKey),
      orElse: () => ThemeChoice.system,
    );
    notifyListeners();
  }

  Future<void> setChoice(ThemeChoice next) async {
    if (next == choice) return;
    choice = next;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, next.name);
  }
}
