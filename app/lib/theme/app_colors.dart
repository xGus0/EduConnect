import 'package:flutter/material.dart';

/// Paleta canônica do EduConnect.
///
/// Mantém a identidade navy/lilás da marca. Os tokens de container existem para
/// o modo claro não cair nos padrões derivados do Material 3 (que produziam
/// pílulas verdes/teal em `secondaryContainer` e cartões acinzentados sem
/// relação com a marca).
class AppColors {
  AppColors._();

  // Marca
  static const Color navy = Color(0xFF0A1030);
  static const Color brandNavy = Color(0xFF0A1030);
  static const Color navyLight = Color(0xFF1A2350);

  // Base
  static const Color surface = Color(0xFFFFFFFF);
  static const Color bgApp = Color(0xFFF7F5FF);
  static const Color purple = Color(0xFF7B61FF);
  static const Color purpleStrong = Color(0xFF5B3FE0);
  static const Color cyan = Color(0xFF00C2D9);
  static const Color mint = Color(0xFF12A87A);
  static const Color coral = Color(0xFFD93A5C);

  // Texto
  static const Color text = Color(0xFF17142B);
  static const Color muted = Color(0xFF5E5A75);
  static const Color textWhite = Color(0xFFFFFFFF);

  // Containers de marca (modo claro)
  static const Color purpleLight = Color(0xFFEDE9FF);
  static const Color onPurpleLight = Color(0xFF241A5C);
  static const Color cyanLight = Color(0xFFE2F7FB);
  static const Color onCyanLight = Color(0xFF06414B);
  static const Color mintLight = Color(0xFFDDF8ED);
  static const Color onMintLight = Color(0xFF06412F);
  static const Color coralLight = Color(0xFFFFE4EA);
  static const Color onCoralLight = Color(0xFF4C0E1F);

  // Superfícies tonais (modo claro)
  static const Color surfaceLowest = Color(0xFFFFFFFF);
  static const Color surfaceLow = Color(0xFFFAF8FF);
  static const Color surfaceContainer = Color(0xFFF3F0FC);
  static const Color surfaceHigh = Color(0xFFEDE9F8);
  static const Color surfaceHighest = Color(0xFFE6E1F3);
  static const Color onSurfaceVariant = Color(0xFF5E5A75);

  // Traços e estados
  static const Color divider = Color(0xFFE7E3F2);
  static const Color inputBorder = Color(0xFFD7D2E8);
  static const Color inputFill = Color(0xFFF6F4FC);
  static const Color outline = Color(0xFF8E89A5);
  static const Color outlineVariant = Color(0xFFD9D4E9);
  static const Color success = Color(0xFF0E8A63);
  static const Color successContainer = Color(0xFFDDF8ED);
  static const Color warning = Color(0xFFA76100);
  static const Color warningContainer = Color(0xFFFFEED2);
  static const Color danger = Color(0xFFC2324E);
  static const Color dangerContainer = Color(0xFFFFE1E7);
  static const Color shadow = Color(0x0F0A1030); // rgba(10,16,48,0.06)

  // Modo escuro (referência única para widgets que não usam ColorScheme)
  static const Color darkSurface = Color(0xFF171A2B);
  static const Color darkSurfaceLow = Color(0xFF1B1E32);
  static const Color darkSurfaceHigh = Color(0xFF292E47);
  static const Color darkScaffold = Color(0xFF10121E);
  static const Color darkOnSurface = Color(0xFFF1F0F8);
  static const Color darkPrimary = Color(0xFFB5A4FF);
}
