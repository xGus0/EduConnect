import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../services/app_auth.dart';
import '../theme/app_colors.dart';
import '../widgets/edu_button.dart';
import '../widgets/edu_input.dart';

enum RecoveryStage {
  request,
  verify,
  reset,
  success,
}

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({
    super.key,
    this.onRequestRecovery = AppAuth.requestPasswordRecovery,
    this.onVerifyCode = AppAuth.verifyPasswordRecovery,
    this.onResetPassword = AppAuth.resetPassword,
  });

  final Future<void> Function(String identifier) onRequestRecovery;
  final Future<String> Function({required String identifier, required String code})
      onVerifyCode;
  final Future<void> Function({
    required String resetToken,
    required String newPassword,
  }) onResetPassword;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  RecoveryStage _stage = RecoveryStage.request;

  final _identifierController = TextEditingController();
  final _codeController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  String? _resetToken;
  String? _error;
  bool _submitting = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;

  Timer? _cooldownTimer;
  int _cooldownSeconds = 60;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _identifierController.dispose();
    _codeController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    setState(() => _cooldownSeconds = 60);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        if (mounted) setState(() => _cooldownSeconds = 0);
      } else {
        if (mounted) setState(() => _cooldownSeconds--);
      }
    });
  }

  void _handleBack() {
    if (_stage == RecoveryStage.verify) {
      setState(() {
        _stage = RecoveryStage.request;
        _error = null;
      });
      return;
    }
    if (_stage == RecoveryStage.reset) {
      setState(() {
        _stage = RecoveryStage.request;
        _resetToken = null;
        _codeController.clear();
        _passwordController.clear();
        _confirmController.clear();
        _error = null;
      });
      return;
    }
    _navigateBackToLogin();
  }

  void _navigateBackToLogin() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/login');
    }
  }

  Future<void> _handleRequestRecovery() async {
    if (_submitting) return;
    final identifier = _identifierController.text.trim();
    if (identifier.isEmpty) {
      setState(() => _error = 'Informe seu ID, usuário ou e-mail.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      await widget.onRequestRecovery(identifier);
      if (!mounted) return;
      setState(() {
        _stage = RecoveryStage.verify;
        _error = null;
      });
      _startCooldown();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is AuthFailure
            ? e.message
            : 'Falha na conexão com o servidor.';
      });
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  Future<void> _handleResend() async {
    if (_submitting || _cooldownSeconds > 0) return;
    final identifier = _identifierController.text.trim();
    if (identifier.isEmpty) return;

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      await widget.onRequestRecovery(identifier);
      if (!mounted) return;
      _startCooldown();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is AuthFailure
            ? e.message
            : 'Falha ao reenviar código.';
      });
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  Future<void> _handleVerifyCode() async {
    if (_submitting) return;
    final code = _codeController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _error = 'Informe o código de 6 dígitos.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final token = await widget.onVerifyCode(
        identifier: _identifierController.text.trim(),
        code: code,
      );
      if (!mounted) return;
      setState(() {
        _resetToken = token;
        _stage = RecoveryStage.reset;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is AuthFailure
            ? e.message
            : 'Código inválido ou expirado.';
      });
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  Future<void> _handleResetPassword() async {
    if (_submitting) return;
    final newPassword = _passwordController.text;
    final confirmPassword = _confirmController.text;
    final token = _resetToken;

    if (token == null || token.isEmpty) {
      setState(() => _error = 'Sessão de recuperação inválida. Tente novamente.');
      return;
    }

    if (newPassword.length < 12) {
      setState(() => _error = 'Use pelo menos 12 caracteres na senha.');
      return;
    }

    if (utf8.encode(newPassword).length > 72) {
      setState(() =>
          _error = 'A senha excede o limite de 72 bytes. Reduza o tamanho.');
      return;
    }

    if (confirmPassword != newPassword) {
      setState(() => _error = 'As senhas não coincidem.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      await widget.onResetPassword(
        resetToken: token,
        newPassword: newPassword,
      );
      if (!mounted) return;
      setState(() {
        _stage = RecoveryStage.success;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is AuthFailure
            ? e.message
            : 'Não foi possível redefinir a senha.';
      });
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        backgroundColor: scheme.surface,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Voltar',
          onPressed: _handleBack,
          icon: Icon(LucideIcons.arrowLeft, color: scheme.onSurface),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 76,
                      height: 76,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: scheme.brightness == Brightness.dark
                            ? AppColors.navyLight
                            : AppColors.purpleLight,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Image.asset(
                        'assets/logo_primary.png',
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.high,
                        semanticLabel: 'Símbolo original EduConnect',
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (_stage == RecoveryStage.request) _buildRequestStage(scheme),
                  if (_stage == RecoveryStage.verify) _buildVerifyStage(scheme),
                  if (_stage == RecoveryStage.reset) _buildResetStage(scheme),
                  if (_stage == RecoveryStage.success) _buildSuccessStage(scheme),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRequestStage(ColorScheme scheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Recuperar senha',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: 25,
            height: 1.2,
            fontWeight: FontWeight.w800,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Informe seu identificador cadastrado para receber o código de verificação.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: 14,
            height: 1.5,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 24),
        EduInput(
          label: 'Identificador',
          hintText: 'ID, usuário ou e-mail',
          prefixIcon: LucideIcons.user,
          controller: _identifierController,
          keyboardType: TextInputType.emailAddress,
          errorText: _error,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
        const SizedBox(height: 24),
        EduButton(
          label: 'Enviar código',
          isLoading: _submitting,
          onPressed: _submitting ? null : _handleRequestRecovery,
        ),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: _navigateBackToLogin,
          style: OutlinedButton.styleFrom(
            foregroundColor: scheme.primary,
            minimumSize: const Size.fromHeight(52),
            shape: const StadiumBorder(),
          ),
          child: const Text('Voltar para entrar'),
        ),
      ],
    );
  }

  Widget _buildVerifyStage(ColorScheme scheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Verificar código',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: 25,
            height: 1.2,
            fontWeight: FontWeight.w800,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Se a conta existir, enviamos as instruções de recuperação para o e-mail cadastrado.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: 14,
            height: 1.5,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'O código expira em 15 minutos.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: scheme.primary,
          ),
        ),
        const SizedBox(height: 24),
        EduInput(
          label: 'Código de verificação',
          hintText: '000000',
          prefixIcon: LucideIcons.keyRound,
          controller: _codeController,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          errorText: _error,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
        const SizedBox(height: 12),
        Center(
          child: _cooldownSeconds > 0
              ? Text(
                  'Reenviar código (${_cooldownSeconds}s)',
                  style: TextStyle(
                    fontFamily: 'PlusJakartaSans',
                    fontSize: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                )
              : TextButton(
                  onPressed: _submitting ? null : _handleResend,
                  child: const Text('Reenviar código'),
                ),
        ),
        const SizedBox(height: 20),
        EduButton(
          label: 'Verificar',
          isLoading: _submitting,
          onPressed: _submitting ? null : _handleVerifyCode,
        ),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: _handleBack,
          style: OutlinedButton.styleFrom(
            foregroundColor: scheme.primary,
            minimumSize: const Size.fromHeight(52),
            shape: const StadiumBorder(),
          ),
          child: const Text('Alterar identificador'),
        ),
      ],
    );
  }

  Widget _buildResetStage(ColorScheme scheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Nova senha',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: 25,
            height: 1.2,
            fontWeight: FontWeight.w800,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Crie uma senha de 12 a 72 bytes para sua conta.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: 14,
            height: 1.5,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 24),
        EduInput(
          label: 'Nova senha',
          hintText: 'Mínimo de 12 caracteres',
          prefixIcon: LucideIcons.lock,
          obscureText: _obscurePassword,
          suffixIcon:
              _obscurePassword ? LucideIcons.eye : LucideIcons.eyeOff,
          onSuffixTap: () =>
              setState(() => _obscurePassword = !_obscurePassword),
          controller: _passwordController,
          errorText: _error,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
        const SizedBox(height: 16),
        EduInput(
          label: 'Confirmar nova senha',
          hintText: 'Repita a nova senha',
          prefixIcon: LucideIcons.lock,
          obscureText: _obscureConfirm,
          suffixIcon:
              _obscureConfirm ? LucideIcons.eye : LucideIcons.eyeOff,
          onSuffixTap: () =>
              setState(() => _obscureConfirm = !_obscureConfirm),
          controller: _confirmController,
        ),
        const SizedBox(height: 24),
        EduButton(
          label: 'Redefinir senha',
          isLoading: _submitting,
          onPressed: _submitting ? null : _handleResetPassword,
        ),
      ],
    );
  }

  Widget _buildSuccessStage(ColorScheme scheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(
          LucideIcons.checkCircle2,
          size: 64,
          color: scheme.primary,
        ),
        const SizedBox(height: 20),
        Text(
          'Senha alterada com sucesso!',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Sua senha foi redefinida. Faça login com suas novas credenciais.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: 14,
            height: 1.5,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 28),
        EduButton(
          label: 'Voltar para entrar',
          onPressed: _navigateBackToLogin,
        ),
      ],
    );
  }
}
