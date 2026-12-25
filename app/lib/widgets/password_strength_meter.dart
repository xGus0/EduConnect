import 'package:flutter/material.dart';

class PasswordStrengthMeter extends StatelessWidget {
  const PasswordStrengthMeter({super.key, required this.password});
  final String password;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final length = password.runes.length;
    final level = length == 0
        ? 0
        : length < 12
            ? 1
            : length < 16
                ? 2
                : 3;
    final label = length < 12
        ? 'Use pelo menos 12 caracteres'
        : length < 16
            ? 'Comprimento mínimo atendido'
            : 'Comprimento recomendado';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ExcludeSemantics(
          child: Row(
              children: List.generate(
                  3,
                  (i) => Expanded(
                          child: Padding(
                        padding: EdgeInsets.only(right: i == 2 ? 0 : 6),
                        child: AnimatedContainer(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 160),
                          height: 4,
                          decoration: BoxDecoration(
                              color: i < level
                                  ? colors.primary
                                  : colors.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(2)),
                        ),
                      ))))),
      const SizedBox(height: 8),
      Text(label,
          style: TextStyle(
              color: colors.onSurface,
              fontSize: 12,
              fontWeight: FontWeight.w600)),
      const SizedBox(height: 4),
      Text(
          'Prefira uma frase longa e exclusiva. O comprimento não garante segurança.',
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12)),
    ]);
  }
}
