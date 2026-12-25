import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_notifications.dart';

class AppVersionInfo {
  final String version;
  final int buildNumber;
  final String releaseDate;
  final String apkFileName;
  final String downloadUrl;
  final List<String> changelog;
  final bool forceUpdate;
  final int? sizeBytes;
  final double? sizeMb;
  final String? sha256;

  /// Build mínimo aceito pelo serviço. Instalações abaixo dele são bloqueadas
  /// com atualização obrigatória (é assim que versões antigas saem de uso).
  final int minSupportedBuild;

  const AppVersionInfo({
    required this.version,
    required this.buildNumber,
    required this.releaseDate,
    required this.apkFileName,
    required this.downloadUrl,
    required this.changelog,
    this.forceUpdate = false,
    this.sizeBytes,
    this.sizeMb,
    this.sha256,
    this.minSupportedBuild = 0,
  });

  /// `true` quando a build instalada está abaixo do mínimo suportado.
  bool get blocksInstalledBuild =>
      minSupportedBuild > 0 && AppVersion.buildNumber < minSupportedBuild;

  AppVersionInfo copyWith({bool? forceUpdate}) => AppVersionInfo(
        version: version,
        buildNumber: buildNumber,
        releaseDate: releaseDate,
        apkFileName: apkFileName,
        downloadUrl: downloadUrl,
        changelog: changelog,
        forceUpdate: forceUpdate ?? this.forceUpdate,
        sizeBytes: sizeBytes,
        sizeMb: sizeMb,
        sha256: sha256,
        minSupportedBuild: minSupportedBuild,
      );

  /// Lista de hosts autorizados para distribuição segura de binários APK.
  static const List<String> allowedDownloadHosts = [
    'educonnect.gusdev.online',
    'github.com',
    'objects.githubusercontent.com',
  ];

  /// Validação estrita do manifesto remoto recebido.
  /// Evita esquemas inseguros (HTTP, javascript:), hosts não autorizados,
  /// travessia de diretório e hashes malformados.
  bool get isValid {
    try {
      AppVersion._parse(version);
    } on FormatException {
      return false;
    }

    // Número de build deve ser positivo
    if (buildNumber <= 0) return false;

    // Nome de arquivo APK seguro (sem travessia de diretório)
    if (apkFileName.isEmpty ||
        !apkFileName.endsWith('.apk') ||
        apkFileName.contains('/') ||
        apkFileName.contains('\\') ||
        apkFileName.contains('..')) {
      return false;
    }

    // Do not normalize malformed manifest identifiers into trusted values.
    if (downloadUrl != downloadUrl.trim()) return false;
    final uri = Uri.tryParse(downloadUrl);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.hasPort && uri.port != 443)) {
      return false;
    }
    final host = uri.host.toLowerCase();
    if (!allowedDownloadHosts.contains(host)) return false;
    // GitHub is a multi-tenant origin: only our dedicated canonical or legacy release paths are trusted.
    if (host == 'github.com') {
      final canonicalPath =
          '/xGus0/EduConnect/releases/download/v$version/$apkFileName';
      final legacyPath =
          '/xGus0/educonnect-releases/releases/download/v$version/$apkFileName';
      if (uri.path != canonicalPath && uri.path != legacyPath) {
        return false;
      }
    }
    if (host == 'educonnect.gusdev.online' &&
        uri.path != '/releases/$apkFileName') {
      return false;
    }
    if (apkFileName != 'educonnect-$version.apk') return false;

    // A manifest without a digest cannot claim verified release integrity.
    final shaPattern = RegExp(r'^[a-fA-F0-9]{64}$');
    if (sha256 == null || !shaPattern.hasMatch(sha256!)) return false;

    // Validação de tamanho se presente
    if (sizeBytes != null && sizeBytes! <= 0) return false;
    if (sizeMb != null && sizeMb! <= 0) return false;

    return true;
  }

  factory AppVersionInfo.fromJson(Map<String, dynamic> json) {
    return AppVersionInfo(
      version: (json['version'] ?? '1.0.0').toString(),
      buildNumber: (json['build_number'] as num?)?.toInt() ?? 1,
      releaseDate: (json['release_date'] ?? '').toString(),
      apkFileName: (json['apk_file_name'] ?? 'educonnect.apk').toString(),
      downloadUrl: (json['download_url'] ?? '').toString(),
      changelog: (json['changelog'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      forceUpdate: json['force_update'] == true,
      sizeBytes: (json['size_bytes'] as num?)?.toInt(),
      sizeMb: (json['size_mb'] as num?)?.toDouble(),
      sha256: json['sha256']?.toString(),
      minSupportedBuild: (json['min_supported_build'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'version': version,
        'build_number': buildNumber,
        'release_date': releaseDate,
        'apk_file_name': apkFileName,
        'download_url': downloadUrl,
        'changelog': changelog,
        'force_update': forceUpdate,
        'min_supported_build': minSupportedBuild,
        if (sizeBytes != null) 'size_bytes': sizeBytes,
        if (sizeMb != null) 'size_mb': sizeMb,
        if (sha256 != null) 'sha256': sha256,
      };
}

class AppVersion {
  static const String current = '1.8.3';
  static const String technicalVersion = '1.8.3';
  static const int buildNumber = 23;
  static const String appName = 'EduConnect';
  static const String developer = 'Gustavo Henderson';
  static const String website = 'educonnect.gusdev.online';
  static const String signature = 'Gusdev Apps • educonnect.gusdev.online';
  static const String releaseDate = '20/11/2026';
  static const String apkFileName = 'educonnect-1.8.3.apk';

  /// Hash estático do próprio binário foi removido para evitar auto-referência
  /// impossível e metadados falsos no código-fonte. O hash SHA-256 autêntico
  /// é publicado exclusivamente no manifesto remoto após compilação.
  @Deprecated('Use manifesto remoto autenticado via AppVersionInfo')
  static const String? sha256 = null;

  /// Tamanho estático foi descontinuado do binário para evitar falsos metadados.
  /// O tamanho exato do arquivo compilado deve ser lido via manifesto remoto.
  @Deprecated('Use manifesto remoto autenticado via AppVersionInfo')
  static const double? sizeMb = null;

  /// URL padrão apontando para o repositório público exclusivo de releases.
  static const String downloadUrl =
      'https://github.com/xGus0/EduConnect/releases/download/v1.8.3/educonnect-1.8.3.apk';

  static const List<String> currentReleaseNotes = [
    'Perfil com nome completo mais legível e exportação PDF sem falso sucesso ao cancelar',
    'HolMium ignora mensagens vazias antes do aviso de privacidade',
    'Fluxo de recuperação de senha em etapas; depende de ativação do backend e envio de e-mail no servidor',
    'Retorno da redefinição reinicia a solicitação sem reutilizar código já consumido',
    'Correções de contraste dos rascunhos no tema escuro e estabilidade do editor da Agenda',
    'Melhoria de texto envia a disciplina selecionada para autorização do professor',
    'Agenda com título livre e detalhes opcionais, sem seletor obrigatório de tipo',
    'HolMium e sugestões de texto dependem da disponibilidade e autorização do servidor; esta publicação não ativa IA remota',
  ];

  static const List<String> _release18Notes = [
    'Agenda com título livre e detalhes opcionais, sem seletor obrigatório de tipo',
    'HolMium: chat com cartões de conteúdos e lista horizontal para múltiplos resultados',
    'Melhoria de texto com prévia para aceitar ou descartar a sugestão',
    'IA opcional, sujeita à disponibilidade e autorização do servidor; esta build não ativa serviços remotos',
  ];

  static const List<String> _release179Notes = [
    'Cadastro de aluno agora é só por solicitação + aprovação: o atalho "Adicionar Aluno" saiu do app',
    'Developer mantém acesso total: aprovar e recusar cadastros, frequência com "Todos Presentes", comentários e turmas',
    'Acesso restrito reorganizado em 3 abas: Visão geral, Frequência e Turmas',
    'Instalação mantida: APK assinado em v1 + v2 + v3',
  ];

  static const List<String> _release178Notes = [
    'Cadastro funcionando: a solicitação é registrada e fica pendente de aprovação do Developer',
    'Tela de cadastro com cores do tema em claro e escuro (sem bloco rosa estourado no escuro)',
    'Mensagens de erro legíveis: faixa de acento, ícone e texto com contraste adequado',
    'Layout do cadastro compacto: cartão centralizado, sem vão entre o último campo e o botão',
    'Instalação mantida: APK assinado em v1 + v2 + v3',
  ];

  static const List<String> _release177Notes = [
    'Instalação corrigida: APK assinado nos esquemas v1 + v2 + v3, aceito por Android 7 ao 16',
    'Build de distribuição verificado byte a byte (SHA-256 publicado no manifesto)',
    'Atualização obrigatória a partir da 1.7.6: builds antigas ficam abaixo do mínimo suportado',
    'Agenda do dia junta aulas geminadas da mesma disciplina em um bloco só',
    'Material da disciplina com menu único: baixar, renomear, substituir, mover e remover',
    'Frequência mais compacta: contexto em chips, resumo em uma linha e cartões densos por aluno',
    'Ícones na família Lucide e modo claro com paleta lilás consistente',
  ];

  static const List<String> _release176Notes = [
    'Material da disciplina com menu único: baixar, renomear, substituir, mover e remover',
    'Liderança, professor e developer podem substituir ou remover o arquivo direto no card',
    'Card da disciplina e do material redesenhados: menos bordas, metadados em uma linha',
    'Agenda com 2 abas: Calendário do mês e Semana no formato de agenda da turma',
    'Semana navegável com provas, seminários e feriados reais do calendário',
    'Ícones reescritos na família Lucide: nenhum SVG quebrado em nenhuma tela',
    'Modo claro corrigido: paleta lilás consistente, sem pílulas verdes e com contraste legível',
    'Frequência mais compacta: contexto em chips, resumo em uma linha e cartões densos por aluno',
    'Agenda do dia junta aulas geminadas da mesma disciplina em um bloco só (07:40 - 09:39)',
  ];

  static const List<String> _release175Notes = [
    'Agenda com 2 abas: Calendário do mês e Semana no formato de agenda da turma',
    'Semana navegável com provas, seminários e feriados reais do calendário',
    'Ícones reescritos na família Lucide: nenhum SVG quebrado em nenhuma tela',
    'Modo claro corrigido: paleta lilás consistente e contraste legível',
    'Frequência mais compacta: contexto em chips e resumo em uma linha',
    'Atualização obrigatória para builds antigas (a 1.6 sai de uso)',
  ];

  static const List<String> _release17b5Notes = [
    'Visualizador de PDF com controles de zoom (+/−), ajuste à largura e duplo toque',
    'Remoção de abertura externa para visualização fluida de PDFs no app',
    'Download e compartilhamento direto para formatos não suportados nativamente',
    'Perfil otimizado com remoção de chips de rodapé e eliminação de scroll vazio',
    'Atualizador compatível com o endereço oficial de distribuição',
  ];

  static const List<String> _release17b4Notes = [
    'Presença parcial por aluno no registro de frequência',
    'Resumo de aula opcional no diário de classe',
    'Relatório de frequência em PDF com métricas consolidadas',
    'Correções de estabilidade e melhorias visuais na navegação',
    'Atualizador compatível com o endereço oficial de distribuição',
  ];

  static const List<String> _release17b3Notes = [
    'Calendário acadêmico atualizado: 4 novas avaliações publicadas e 135 eventos sincronizados',
    'Aprovação de calendário com registro de quem autorizou, por cargo (admin, líder, vice-líder e comissão)',
    'Feed de atividades das disciplinas disponível na Home',
    'Correções de autorização, validação e tratamento de falhas',
    'Atualizador compatível com o endereço oficial de distribuição',
  ];

  static const List<String> _release16Notes = [
    'Versões simplificadas: 1.6 estável; a para alfa, b para beta e rc para candidata',
    'Login multidentificador: suporte a Username, Matrícula Institucional ou E-mail com sessão v2 persistente',
    'Frequência escolar relacional: chamada com status Presente/Ausente/Justificado e KPIs operacionais em tempo real',
    'Gestão contextual de materiais didáticos: adicionar e mover apostilas/arquivos entre disciplinas da sala',
    'Publicação de comunicados e avisos da turma diretamente na aba de Avisos com fixação no topo',
    'Disparo de notificações pontuais a alunos com graduação de urgência',
    'Menu de ações rápidas RoleSpeedDial com backdrop blur fluido e atalhos operacionais',
    'Aba e tela dedicada de download do aplicativo APK com verificação remota de integridade',
    'Implementação local de calendário escolar persistido e suporte a documentos Office',
  ];

  static const Map<String, List<String>> versionHistory = {
    '1.8.1': currentReleaseNotes,
    '1.8': _release18Notes,
    '1.7.9': _release179Notes,
    '1.7.8': _release178Notes,
    '1.7.7': _release177Notes,
    '1.7.6': _release176Notes,
    '1.7.5': _release175Notes,
    '1.7b5': _release17b5Notes,
    '1.7b4': _release17b4Notes,
    '1.7b3': _release17b3Notes,
    '1.7b1': _release17b3Notes,
    '1.6': _release16Notes,
    '1.0.6': [
      'Login multidentificador (Username, Matrícula, E-mail)',
      'Frequência escolar relacional com status em tempo real',
      'Gestão contextual de materiais didáticos',
      'Publicação de comunicados e avisos na turma',
      'Disparo de notificações graduadas a alunos',
      'Aba e tela dedicada de download do APK com integridade verificada',
      'Implementação local de calendário e documentos Office',
      ],
    '1.0.5': [
      'Login multidentificador (Username, Matrícula, E-mail)',
      'Frequência escolar relacional com status em tempo real',
      'Gestão contextual de materiais didáticos',
      'Publicação de comunicados e avisos na turma',
      'Disparo de notificações graduadas a alunos',
      'Aba e tela dedicada de download do APK oficial',
    ],
    '1.0.4': [
      'Layout inicial compacto sem scroll vertical',
      'Carrossel de novidades com peek lateral contínuo',
      'Menu de ações com animação fluida em cascata e rotação do botão',
      'Acesso rápido em linha horizontal com recuo para o FAB',
      'Verificação de atualização in-app e empacotamento com controle de versão',
    ],
    '1.0.3': [
      'Calendário semanal tradicional (Dom–Sáb) na Agenda',
      'Contador de aulas restantes no dia letivo',
      'Menu com desfoque gaussiano suave (BackdropFilter) sem efeito glow',
      'Eliminação de salas físicas simuladas em todas as telas',
    ],
    '1.0.2': [
      'Visualizador de documentos e materiais acadêmicos em PDF',
      'Suporte a download e visualização offline',
    ],
    '1.0.1': [
      'Catálogo das 16 disciplinas da turma 2 Química do IFCE Campus Maracanaú',
      'Sincronização de materiais didáticos e ementas',
    ],
    '1.0.0': [
      'Lançamento inicial da plataforma móvel EduConnect',
    ],
  };

  // Accept historical SemVer and the public short notation without repairing IDs.
  static List<int> _parse(String version) {
    final pattern = RegExp(
        r'^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:\.(0|[1-9][0-9]*))?(?:(a|b|rc)([1-9][0-9]*)|-(alpha|beta|rc)\.([1-9][0-9]*))?(?:\+([0-9]+))?$');
    final m = pattern.firstMatch(version);
    if (m == null || m.group(0) != version) {
      throw FormatException('Invalid release version', version);
    }
    final channel = m.group(4) ?? m.group(6);
    final rank = switch (channel) {
      'a' || 'alpha' => 0,
      'b' || 'beta' => 1,
      'rc' => 2,
      _ => 3,
    };
    return [
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3) ?? '0'),
      rank,
      int.parse(m.group(5) ?? m.group(7) ?? '0')
    ];
  }

  /// Retorna > 0 se v1 > v2, < 0 se v1 < v2, e 0 se forem iguais.
  static int compare(String v1, String v2) {
    final p1 = _parse(v1);
    final p2 = _parse(v2);
    for (var i = 0; i < p1.length; i++) {
      final result = p1[i].compareTo(p2[i]);
      if (result != 0) return result;
    }
    return 0;
  }
}

class AppUpdateService {
  static const String _lastSeenVersionKey = 'educonnect_last_seen_version';
  static const String _defaultUpdateManifestUrl =
      'https://educonnect.gusdev.online/releases/manifest.json';

  /// URL configurável via --dart-define=EDUCONNECT_UPDATE_URL=...
  static const String configuredManifestUrl = String.fromEnvironment(
    'EDUCONNECT_UPDATE_URL',
    defaultValue: _defaultUpdateManifestUrl,
  );

  /// Consulta e valida o manifesto remoto de releases.
  /// Retorna [AppVersionInfo] apenas se o manifesto for JSON válido, HTTPS,
  /// com origem permitida e parâmetros de integridade aceitáveis.
  /// Em caso de falha de rede, 404, ou retorno de HTML (fallback SPA), retorna null.
  static Future<AppVersionInfo?> fetchLatestManifest({
    String? manifestUrl,
    http.Client? client,
  }) async {
    final targetUrl = manifestUrl ?? configuredManifestUrl;
    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient
          .get(Uri.parse(targetUrl))
          .timeout(const Duration(seconds: 6));

      if (response.statusCode != 200) {
        return null;
      }

      // Previne aceitar páginas HTML de fallback SPA (ex: Cloudflare Pages index.html)
      final contentType = response.headers['content-type'] ?? '';
      final bodyTrimmed = response.body.trim();
      if (contentType.toLowerCase().contains('text/html') ||
          bodyTrimmed.startsWith('<!DOCTYPE') ||
          bodyTrimmed.startsWith('<html')) {
        return null;
      }

      final dynamic raw = jsonDecode(response.body);
      if (raw is Map<String, dynamic>) {
        final info = AppVersionInfo.fromJson(raw);
        if (info.isValid) {
          return info;
        }
      }
    } catch (_) {
      // Falhas de parsing, JSON inválido ou erro de conexão são honestamente tratados
    } finally {
      if (client == null) {
        httpClient.close();
      }
    }
    return null;
  }

  /// Verifica se há atualizações disponíveis consultando o manifesto remoto.
  /// Retorna [AppVersionInfo] somente se a versão remota for maior que a atual.
  static Future<AppVersionInfo?> checkForUpdate({
    String? manifestUrl,
    http.Client? client,
  }) async {
    final info = await fetchLatestManifest(
      manifestUrl: manifestUrl,
      client: client,
    );
    if (info == null) return null;
    // Build abaixo do mínimo suportado: atualização obrigatória, mesmo que o
    // número de versão remoto não seja "maior" para o comparador.
    if (info.blocksInstalledBuild) {
      return info.copyWith(forceUpdate: true);
    }
    if (AppVersion.compare(info.version, AppVersion.current) > 0) {
      return info;
    }
    return null;
  }

  /// Verifica se as novidades da versão atual já foram visualizadas.
  static Future<bool> shouldNotifyNewVersion() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastSeen = prefs.getString(_lastSeenVersionKey);
      return lastSeen != AppVersion.current;
    } catch (_) {
      return false;
    }
  }

  /// Marca a versão atual como visualizada pelo usuário.
  static Future<void> markVersionAsSeen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastSeenVersionKey, AppVersion.current);
    } catch (_) {}
  }

  /// Notifica localmente se for a primeira inicialização após uma atualização.
  static Future<void> notifyWhatsNewIfUpdated() async {
    final shouldNotify = await shouldNotifyNewVersion();
    if (!shouldNotify) return;

    await markVersionAsSeen();
    try {
      await AppNotifications.instance.initialize();
      await AppNotifications.instance.showNotice(
        id: 104,
        title: 'EduConnect ${AppVersion.current} Instalado!',
        body:
            'Confira o novo layout compacto, menu animado e novidades da versão.',
      );
    } catch (_) {}
  }

  /// Exibe o modal elegante de "Novidades da Versão" (Changelog).
  static void showWhatsNewDialog(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: scheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.82,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                      child: Icon(
                        LucideIcons.sparkles,
                        color: scheme.primary,
                        size: 22,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Novidades da Versão',
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: scheme.onSurface,
                          ),
                        ),
                        Text(
                          'EduConnect v${AppVersion.current} (Build ${AppVersion.buildNumber}) • ${AppVersion.releaseDate}',
                          style: text.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                'O que mudou nesta atualização:',
                style: text.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 10),
              for (final note in AppVersion.currentReleaseNotes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        margin: const EdgeInsets.only(top: 4),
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
                          note,
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: const Text('Entendi, aproveitar novidades'),
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: Text(
                  AppVersion.signature,
                  style: text.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.65),
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
        ),
      ),
    );
  }

  /// Exibe o diálogo de nova versão disponível com botão de download.
  static void showUpdateAvailableDialog(
    BuildContext context,
    AppVersionInfo updateInfo,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;

    showDialog<void>(
      context: context,
      barrierDismissible: !updateInfo.forceUpdate,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        title: Row(
          children: [
            Icon(LucideIcons.arrowUpCircle, color: scheme.primary, size: 24),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Nova Versão Disponível!',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Atual: v${AppVersion.current}',
                    style: text.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const Icon(LucideIcons.arrowRight, size: 14),
                  Text(
                    'Nova: v${updateInfo.version}',
                    style: text.labelSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              updateInfo.sizeMb != null
                  ? 'Arquivo: ${updateInfo.apkFileName} (${updateInfo.sizeMb!.toStringAsFixed(2)} MB)'
                  : 'Arquivo: ${updateInfo.apkFileName}',
              style: text.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            if (updateInfo.changelog.isNotEmpty) ...[
              Text(
                'Destaques:',
                style: text.labelSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              ...updateInfo.changelog.take(4).map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('• ',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          Expanded(
                            child: Text(
                              item,
                              style: text.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          ],
        ),
        actions: [
          if (!updateInfo.forceUpdate)
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Mais tarde'),
            ),
          FilledButton.icon(
            icon: const Icon(LucideIcons.download, size: 16),
            label: const Text('Baixar Atualização'),
            onPressed: () async {
              Navigator.of(ctx).pop();
              if (updateInfo.downloadUrl.isNotEmpty) {
                final uri = Uri.parse(updateInfo.downloadUrl);
                if (await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              }
            },
          ),
        ],
      ),
    );
  }
}
