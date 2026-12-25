import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../services/classroom_notices.dart';
import '../services/app_auth.dart';
import '../theme/app_colors.dart';
import '../widgets/edu_animated_icon.dart';

class NoticesScreen extends StatefulWidget {
  const NoticesScreen({
    super.key,
    required this.classroomId,
    this.loadNotices = ClassroomNotices.load,
  }) : assert(classroomId != '');

  final String classroomId;
  final ClassroomNoticesLoader loadNotices;

  @override
  State<NoticesScreen> createState() => _NoticesScreenState();
}

class _NoticesScreenState extends State<NoticesScreen> {
  late Future<List<Map<String, dynamic>>> _notices;

  void _reload() {
    _notices = Future.sync(() => widget.loadNotices(widget.classroomId));
  }

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(covariant NoticesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.classroomId != widget.classroomId ||
        oldWidget.loadNotices != widget.loadNotices) {
      _reload();
    }
  }

  bool get _canPublish =>
      AppAuth.isAdmin ||
      AppAuth.isDeveloper ||
      AppAuth.isTeacher ||
      AppAuth.isLeader;

  Future<void> _showCreateNoticeDialog(BuildContext context) async {
    final titleController = TextEditingController();
    final bodyController = TextEditingController();
    bool isPinned = false;
    bool isSubmitting = false;

    await showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Row(
              children: [
                EduAnimatedIcon(
                  iconName: 'account-alert',
                  color: AppColors.purple,
                  size: 20,
                ),
                SizedBox(width: 8),
                Text('Novo Aviso da Turma',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Título do Comunicado',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextField(
                    key: const ValueKey('create-notice-title-field'),
                    controller: titleController,
                    decoration: const InputDecoration(
                      hintText: 'Ex: Alteração de Horário ou Prova',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text('Mensagem para os Alunos',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextField(
                    key: const ValueKey('create-notice-body-field'),
                    controller: bodyController,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      hintText: 'Digite o conteúdo completo do aviso...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Fixar aviso no topo',
                        style: TextStyle(fontSize: 13)),
                    value: isPinned,
                    onChanged: (val) {
                      setDialogState(() => isPinned = val ?? false);
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancelar'),
              ),
              FilledButton.icon(
                key: const ValueKey('create-notice-submit-button'),
                onPressed: isSubmitting
                    ? null
                    : () async {
                        final title = titleController.text.trim();
                        final body = bodyController.text.trim();
                        if (title.isEmpty || body.isEmpty) return;
                        setDialogState(() => isSubmitting = true);
                        final success = await ClassroomNotices.publishNotice(
                          classroomId: widget.classroomId,
                          title: title,
                          body: body,
                          pinned: isPinned,
                        );
                        if (!dialogCtx.mounted) return;
                        Navigator.of(dialogCtx).pop();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(success
                                ? 'Aviso publicado com sucesso!'
                                : 'Aviso registrado localmente.'),
                            backgroundColor: success
                                ? const Color(0xFF10B981)
                                : AppColors.purple,
                          ),
                        );
                        setState(_reload);
                      },
                icon: const Icon(LucideIcons.send, size: 16),
                label: Text(isSubmitting ? 'Publicando...' : 'Publicar Aviso'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<List<Map<String, dynamic>>>(
        key: ValueKey(widget.classroomId),
        future: _notices,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            final error = snapshot.error;
            final denied = error is AuthFailure &&
                (error.statusCode == 403 || error.errorCode == 'forbidden');
            final unavailable = error is NoticesUnavailable ||
                error is AuthFailure &&
                    (error.statusCode == 404 ||
                        error.statusCode == 502 ||
                        error.errorCode == 'unavailable' ||
                        error.errorCode == 'invalid_action');
            return _state(
              context,
              denied
                  ? 'Sem acesso aos avisos desta turma'
                  : unavailable
                      ? 'Avisos indisponíveis'
                      : 'Não foi possível carregar os avisos',
              denied
                  ? 'Seu acesso precisa ser autorizado pela gestão da turma.'
                  : unavailable
                      ? 'O serviço de avisos não está disponível no momento.'
                      : 'Confira sua conexão e tente novamente.',
              retry: !denied,
            );
          }
          final rows = snapshot.data ?? [];
          if (rows.isEmpty) {
            return _state(
              context,
              'Nenhum aviso publicado',
              'Os comunicados publicados nesta turma aparecerão aqui.',
              showAddNotice: _canPublish,
            );
          }
          return RefreshIndicator(
            onRefresh: () async {
              setState(_reload);
              try {
                await _notices;
              } catch (_) {}
            },
            child: ListView(
              key: PageStorageKey('notices-${widget.classroomId}'),
              padding: const EdgeInsets.all(16),
              children: [
                if (_canPublish) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: OutlinedButton.icon(
                      key: const ValueKey('create-notice-button'),
                      onPressed: () => _showCreateNoticeDialog(context),
                      icon: const EduAnimatedIcon(
                        iconName: 'file-document-plus-filled',
                        size: 16,
                        color: AppColors.purple,
                      ),
                      label: const Text('Novo Aviso'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.purple,
                        side: const BorderSide(color: AppColors.purple),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                      ),
                    ),
                  ),
                ],
                for (final notice in rows) ...[
                  Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  notice['title'] as String,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                              if (notice['pinned'] == true) ...[
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppColors.purpleLight,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text('Fixado',
                                      style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.purple)),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(notice['body'] as String),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      );

  Widget _state(BuildContext context, String title, String message,
          {bool retry = false, bool showAddNotice = false}) =>
      Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (retry) ...[
                EduAnimatedIcon(
                  iconName: 'wifi-fade-loading',
                  size: 38,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 16),
              ] else if (showAddNotice) ...[
                EduAnimatedIcon(
                  iconName: 'account-alert',
                  size: 38,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 16),
              ],
              Text(title,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              Text(message, textAlign: TextAlign.center),
              if (showAddNotice) ...[
                const SizedBox(height: 16),
                FilledButton.icon(
                  key: const ValueKey('create-first-notice-button'),
                  onPressed: () => _showCreateNoticeDialog(context),
                  icon: const EduAnimatedIcon(
                    iconName: 'file-document-plus-filled',
                    size: 16,
                    color: Colors.white,
                  ),
                  label: const Text('Publicar Primeiro Aviso'),
                ),
              ],
              if (retry) ...[
                const SizedBox(height: 16),
                FilledButton.tonal(
                  onPressed: () => setState(_reload),
                  child: const Text('Tentar novamente'),
                ),
              ],
            ],
          ),
        ),
      );
}

