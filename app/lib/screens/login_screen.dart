import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../theme/app_colors.dart';
import '../widgets/edu_animated_icon.dart';
import '../widgets/edu_input.dart';
import '../services/app_auth.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _idController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _submitting = false;

  @override
  void dispose() {
    _idController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await AppAuth.signIn(
        identifier: _idController.text,
        password: _passwordController.text,
      );
      if (mounted) context.go('/home');
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(error is AuthFailure
                ? error.message
                : 'Não foi possível entrar. Verifique a conexão.')),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final accent = isDark ? scheme.primary : AppColors.purple;
    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: LayoutBuilder(builder: (context, viewport) {
          final compact = viewport.maxHeight < 700;
          final artHeight = compact
              ? (viewport.maxHeight * .23).clamp(134.0, 150.0)
              : (viewport.maxHeight * .29).clamp(175.0, 284.0);
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                    24, compact ? 2 : 10, 24, compact ? 0 : 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Image.asset('assets/logo_primary.png',
                          width: compact ? 42 : 48,
                          height: compact ? 42 : 48,
                          fit: BoxFit.contain,
                          semanticLabel: 'Símbolo original EduConnect'),
                      const SizedBox(width: 8),
                      Text('EduConnect',
                          style: TextStyle(
                            fontFamily: 'PlusJakartaSans',
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -.6,
                            color: scheme.onSurface,
                          )),
                    ]),
                    SizedBox(height: compact ? 2 : 14),
                    Image.asset('assets/garoto_login.png',
                        key: const ValueKey('login-student-artwork'),
                        height: artHeight,
                        fit: BoxFit.contain,
                        semanticLabel:
                            'Estudante com tablet e ícones de aprendizagem'),
                    SizedBox(height: compact ? 2 : 12),
                    Text('Acesso do Aluno',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontFamily: 'PlusJakartaSans',
                            color: scheme.onSurface,
                            fontSize: compact ? 25 : 27,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -.6)),
                    SizedBox(height: compact ? 2 : 6),
                    Text(
                        compact
                            ? 'Entre com ID, usuário ou e-mail e senha.'
                            : 'Entre com seu ID, nome de usuário ou e-mail e senha para acessar sua turma.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontFamily: 'PlusJakartaSans',
                            color: isDark
                                ? scheme.onSurfaceVariant
                                : AppColors.muted,
                            height: 1.45,
                            fontSize: 14)),
                    SizedBox(height: compact ? 8 : 24),
                    EduInput(
                        compact: compact,
                        label: compact ? null : 'ID, usuário ou e-mail',
                        hintText: compact
                            ? 'ID, usuário ou e-mail'
                            : 'Digite seu ID, usuário ou e-mail',
                        prefixIcon: LucideIcons.userRound,
                        controller: _idController),
                    SizedBox(height: compact ? 8 : 12),
                    EduInput(
                        compact: compact,
                        label: compact ? null : 'Senha',
                        hintText: compact ? 'Senha' : 'Sua senha de acesso',
                        prefixIcon: LucideIcons.lock,
                        suffixIcon: _obscurePassword
                            ? LucideIcons.eyeOff
                            : LucideIcons.eye,
                        obscureText: _obscurePassword,
                        controller: _passwordController,
                        onSuffixTap: () => setState(
                            () => _obscurePassword = !_obscurePassword)),
                    SizedBox(height: compact ? 8 : 24),
                    SizedBox(
                      height: 54,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                              colors: isDark
                                  ? [
                                      const Color(0xFF5841D1),
                                      const Color(0xFF8069E9)
                                    ]
                                  : [
                                      const Color(0xFF5146D7),
                                      AppColors.purple
                                    ]),
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                                color: accent.withValues(alpha: .23),
                                blurRadius: 16,
                                offset: const Offset(0, 8))
                          ],
                        ),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            key: const ValueKey('login-submit'),
                            onTap: _submitting ? null : _handleLogin,
                            borderRadius: BorderRadius.circular(16),
                            child: Center(
                                child: _submitting
                                    ? const SizedBox(
                                        width: 22,
                                        height: 22,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white))
                                    : const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                            Text('Entrar',
                                                style: TextStyle(
                                                    fontFamily:
                                                        'PlusJakartaSans',
                                                    color: Colors.white,
                                                    fontSize: 16,
                                                    fontWeight:
                                                        FontWeight.w700)),
                                            SizedBox(width: 12),
                                            EduAnimatedIcon(
                                                iconName: 'log-in',
                                                size: 19,
                                                color: Colors.white),
                                          ])),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: compact ? 2 : 12),
                    Center(
                        child: TextButton(
                      onPressed: () => context.push('/forgot-password'),
                      child: Text('Esqueceu a senha?',
                          style: TextStyle(
                              fontFamily: 'PlusJakartaSans',
                              color: accent,
                              fontSize: 14,
                              fontWeight: FontWeight.w600)),
                    )),
                    Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('Primeiro acesso? ',
                              style: TextStyle(
                                  fontFamily: 'PlusJakartaSans',
                                  fontSize: 14,
                                  color: isDark
                                      ? scheme.onSurfaceVariant
                                      : AppColors.muted)),
                          TextButton(
                              onPressed: () => context.push('/register'),
                              child: Text('Solicitar cadastro',
                                  style: TextStyle(
                                      fontFamily: 'PlusJakartaSans',
                                      color: accent,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700))),
                        ]),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
      if (kIsWeb)
        Positioned(
          top: 4,
          right: 8,
          child: IconButton(
            tooltip: 'Baixar aplicativo Android (.APK)',
            icon: Icon(
              LucideIcons.download,
              size: 20,
              color: scheme.onSurfaceVariant,
            ),
            onPressed: () => context.push('/download'),
          ),
        ),
    ],
  ),
),
);
  }
}
