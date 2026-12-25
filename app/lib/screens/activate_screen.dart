import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../widgets/activation_pin_input.dart';
import '../widgets/password_strength_meter.dart';
import '../widgets/edu_button.dart';
import '../widgets/edu_input.dart';
import '../services/app_auth.dart';

class ActivateScreen extends StatefulWidget {
  const ActivateScreen({super.key, this.activate = AppAuth.activate});

  final Future<void> Function({
    required String identifier,
    required String verificationCode,
    required String password,
  }) activate;

  @override
  State<ActivateScreen> createState() => _ActivateScreenState();
}

class _ActivateScreenState extends State<ActivateScreen> {
  final _identifierController = TextEditingController();
  final _activationCodeController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmationController = TextEditingController();
  String? _confirmationError;
  String? _error;
  bool _obscurePassword = true;
  bool _submitting = false;

  Future<void> _handleActivation() async {
    if (_submitting) return;
    if (_identifierController.text.trim().isEmpty) {
      setState(() => _error = 'Informe seu ID ou nome de usuário.');
      return;
    }
    if (!RegExp(r'^\d{4}$').hasMatch(_activationCodeController.text)) {
      setState(() => _error = 'Informe os 4 dígitos do convite.');
      return;
    }
    if (utf8.encode(_passwordController.text).length > 72) {
      setState(() =>
          _error = 'A senha excede o limite de 72 bytes. Reduza o tamanho.');
      return;
    }
    if (_passwordController.text.runes.length < 12) {
      setState(() => _error = 'Use pelo menos 12 caracteres na senha.');
      return;
    }
    if (_confirmationController.text != _passwordController.text) {
      setState(() => _confirmationError = 'As senhas não coincidem.');
      return;
    }
    setState(() {
      _confirmationError = null;
      _error = null;
    });
    setState(() => _submitting = true);
    try {
      await widget.activate(
        identifier: _identifierController.text,
        verificationCode: _activationCodeController.text,
        password: _passwordController.text,
      );
      if (mounted) context.go('/home');
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error is AuthFailure
          ? error.message
          : 'Não foi possível ativar. Verifique a conexão e tente novamente.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  void dispose() {
    _identifierController.dispose();
    _activationCodeController.dispose();
    _passwordController.dispose();
    _confirmationController.dispose();
    super.dispose();
  }

  void _showHelp() {
    showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => SafeArea(
                child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Ajuda com o convite',
                        style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 16),
                    const Text(
                        'Confira o convite recebido e use seu ID ou nome de usuário. O e-mail usado para receber o convite não serve para ativar a conta.'),
                    const SizedBox(height: 12),
                    const Text(
                        'Código expirado ou bloqueado? Peça um novo convite a quem criou seu acesso. Não compartilhe sua senha nem seu código.'),
                    const SizedBox(height: 20),
                    const Text('Suporte do desenvolvedor'),
                    const SelectableText('contato@gusdev.online'),
                    TextButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(const ClipboardData(
                              text: 'contato@gusdev.online'));
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('E-mail de suporte copiado.')));
                          }
                        },
                        icon: const Icon(Icons.copy_outlined),
                        label: const Text('Copiar e-mail'),
                        style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48))),
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48)),
                        child: const Text('Entendi')),
                  ]),
            )));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        title: const Text('Ativar Conta'),
        centerTitle: true,
        leading: IconButton(
            tooltip: 'Voltar',
            icon: const Icon(LucideIcons.arrowLeft),
            onPressed: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go('/login');
              }
            }),
      ),
      body: SafeArea(
          child: Center(
              child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
          child: AutofillGroup(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Row(children: [
                  Image.asset('assets/logo_primary.png', width: 40, height: 40),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Text('EduConnect',
                          style: TextStyle(
                              color: colors.onSurface,
                              fontSize: 18,
                              fontWeight: FontWeight.w700)))
                ]),
                const SizedBox(height: 20),
                Text('Seu primeiro passo no EduConnect',
                    style: TextStyle(
                        fontFamily: 'PlusJakartaSans',
                        fontSize: 28,
                        height: 1.2,
                        fontWeight: FontWeight.w800,
                        color: colors.onSurface)),
                const SizedBox(height: 10),
                Text(
                    'Ative seu acesso para acompanhar materiais, agenda e avisos da sua turma.',
                    style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 14,
                        height: 1.5)),
                const SizedBox(height: 28),
                Text('Identifique sua conta',
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface)),
                const SizedBox(height: 12),
                EduInput(
                    label: 'ID ou nome de usuário',
                    hintText: 'Como aparece no seu convite',
                    prefixIcon: LucideIcons.user,
                    controller: _identifierController),
                const SizedBox(height: 24),
                ActivationPinInput(
                    controller: _activationCodeController,
                    enabled: !_submitting),
                const SizedBox(height: 10),
                Text(
                    'Após três tentativas com código incorreto, solicite um novo convite. O código será conferido ao criar seu acesso.',
                    style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 12,
                        height: 1.5)),
                const SizedBox(height: 28),
                Text('Crie sua senha',
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface)),
                const SizedBox(height: 12),
                EduInput(
                    label: 'Nova Senha',
                    hintText: 'Pelo menos 12 caracteres',
                    prefixIcon: LucideIcons.lock,
                    obscureText: _obscurePassword,
                    controller: _passwordController,
                    onChanged: (_) => setState(() {})),
                TextButton.icon(
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                    icon: Icon(
                        _obscurePassword ? LucideIcons.eye : LucideIcons.eyeOff,
                        size: 18),
                    label: Text(
                        _obscurePassword ? 'Mostrar senhas' : 'Ocultar senhas'),
                    style:
                        TextButton.styleFrom(minimumSize: const Size(48, 48))),
                PasswordStrengthMeter(password: _passwordController.text),
                const SizedBox(height: 20),
                EduInput(
                    label: 'Confirmar senha',
                    hintText: 'Repita a nova senha',
                    controller: _confirmationController,
                    obscureText: _obscurePassword,
                    errorText: _confirmationError),
                const SizedBox(height: 24),
                if (_error != null)
                  Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Semantics(
                          liveRegion: true,
                          child: Text(_error!,
                              style: TextStyle(color: colors.error)))),
                EduButton(
                    label: 'Criar Acesso',
                    icon: LucideIcons.arrowRight,
                    isLoading: _submitting,
                    onPressed: _submitting ? null : _handleActivation),
                const SizedBox(height: 12),
                Center(
                    child: TextButton(
                        onPressed: _showHelp,
                        style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48)),
                        child: const Text('Precisa de ajuda com o convite?',
                            textAlign: TextAlign.center))),
                const SizedBox(height: 20),
                Center(
                    child: Text('Gusdev Apps • educonnect.gusdev.online',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: colors.onSurfaceVariant, fontSize: 11))),
              ])),
        ),
      ))),
    );
  }
}
