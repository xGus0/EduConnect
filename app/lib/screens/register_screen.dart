import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../services/student_registration.dart';
import '../theme/app_theme.dart';
import '../widgets/edu_button.dart';
import '../widgets/edu_input.dart';

// Etapas do cadastro
enum _Step { identity, institutional, password }

class RegisterScreen extends StatefulWidget {
  final StudentRegistrationService? service;
  final VoidCallback? onNavigateToLogin;

  const RegisterScreen({
    super.key,
    this.service,
    this.onNavigateToLogin,
  });

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _fullNameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _institutionalIdController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _isSubmitting = false;
  bool _isSuccess = false;
  String? _errorMessage;

  _Step _step = _Step.identity;
  late final StudentRegistrationService _registrationService;

  static int _stepIndex(_Step s) => _Step.values.indexOf(s);

  static const _stepTitles = ['Identidade', 'Acesso Institucional', 'Senha'];
  static const _stepIcons = [LucideIcons.user, LucideIcons.badgeCheck, LucideIcons.lock];

  @override
  void initState() {
    super.initState();
    _registrationService = widget.service ?? StudentRegistrationService();
  }

  @override
  void dispose() {
    _fullNameController.dispose();
    _usernameController.dispose();
    _institutionalIdController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  // Valida somente os campos da etapa atual antes de avançar
  String? _validateCurrentStep() {
    switch (_step) {
      case _Step.identity:
        final name = _fullNameController.text.trim();
        if (name.isEmpty) return 'Informe seu nome completo.';
        if (name.length > 160) return 'Nome completo deve ter no máximo 160 caracteres.';
        final user = _usernameController.text.trim();
        final re = RegExp(r'^[A-Za-z][A-Za-z0-9_.]{2,39}$');
        if (user.isEmpty || !re.hasMatch(user)) {
          return 'Nome de usuário deve ter de 3 a 40 caracteres e começar com uma letra sem acento. Use apenas letras sem acentos, números, ponto (.) ou underline (_), sem espaços ou ç.';
        }
        return null;

      case _Step.institutional:
        final id = _institutionalIdController.text.trim();
        if (id.isEmpty) return 'Informe a matrícula institucional.';
        if (id.length > 64) return 'Matrícula institucional deve ter no máximo 64 caracteres.';
        final email = _emailController.text.trim();
        final emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
        if (email.isEmpty || email.length > 254 || !emailRe.hasMatch(email)) {
          return 'Informe um e-mail válido.';
        }
        return null;

      case _Step.password:
        if (_passwordController.text != _confirmPasswordController.text) {
          return 'As senhas não coincidem.';
        }
        return null; // validação completa de senha via service.validate()
    }
  }

  void _goNext() {
    final err = _validateCurrentStep();
    if (err != null) {
      setState(() => _errorMessage = err);
      return;
    }
    if (_stepIndex(_step) == _Step.values.length - 1) return;
    setState(() {
      _errorMessage = null;
      _step = _Step.values[_stepIndex(_step) + 1];
    });
  }

  void _goBack() {
    if (_stepIndex(_step) == 0) {
      _handleBackToLogin();
      return;
    }
    setState(() {
      _errorMessage = null;
      _step = _Step.values[_stepIndex(_step) - 1];
    });
  }

  Future<void> _handleSubmit() async {
    if (_isSubmitting) return;

    final localErr = _validateCurrentStep();
    if (localErr != null) {
      setState(() => _errorMessage = localErr);
      return;
    }

    final fullName = _fullNameController.text;
    final username = _usernameController.text;
    final institutionalId = _institutionalIdController.text;
    final email = _emailController.text;
    final password = _passwordController.text;

    // Validação de fronteira completa antes de ir à rede
    try {
      _registrationService.validate(
        fullName: fullName,
        username: username,
        institutionalId: institutionalId,
        email: email,
        password: password,
      );
    } on StudentRegistrationException catch (e) {
      setState(() => _errorMessage = e.message);
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final result = await _registrationService.register(
        fullName: fullName,
        username: username,
        institutionalId: institutionalId,
        email: email,
        password: password,
      );

      if (!mounted) return;

      if (result.ok && result.pending) {
        // Limpa credenciais sensíveis da memória
        _passwordController.clear();
        _confirmPasswordController.clear();
        setState(() {
          _isSuccess = true;
          _isSubmitting = false;
        });
      } else {
        setState(() {
          _errorMessage = 'Não foi possível concluir o cadastro.';
          _isSubmitting = false;
        });
      }
    } on StudentRegistrationException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _isSubmitting = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Ocorreu um erro inesperado. Tente novamente.';
        _isSubmitting = false;
      });
    }
  }

  void _handleBackToLogin() {
    if (widget.onNavigateToLogin != null) {
      widget.onNavigateToLogin!();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        child: _isSuccess ? _buildSuccessView() : _buildStepperView(),
      ),
    );
  }

  // ── Casca: cartão centrado, sem abismo vertical ─────────────────────────────

  Widget _buildStepperView() {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLow;
    final border = isDark ? scheme.outline.withValues(alpha: 0.5) : scheme.outlineVariant;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 640;
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxWidth: 520),
                margin: EdgeInsets.symmetric(
                  horizontal: wide ? 24 : 14,
                  vertical: wide ? 32 : 14,
                ),
                padding: EdgeInsets.fromLTRB(wide ? 28 : 22, wide ? 26 : 22, wide ? 28 : 22, 18),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: border),
                  boxShadow: [
                    BoxShadow(
                      color: scheme.shadow.withValues(alpha: 0.06),
                      blurRadius: 24,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildHeader(),
                    const SizedBox(height: 20),
                    _buildErrorBanner(),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: KeyedSubtree(
                        key: ValueKey(_step),
                        child: switch (_step) {
                          _Step.identity => _buildStepIdentity(),
                          _Step.institutional => _buildStepInstitutional(),
                          _Step.password => _buildStepPassword(),
                        },
                      ),
                    ),
                    const SizedBox(height: 24),
                    _buildNavButtons(),
                    const SizedBox(height: 2),
                    Center(
                      child: TextButton.icon(
                        onPressed: _isSubmitting ? null : _goBack,
                        icon: const Icon(LucideIcons.arrowLeft, size: 16),
                        label: Text(
                          _step == _Step.identity ? 'Já tem conta? Fazer login' : 'Voltar',
                          style: text.labelLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // ── Cabeçalho + barra de progresso ──────────────────────────────────────────

  Widget _buildHeader() {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final stepIdx = _stepIndex(_step);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(AppTheme.radiusInput),
              ),
              child: Icon(LucideIcons.userPlus, color: scheme.onPrimaryContainer, size: 24),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Cadastro de Aluno',
                    style: text.titleLarge?.copyWith(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Solicite seu acesso institucional',
                    style: text.bodyMedium?.copyWith(
                      fontSize: 14,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // Barra segmentada de progresso
        Semantics(
          label: 'Etapa ${stepIdx + 1} de ${_Step.values.length}: ${_stepTitles[stepIdx]}',
          child: Row(
            children: List.generate(_Step.values.length, (i) {
              final active = i <= stepIdx;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: i < _Step.values.length - 1 ? 6 : 0),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    height: 5,
                    decoration: BoxDecoration(
                      color: active
                        ? scheme.primary
                        : (Theme.of(context).brightness == Brightness.dark
                            ? scheme.outline
                            : scheme.outlineVariant),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
        const SizedBox(height: 12),

        // Rótulo da etapa atual
        Row(
          children: [
            Icon(_stepIcons[stepIdx], size: 16, color: scheme.primary),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Passo ${stepIdx + 1} de ${_Step.values.length} — ${_stepTitles[stepIdx]}',
                overflow: TextOverflow.ellipsis,
                style: text.labelLarge?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: scheme.primary,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ── Banner de erro (tokens de erro do tema, não rosa fixo) ──────────────────

  Widget _buildErrorBanner() {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      child: _errorMessage != null
          ? Padding(
              key: ValueKey(_errorMessage),
              padding: const EdgeInsets.only(bottom: 16),
              child: Container(
                decoration: BoxDecoration(
                  color: scheme.error,
                  borderRadius: BorderRadius.circular(AppTheme.radiusInput),
                ),
                clipBehavior: Clip.antiAlias,
                padding: const EdgeInsets.only(left: 4),
                child: Container(
                  color: scheme.errorContainer,
                  padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(LucideIcons.alertCircle, color: scheme.error, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontSize: 14,
                                height: 1.34,
                                fontWeight: FontWeight.w600,
                                color: scheme.onErrorContainer,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          : const SizedBox.shrink(key: ValueKey('no-error')),
    );
  }

  // ── Etapa 1: Nome + Username ─────────────────────────────────────────────────

  Widget _buildStepIdentity() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EduInput(
          controller: _fullNameController,
          label: 'Nome Completo',
          hintText: 'Ex.: Gustavo Silva',
          prefixIcon: LucideIcons.user,
          keyboardType: TextInputType.name,
        ),
        const SizedBox(height: 16),
        EduInput(
          controller: _usernameController,
          label: 'Nome de Usuário',
          hintText: 'Ex.: gustavo.quimica',
          prefixIcon: LucideIcons.atSign,
          keyboardType: TextInputType.text,
        ),
        const SizedBox(height: 8),
        Text(
          'De 3 a 40 caracteres. Comece com uma letra sem acento. Use apenas letras sem acentos, números, ponto (.) ou underline (_). Não use espaços, ç, emojis ou outros símbolos.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  // ── Etapa 2: Matrícula + Email ───────────────────────────────────────────────

  Widget _buildStepInstitutional() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EduInput(
          controller: _institutionalIdController,
          label: 'Matrícula Institucional',
          hintText: 'Ex.: 20242Q001',
          prefixIcon: LucideIcons.badgeCheck,
          keyboardType: TextInputType.text,
        ),
        const SizedBox(height: 16),
        EduInput(
          controller: _emailController,
          label: 'E-mail',
          hintText: 'seu.email@escola.edu.br',
          prefixIcon: LucideIcons.mail,
          keyboardType: TextInputType.emailAddress,
        ),
      ],
    );
  }

  // ── Etapa 3: Senha + Confirmação ─────────────────────────────────────────────

  Widget _buildStepPassword() {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EduInput(
          controller: _passwordController,
          label: 'Senha',
          hintText: 'Mínimo 12 caracteres',
          prefixIcon: LucideIcons.lock,
          obscureText: _obscurePassword,
          suffixIcon: _obscurePassword ? LucideIcons.eyeOff : LucideIcons.eye,
          onSuffixTap: () => setState(() => _obscurePassword = !_obscurePassword),
        ),
        const SizedBox(height: 16),
        EduInput(
          controller: _confirmPasswordController,
          label: 'Confirmar Senha',
          hintText: 'Repita sua senha',
          prefixIcon: LucideIcons.lock,
          obscureText: _obscureConfirmPassword,
          suffixIcon: _obscureConfirmPassword ? LucideIcons.eyeOff : LucideIcons.eye,
          onSuffixTap: () => setState(() => _obscureConfirmPassword = !_obscureConfirmPassword),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Icon(LucideIcons.info, size: 14, color: scheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'A senha deve ter entre 12 e 72 bytes UTF-8.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ── Botão principal ─────────────────────────────────────────────────────────

  Widget _buildNavButtons() {
    final scheme = Theme.of(context).colorScheme;
    final isLast = _step == _Step.password;

    return SizedBox(
      width: double.infinity,
      child: EduButton(
        label: isLast ? 'Solicitar Cadastro' : 'Continuar',
        icon: isLast ? LucideIcons.send : LucideIcons.arrowRight,
        isLoading: _isSubmitting,
        backgroundColor: scheme.primary,
        textColor: scheme.onPrimary,
        onPressed: _isSubmitting ? null : (isLast ? _handleSubmit : _goNext),
      ),
    );
  }

  Widget _buildSuccessView() {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLow;
    final border = isDark ? scheme.outline.withValues(alpha: 0.5) : scheme.outlineVariant;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 640;
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxWidth: 480),
                margin: EdgeInsets.symmetric(
                  horizontal: wide ? 24 : 14,
                  vertical: wide ? 32 : 14,
                ),
                padding: EdgeInsets.fromLTRB(wide ? 28 : 22, 28, wide ? 28 : 22, 24),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: border),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          shape: BoxShape.circle,
                          border: Border.all(color: scheme.primary.withValues(alpha: 0.3), width: 2),
                        ),
                        child: Icon(LucideIcons.clock, color: scheme.onPrimaryContainer, size: 34),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      'Aguardando Aprovação',
                      textAlign: TextAlign.center,
                      style: text.titleLarge?.copyWith(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Sua solicitação de cadastro foi registrada com sucesso!',
                      textAlign: TextAlign.center,
                      style: text.bodyMedium?.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(AppTheme.radiusInput),
                        border: Border.all(color: scheme.outlineVariant),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(LucideIcons.shieldCheck, size: 18, color: scheme.primary),
                              const SizedBox(width: 8),
                              Text(
                                'Homologação de Acesso',
                                style: text.labelLarge?.copyWith(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'O cadastro de novos estudantes é aprovado exclusivamente pelo Developer. Sua solicitação foi recebida e aguarda análise.',
                            style: text.bodySmall?.copyWith(
                              fontSize: 13,
                              height: 1.45,
                              color: scheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Nenhum login automático foi efetuado e suas credenciais não foram salvas neste dispositivo. Assim que a aprovação for confirmada, você poderá acessar utilizando seu usuário e senha.',
                            style: text.bodySmall?.copyWith(
                              fontSize: 12,
                              height: 1.4,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    EduButton(
                      label: 'Voltar para o Login',
                      icon: LucideIcons.logIn,
                      backgroundColor: scheme.primary,
                      textColor: scheme.onPrimary,
                      onPressed: _handleBackToLogin,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
