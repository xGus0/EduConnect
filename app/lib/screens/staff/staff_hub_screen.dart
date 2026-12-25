import 'package:flutter/material.dart';
import '../../services/staff_portal.dart';
import '../../theme/app_colors.dart';

class StaffHubScreen extends StatefulWidget {
  final StaffPortalService? service;

  const StaffHubScreen({super.key, this.service});

  @override
  State<StaffHubScreen> createState() => _StaffHubScreenState();
}

class _StaffHubScreenState extends State<StaffHubScreen> {
  late final StaffPortalService _service;
  bool _isLoading = true;
  Object? _error;
  StaffOverview? _overview;

  // Form controllers that preserve content on error
  final _suggestionTitleController = TextEditingController();
  final _suggestionDescController = TextEditingController();
  final _inviteTesterController = TextEditingController();
  final _retryOutboxController = TextEditingController();

  // Beta checklist state map (betaId -> checklist)
  final Map<String, BetaChecklist> _checklists = {};

  // Form busy states
  bool _isActionBusy = false;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? StaffPortalService();
    _loadOverview();
  }

  @override
  void dispose() {
    _suggestionTitleController.dispose();
    _suggestionDescController.dispose();
    _inviteTesterController.dispose();
    _retryOutboxController.dispose();
    super.dispose();
  }

  Future<void> _loadOverview() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final overview = await _service.loadOverview();
      if (!mounted) return;
      setState(() {
        _overview = overview;
        _isLoading = false;
        _error = null;
        // Initialize checklists for betas in testing
        for (final beta in overview.betas) {
          if (beta.status == 'testing' && !_checklists.containsKey(beta.id)) {
            _checklists[beta.id] = const BetaChecklist(
              launch: false,
              login: false,
              calendar: false,
            );
          }
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _isLoading = false;
        _overview = null;
      });
    }
  }

  void _handleMutationResult(StaffMutationResult result, String successMsg) {
    if (result.reloadFailed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Ação confirmada, mas a atualização falhou: ${result.reloadError}. Puxe para atualizar.',
          ),
          backgroundColor: AppColors.warning,
        ),
      );
    } else {
      if (result.overview != null) {
        setState(() {
          _overview = result.overview;
        });
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(successMsg),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  Future<void> _reviewRegistration(StaffRegistration reg, bool approve) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(approve ? 'Confirmar aprovação' : 'Confirmar rejeição'),
        content: Text(
          approve
              ? 'Deseja aprovar o cadastro de ${reg.fullName} e criar a conta de estudante?'
              : 'Tem certeza que deseja rejeitar o cadastro de ${reg.fullName}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: approve ? AppColors.purple : AppColors.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isActionBusy = true);
    try {
      final res = await _service.reviewRegistration(
        registrationId: reg.id,
        approve: approve,
      );
      if (!mounted) return;
      _handleMutationResult(
        res,
        approve ? 'Cadastro aprovado com sucesso!' : 'Cadastro rejeitado.',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: AppColors.danger,
        ),
      );
    } finally {
      if (mounted) setState(() => _isActionBusy = false);
    }
  }

  Future<void> _createBetaDialog() async {
    final versionController = TextEditingController();
    final changelogController = TextEditingController();
    bool isSubmitting = false;
    String? dialogError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {

          return AlertDialog(
            title: const Text('Nova Versão Beta'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Cadastra metadados de versão beta para testes. Não realiza upload de arquivo APK.',
                    style: TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
                  const SizedBox(height: 12),
                  if (dialogError != null) ...[
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.dangerContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        dialogError!,
                        style: const TextStyle(color: AppColors.danger, fontSize: 13),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  TextField(
                    controller: versionController,
                    decoration: const InputDecoration(
                      labelText: 'Versão (ex: v1.4.0-beta.1)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: changelogController,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Notas da versão / Changelog',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSubmitting ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Cancelar'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.purple,
                  foregroundColor: Colors.white,
                ),
                onPressed: isSubmitting
                    ? null
                    : () async {
                        final v = versionController.text.trim();
                        final c = changelogController.text.trim();
                        if (v.isEmpty) {
                          setDialogState(() {
                            dialogError = 'Informe o número da versão.';
                          });
                          return;
                        }
                        setDialogState(() {
                          isSubmitting = true;
                          dialogError = null;
                        });
                        try {
                          final res = await _service.createBeta(version: v, changelog: c);
                          if (!ctx.mounted) return;
                          Navigator.of(ctx).pop();
                          _handleMutationResult(res, 'Versão beta criada!');
                        } catch (err) {
                          setDialogState(() {
                            isSubmitting = false;
                            dialogError = err.toString();
                          });
                        }
                      },
                child: isSubmitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Salvar Versão'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _setBetaStatus(StaffBeta beta, String newStatus) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmar transição de status'),
        content: Text(
          'Deseja alterar o status da versão ${beta.version} para "$newStatus"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.purple,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isActionBusy = true);
    try {
      final res = await _service.setBetaStatus(betaId: beta.id, status: newStatus);
      if (!mounted) return;
      _handleMutationResult(res, 'Status da versão atualizado para $newStatus.');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: AppColors.danger,
        ),
      );
    } finally {
      if (mounted) setState(() => _isActionBusy = false);
    }
  }

  Future<void> _submitVerification(StaffBeta beta) async {
    final current = _checklists[beta.id] ??
        const BetaChecklist(launch: false, login: false, calendar: false);

    setState(() => _isActionBusy = true);
    try {
      final res = await _service.verifyBeta(
        betaId: beta.id,
        checklist: current,
      );
      if (!mounted) return;
      _handleMutationResult(res, 'Verificação registrada com sucesso!');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: AppColors.danger,
        ),
      );
    } finally {
      if (mounted) setState(() => _isActionBusy = false);
    }
  }

  Future<void> _submitSuggestion() async {
    final title = _suggestionTitleController.text.trim();
    final desc = _suggestionDescController.text.trim();

    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Informe o título da sugestão.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    setState(() => _isActionBusy = true);
    try {
      final res = await _service.suggest(title: title, description: desc);
      if (!mounted) return;
      _suggestionTitleController.clear();
      _suggestionDescController.clear();
      _handleMutationResult(res, 'Sugestão enviada com sucesso!');
    } catch (e) {
      if (!mounted) return;
      // Preserve form values on error
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: AppColors.danger,
        ),
      );
    } finally {
      if (mounted) setState(() => _isActionBusy = false);
    }
  }

  Future<void> _submitInviteTester() async {
    final accountId = _inviteTesterController.text.trim();
    if (accountId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Informe o identificador da conta do tester.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    if (accountId.startsWith('@')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Informe o identificador sem o prefixo "@" (ex: usuario, 267341..., UUID).',
          ),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    setState(() => _isActionBusy = true);
    try {
      final res = await _service.inviteTester(accountId: accountId);
      if (!mounted) return;
      _inviteTesterController.clear();
      _handleMutationResult(res, 'Tester convidado com sucesso!');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: AppColors.danger,
        ),
      );
    } finally {
      if (mounted) setState(() => _isActionBusy = false);
    }
  }

  Future<void> _submitRetryOutbox() async {
    final outboxId = _retryOutboxController.text.trim();
    if (outboxId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Informe o UUID do e-mail no outbox.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    setState(() => _isActionBusy = true);
    try {
      final res = await _service.retryOutbox(outboxId: outboxId);
      if (!mounted) return;
      _retryOutboxController.clear();
      _handleMutationResult(res, 'Reenvio de e-mail processado!');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: AppColors.danger,
        ),
      );
    } finally {
      if (mounted) setState(() => _isActionBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgApp,
      appBar: AppBar(
        title: const Text('Central da Equipe'),
        backgroundColor: AppColors.navy,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Atualizar',
            icon: const Icon(Icons.refresh),
            onPressed: _isLoading || _isActionBusy ? null : _loadOverview,
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.purple),
      );
    }

    if (_error != null) {
      final err = _error;
      final isForbidden = err is StaffPortalException && err.isForbidden;
      final isOffline = err is StaffPortalException && err.isOffline;
      final isMalformed = err is StaffPortalException && err.isMalformed;

      if (isForbidden) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline, size: 64, color: AppColors.danger),
                const SizedBox(height: 16),
                Text(
                  err.toString(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text,
                  ),
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.navy,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('Voltar'),
                ),
              ],
            ),
          ),
        );
      }

      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isOffline ? Icons.wifi_off_outlined : Icons.error_outline,
                size: 64,
                color: isMalformed ? AppColors.warning : AppColors.muted,
              ),
              const SizedBox(height: 16),
              const Text('Central da Equipe indisponível',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              const Text('Não foi possível consultar os dados da equipe. Isso não significa que não existam registros.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                err.toString(),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.purple,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.refresh),
                label: const Text('Tentar novamente'),
                onPressed: _loadOverview,
              ),
            ],
          ),
        ),
      );
    }

    final overview = _overview;
    if (overview == null) {
      return const Center(child: Text('Nenhum dado disponível.'));
    }

    return RefreshIndicator(
      color: AppColors.purple,
      onRefresh: _loadOverview,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildRolesHeader(overview),
            const SizedBox(height: 16),
            if (overview.capabilities.canReviewRegistrations) ...[
              _buildRegistrationsSection(overview),
              const SizedBox(height: 16),
            ],
            _buildBetasSection(overview),
            const SizedBox(height: 16),
            _buildSuggestionsSection(overview),
            if (overview.capabilities.canInviteTesters) ...[
              const SizedBox(height: 16),
              _buildInviteTesterSection(),
            ],
            if (overview.isDeveloper) ...[
              const SizedBox(height: 16),
              _buildRetryOutboxSection(),
            ],
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  Widget _buildRolesHeader(StaffOverview overview) {
    return Card(
      color: Colors.white,
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.security, color: AppColors.navy, size: 24),
                const SizedBox(width: 8),
                const Text(
                  'Staff Hub',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppColors.navy,
                  ),
                ),
                const Spacer(),
                if (_isActionBusy)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.purple),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: overview.roles.map((role) {
                final label = _formatRoleName(role);
                return Chip(
                  label: Text(label),
                  backgroundColor: AppColors.purpleLight,
                  labelStyle: const TextStyle(
                    color: AppColors.onPurpleLight,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                  visualDensity: VisualDensity.compact,
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  String _formatRoleName(String role) {
    switch (role.toLowerCase()) {
      case 'developer':
        return 'Desenvolvedor';
      case 'programmer':
        return 'Programador';
      case 'tester':
        return 'Tester';
      case 'lider':
        return 'Líder';
      case 'vice_lider':
        return 'Vice-Líder';
      case 'comissao':
        return 'Comissão';
      case 'aluno':
        return 'Aluno';
      default:
        return role;
    }
  }

  Widget _buildRegistrationsSection(StaffOverview overview) {
    final regs = overview.registrations;
    return Card(
      color: Colors.white,
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.person_add_outlined, color: AppColors.purpleStrong),
                const SizedBox(width: 8),
                Text(
                  'Cadastros Pendentes (${regs.length})',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppColors.navy,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (regs.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8.0),
                child: Text(
                  'Nenhum cadastro pendente.',
                  style: TextStyle(color: AppColors.muted),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: regs.length,
                separatorBuilder: (_, __) => const Divider(height: 24),
                itemBuilder: (ctx, i) {
                  final reg = regs[i];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        reg.fullName,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppColors.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '@${reg.username} • ${reg.email}',
                        style: const TextStyle(fontSize: 13, color: AppColors.muted),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.danger,
                              side: const BorderSide(color: AppColors.danger),
                            ),
                            onPressed: _isActionBusy
                                ? null
                                : () => _reviewRegistration(reg, false),
                            child: const Text('Rejeitar'),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.purple,
                              foregroundColor: Colors.white,
                            ),
                            onPressed: _isActionBusy
                                ? null
                                : () => _reviewRegistration(reg, true),
                            child: const Text('Aprovar'),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBetasSection(StaffOverview overview) {
    final betas = overview.betas;
    final canManage = overview.capabilities.canManageBetas;
    final canVerify = overview.isDeveloper || overview.isProgrammer || overview.isTester;

    return Card(
      color: Colors.white,
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.extension_outlined, color: AppColors.purpleStrong),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Versões Beta',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppColors.navy,
                    ),
                  ),
                ),
                if (canManage)
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.purple,
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Nova Versão Beta'),
                    onPressed: _isActionBusy ? null : _createBetaDialog,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.surfaceContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                'Metadados de versões beta (não realiza upload de arquivos APK).',
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ),
            const SizedBox(height: 12),
            if (betas.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8.0),
                child: Text(
                  'Nenhuma versão beta registrada.',
                  style: TextStyle(color: AppColors.muted),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: betas.length,
                separatorBuilder: (_, __) => const Divider(height: 24),
                itemBuilder: (ctx, i) {
                  final beta = betas[i];
                  final isTesting = beta.status == 'testing';

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            beta.version,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: AppColors.text,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _buildStatusBadge(beta.status),
                        ],
                      ),
                      if (beta.changelog.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          beta.changelog,
                          style: const TextStyle(fontSize: 13, color: AppColors.text),
                        ),
                      ],
                      if (canManage && beta.status != 'archived') ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (beta.status == 'draft')
                              TextButton.icon(
                                icon: const Icon(Icons.play_arrow, size: 16),
                                label: const Text('Iniciar Testes'),
                                onPressed: _isActionBusy
                                    ? null
                                    : () => _setBetaStatus(beta, 'testing'),
                              ),
                            if (beta.status == 'testing')
                              TextButton.icon(
                                icon: const Icon(Icons.publish, size: 16),
                                label: const Text('Lançar Versão'),
                                onPressed: _isActionBusy
                                    ? null
                                    : () => _setBetaStatus(beta, 'released'),
                              ),
                            TextButton.icon(
                              style: TextButton.styleFrom(foregroundColor: AppColors.muted),
                              icon: const Icon(Icons.archive_outlined, size: 16),
                              label: const Text('Arquivar'),
                              onPressed: _isActionBusy
                                  ? null
                                  : () => _setBetaStatus(beta, 'archived'),
                            ),
                          ],
                        ),
                      ],
                      // Tester verification checklist for testing beta
                      if (canVerify && isTesting) ...[
                        const SizedBox(height: 10),
                        _buildVerificationCard(beta),
                      ],
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusBadge(String status) {
    Color bg;
    Color fg;
    String label;

    switch (status) {
      case 'draft':
        bg = AppColors.surfaceContainer;
        fg = AppColors.muted;
        label = 'Rascunho';
        break;
      case 'testing':
        bg = AppColors.cyanLight;
        fg = AppColors.onCyanLight;
        label = 'Em Teste';
        break;
      case 'released':
        bg = AppColors.mintLight;
        fg = AppColors.onMintLight;
        label = 'Lançada';
        break;
      case 'archived':
        bg = AppColors.coralLight;
        fg = AppColors.onCoralLight;
        label = 'Arquivada';
        break;
      default:
        bg = AppColors.surfaceContainer;
        fg = AppColors.text;
        label = status;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _buildVerificationCard(StaffBeta beta) {
    final current = _checklists[beta.id] ??
        const BetaChecklist(launch: false, login: false, calendar: false);

    return Material(
      color: AppColors.surfaceLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.divider),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Nova verificação (Checklist):',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'O checklist local não reflete o histórico salvo no servidor. Marque os itens e envie uma nova verificação para esta versão.',
              style: TextStyle(fontSize: 11, color: AppColors.muted),
            ),
            const SizedBox(height: 4),
            CheckboxListTile(
              key: const Key('check_launch'),
              dense: true,
              title: const Text('Execução do App (Launch)', style: TextStyle(fontSize: 13)),
              value: (_checklists[beta.id] ?? current).launch,
              onChanged: (val) {
                final latest = _checklists[beta.id] ?? current;
                setState(() {
                  _checklists[beta.id] = BetaChecklist(
                    launch: val ?? false,
                    login: latest.login,
                    calendar: latest.calendar,
                  );
                });
              },
            ),
            CheckboxListTile(
              key: const Key('check_login'),
              dense: true,
              title: const Text('Autenticação (Login)', style: TextStyle(fontSize: 13)),
              value: (_checklists[beta.id] ?? current).login,
              onChanged: (val) {
                final latest = _checklists[beta.id] ?? current;
                setState(() {
                  _checklists[beta.id] = BetaChecklist(
                    launch: latest.launch,
                    login: val ?? false,
                    calendar: latest.calendar,
                  );
                });
              },
            ),
            CheckboxListTile(
              key: const Key('check_calendar'),
              dense: true,
              title: const Text('Calendário e Aulas (Calendar)', style: TextStyle(fontSize: 13)),
              value: (_checklists[beta.id] ?? current).calendar,
              onChanged: (val) {
                final latest = _checklists[beta.id] ?? current;
                setState(() {
                  _checklists[beta.id] = BetaChecklist(
                    launch: latest.launch,
                    login: latest.login,
                    calendar: val ?? false,
                  );
                });
              },
            ),
            Align(
              alignment: Alignment.centerRight,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.purple,
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.check_circle_outline, size: 16),
                label: const Text('Registrar Verificação'),
                onPressed: _isActionBusy ? null : () => _submitVerification(beta),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSuggestionsSection(StaffOverview overview) {
    final sugs = overview.suggestions;

    return Card(
      color: Colors.white,
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.lightbulb_outline, color: AppColors.purpleStrong),
                SizedBox(width: 8),
                Text(
                  'Sugestões da Equipe',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppColors.navy,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('suggestion_title_input'),
              controller: _suggestionTitleController,
              decoration: const InputDecoration(
                labelText: 'Título da sugestão',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('suggestion_desc_input'),
              controller: _suggestionDescController,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Descrição detalhada',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: ElevatedButton.icon(
                key: const Key('suggestion_submit_button'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.purple,
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.send, size: 16),
                label: const Text('Enviar Sugestão'),
                onPressed: _isActionBusy ? null : _submitSuggestion,
              ),
            ),
            if (sugs.isNotEmpty) ...[
              const Divider(height: 24),
              const Text(
                'Sugestões Recentes:',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.navy),
              ),
              const SizedBox(height: 8),
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: sugs.length,
                separatorBuilder: (_, __) => const Divider(height: 16),
                itemBuilder: (ctx, i) {
                  final sug = sugs[i];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              sug.title,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.text,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.purpleLight,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              sug.status,
                              style: const TextStyle(
                                fontSize: 10,
                                color: AppColors.onPurpleLight,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        sug.description,
                        style: const TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildInviteTesterSection() {
    return Card(
      color: Colors.white,
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.person_add_alt_1, color: AppColors.purpleStrong),
                SizedBox(width: 8),
                Text(
                  'Convidar Tester',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppColors.navy,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Concede permissão de tester a uma conta existente.',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('invite_tester_input'),
              controller: _inviteTesterController,
              decoration: const InputDecoration(
                labelText: 'Identificador ou ID da conta (ex: usuario, 267341..., UUID)',
                helperText: 'Username (sem @), matrícula ou UUID da conta.',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: ElevatedButton.icon(
                key: const Key('invite_tester_button'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.purple,
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.send, size: 16),
                label: const Text('Convidar Tester'),
                onPressed: _isActionBusy ? null : _submitInviteTester,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRetryOutboxSection() {
    return Card(
      color: Colors.white,
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.mark_email_unread_outlined, color: AppColors.purpleStrong),
                SizedBox(width: 8),
                Text(
                  'Reenvio Técnico de Notificação (Outbox)',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppColors.navy,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Ferramenta exclusiva de desenvolvimento para reenvio pontual de notificação por ID (UUID). Não há listagem de fila no app; registros pendentes exigem intervenção técnica ou script de flush.',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('retry_outbox_input'),
              controller: _retryOutboxController,
              decoration: const InputDecoration(
                labelText: 'UUID do registro no outbox',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: ElevatedButton.icon(
                key: const Key('retry_outbox_button'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.navy,
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.replay, size: 16),
                label: const Text('Reenviar por ID'),
                onPressed: _isActionBusy ? null : _submitRetryOutbox,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
