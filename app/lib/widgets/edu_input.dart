import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';

class EduInput extends StatelessWidget {
  final String hintText;
  final String? label;
  final IconData? prefixIcon;
  final IconData? suffixIcon;
  final bool obscureText;
  final bool compact;
  final TextEditingController? controller;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final VoidCallback? onSuffixTap;
  final ValueChanged<String>? onChanged;
  final String? errorText;

  const EduInput({
    super.key,
    required this.hintText,
    this.label,
    this.prefixIcon,
    this.suffixIcon,
    this.obscureText = false,
    this.compact = false,
    this.controller,
    this.keyboardType,
    this.inputFormatters,
    this.onSuffixTap,
    this.onChanged,
    this.errorText,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null) ...[
          Text(
            label!,
            style: TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: colors.onSurface,
            ),
          ),
          SizedBox(height: compact ? 4 : 8),
        ],
        Semantics(label: label, child: TextField(
          controller: controller,
          obscureText: obscureText,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          onChanged: onChanged,
          style: TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: 14,
            color: colors.onSurface,
          ),
          decoration: InputDecoration(
            hintText: hintText,
            hintStyle: TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontSize: 14,
              color: colors.onSurfaceVariant,
            ),
            errorText: errorText,
            // Mensagem de erro legivel: cor/borda do tema, peso 600 e respiro.
            errorStyle: TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontSize: 12.5,
              height: 1.3,
              fontWeight: FontWeight.w600,
              color: colors.error,
            ),
            prefixIcon: prefixIcon != null
                ? Icon(prefixIcon, color: colors.onSurfaceVariant, size: 20)
                : null,
            suffixIcon: suffixIcon != null
                ? GestureDetector(
                    onTap: onSuffixTap,
                    child: Icon(suffixIcon,
                        color: colors.onSurfaceVariant, size: 20),
                  )
                : null,
            filled: true,
            fillColor: Theme.of(context).inputDecorationTheme.fillColor ??
                colors.surfaceContainerHighest,
            contentPadding: EdgeInsets.symmetric(
                horizontal: 16, vertical: compact ? 10 : 16),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusInput),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusInput),
              borderSide: BorderSide(color: colors.outline),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusInput),
              borderSide: BorderSide(color: colors.primary, width: 2),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusInput),
              borderSide: BorderSide(color: colors.error, width: 2),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusInput),
              borderSide: BorderSide(color: colors.error, width: 2),
            ),
          ),
        )),
      ],
    );
  }
}
