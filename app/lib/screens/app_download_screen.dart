import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/app_version.dart';
import '../theme/app_colors.dart';

/// Tela completa de download do aplicativo oficial EduConnect.
class AppDownloadScreen extends StatelessWidget {
  final AppVersionInfo? initialManifest;
  final http.Client? client;

  const AppDownloadScreen({
    super.key,
    this.initialManifest,
    this.client,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Baixar Aplicativo',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: AppDownloadView(
          initialManifest: initialManifest,
          client: client,
        ),
      ),
    );
  }
}

/// Conteúdo interativo da aba/seção de download da versão mais recente do EduConnect.
class AppDownloadView extends StatefulWidget {
  final VoidCallback? onBackToProfile;
  final AppVersionInfo? initialManifest;
  final http.Client? client;

  const AppDownloadView({
    super.key,
    this.onBackToProfile,
    this.initialManifest,
    this.client,
  });

  @override
  State<AppDownloadView> createState() => _AppDownloadViewState();
}

class _AppDownloadViewState extends State<AppDownloadView> {
  bool _checking = false;
  AppVersionInfo? _manifest;

  @override
  void initState() {
    super.initState();
    _manifest = widget.initialManifest;
    if (_manifest == null) {
      _checkRemoteManifestSilently();
    }
  }

  Future<void> _checkRemoteManifestSilently() async {
    setState(() => _checking = true);
    try {
      final info = await AppUpdateService.fetchLatestManifest(
        client: widget.client,
      );
      if (mounted) {
        setState(() {
          _manifest = info;
          _checking = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _checking = false);
      }
    }
  }

  Future<void> _checkUpdateManual() async {
    setState(() {
      _checking = true;
    });
    final scaffold = ScaffoldMessenger.of(context);
    try {
      final info = await AppUpdateService.fetchLatestManifest(
        client: widget.client,
      );
      if (!mounted) return;
      setState(() {
        _manifest = info;
        _checking = false;
      });
      if (info != null) {
        if (AppVersion.compare(info.version, AppVersion.current) > 0) {
          scaffold.showSnackBar(
            SnackBar(
              content: Text('Nova versão encontrada: v${info.version}!'),
              backgroundColor: AppColors.purple,
            ),
          );
        } else {
          scaffold.showSnackBar(
            const SnackBar(
              content: Text('Manifesto oficial validado com sucesso.'),
              duration: Duration(seconds: 2),
            ),
          );
        }
      } else {
        scaffold.showSnackBar(
          const SnackBar(
            content: Text(
              'Manifesto remoto indisponível no momento (modo offline ou servidor em manutenção).',
            ),
            duration: Duration(seconds: 3),
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _checking = false;
      });
      scaffold.showSnackBar(
        const SnackBar(
          content: Text('Não foi possível verificar no momento (modo offline).'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _openDownloadUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null && uri.scheme == 'https' && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível abrir o link de download.'),
          ),
        );
      }
    }
  }

  void _copyToClipboard(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copiado para a área de transferência!'),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;

    final versionToDownload = _manifest?.version ?? AppVersion.current;
    final apkFileName = _manifest?.apkFileName ?? AppVersion.apkFileName;
    final sizeText = _manifest?.sizeMb != null
        ? '${_manifest!.sizeMb!.toStringAsFixed(1)} MB'
        : 'Indisponível offline (requer verificação online)';
    final downloadUrl = _manifest?.downloadUrl.isNotEmpty == true
        ? _manifest!.downloadUrl
        : AppVersion.downloadUrl;
    final sha256 = _manifest?.sha256;
    final releaseDate = _manifest?.releaseDate.isNotEmpty == true
        ? _manifest!.releaseDate
        : AppVersion.releaseDate;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        // Hero Card de Download
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                scheme.primary.withValues(alpha: 0.15),
                scheme.surfaceContainerHighest.withValues(alpha: 0.7),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: scheme.primary.withValues(alpha: 0.35),
              width: 1.5,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: scheme.primary.withValues(alpha: 0.3),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Icon(
                        LucideIcons.download,
                        color: scheme.onPrimary,
                        size: 26,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'EduConnect Android',
                              style: text.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: scheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Wrap(
                          spacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: scheme.primaryContainer,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'v$versionToDownload',
                                style: text.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: scheme.onPrimaryContainer,
                                ),
                              ),
                            ),
                            if (_manifest?.sizeMb != null)
                              Text(
                                '• ${_manifest!.sizeMb!.toStringAsFixed(1)} MB',
                                style: text.labelSmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'Instale a versão móvel para Android. Acesso rápido offline, '
                'grade de aulas, avisos com fixação no topo e visualizador de documentos integrado.',
                style: text.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 20),
              // Botão Principal de Download
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => _openDownloadUrl(downloadUrl),
                  icon: const Icon(LucideIcons.download, size: 20),
                  label: Text(
                    'Baixar APK Oficial (v$versionToDownload)',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Lançamento: $releaseDate',
                    style: text.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _checking ? null : _checkUpdateManual,
                    icon: _checking
                        ? const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(LucideIcons.refreshCw, size: 14),
                    label: Text(
                      _checking ? 'Verificando...' : 'Verificar Atualização',
                      style: text.labelSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 20),

        // Card de Integridade e Autenticidade Técnica (SHA-256)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.3),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.shieldCheck, color: scheme.tertiary, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    'Autenticidade & Integridade do Binário',
                    style: text.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _InfoRow(
                label: 'Arquivo',
                value: apkFileName,
                icon: LucideIcons.fileArchive,
              ),
              const SizedBox(height: 8),
              const _InfoRow(
                label: 'Assinatura',
                value: AppVersion.signature,
                icon: LucideIcons.badgeCheck,
              ),
              const SizedBox(height: 8),
              _InfoRow(
                label: 'Tamanho',
                value: sizeText,
                icon: LucideIcons.hardDrive,
              ),
              const SizedBox(height: 12),
              Text(
                'Hash SHA-256 Oficial:',
                style: text.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.4),
                  ),
                ),
                child: sha256 != null && sha256.isNotEmpty
                    ? Row(
                        children: [
                          Expanded(
                            child: Text(
                              sha256,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                                letterSpacing: 0.3,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Copiar Hash SHA-256',
                            icon: const Icon(LucideIcons.copy, size: 16),
                            onPressed: () =>
                                _copyToClipboard(sha256, 'Hash SHA-256'),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          Icon(
                            LucideIcons.info,
                            size: 16,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Indisponível offline — conecte-se para autenticar o hash oficial.',
                              style: text.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 20),

        // Guia Prático de Instalação (4 passos)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.3),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.smartphone, color: scheme.secondary, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    'Instalação no Celular (Passo a Passo)',
                    style: text.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const _StepItem(
                step: '1',
                title: 'Baixe o arquivo APK',
                description: 'Toque no botão de download acima. O download iniciará no navegador.',
              ),
              const SizedBox(height: 12),
              const _StepItem(
                step: '2',
                title: 'Autorize a instalação',
                description: 'Se o Android alertar "Instalar apps desconhecidos", acesse as Configurações '
                    'e ative "Permitir desta fonte" para o seu navegador ou gerenciador de arquivos.',
              ),
              const SizedBox(height: 12),
              const _StepItem(
                step: '3',
                title: 'Atenção com versões debug/anteriores',
                description: 'Se você já tiver instalado um APK debug anterior de desenvolvedor, desinstale-o '
                    'antes de instalar a versão release oficial (evita erro de conflito de assinatura).',
                isWarning: true,
              ),
              const SizedBox(height: 12),
              const _StepItem(
                step: '4',
                title: 'Abra e acesse sua turma',
                description: 'Abra o EduConnect instalado e entre com sua Matrícula, Username ou E-mail canônico.',
              ),
            ],
          ),
        ),

        const SizedBox(height: 20),

        // Destaques da Versão (Changelog)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.3),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(LucideIcons.sparkles, color: Color(0xFFFFB74D), size: 20),
                  const SizedBox(width: 8),
                  Text(
                    'Novidades desta Versão (v$versionToDownload)',
                    style: text.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (final item in (_manifest?.changelog.isNotEmpty == true
                  ? _manifest!.changelog
                  : AppVersion.currentReleaseNotes))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        margin: const EdgeInsets.only(top: 5),
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          item,
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;

  const _InfoRow({
    required this.label,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;

    return Row(
      children: [
        Icon(icon, size: 16, color: scheme.onSurfaceVariant),
        const SizedBox(width: 8),
        Text(
          '$label: ',
          style: text.labelSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: scheme.onSurfaceVariant,
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: text.labelSmall?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _StepItem extends StatelessWidget {
  final String step;
  final String title;
  final String description;
  final bool isWarning;

  const _StepItem({
    required this.step,
    required this.title,
    required this.description,
    this.isWarning = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;

    final stepColor = isWarning ? scheme.error : scheme.primary;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: stepColor.withValues(alpha: 0.15),
            shape: BoxShape.circle,
            border: Border.all(color: stepColor.withValues(alpha: 0.4)),
          ),
          child: Center(
            child: Text(
              step,
              style: text.labelSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: stepColor,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: text.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: isWarning ? scheme.error : scheme.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                description,
                style: text.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
