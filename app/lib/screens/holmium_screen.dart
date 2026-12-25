import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/classroom.dart';
import '../services/app_auth.dart';
import '../services/holmium_service.dart';
import '../services/room_catalog.dart';
import '../widgets/holmium_references.dart';

class _ChatMessage {
  const _ChatMessage({
    required this.role,
    required this.text,
    this.references = const [],
    this.proposals = const [],
  });

  final String role; // 'user' | 'assistant'
  final String text;
  final List<HolmiumReference> references;
  final List<HolmiumProposal> proposals;
}

class HolmiumScreen extends StatefulWidget {
  const HolmiumScreen({
    super.key,
    this.initialRoomId,
    this.loadRooms,
    this.holmiumService,
    this.academicRequest,
  });

  final String? initialRoomId;
  final Future<List<Classroom>> Function()? loadRooms;
  final HolmiumService? holmiumService;
  final Future<Map<String, dynamic>> Function(String action, Map<String, dynamic> payload)?
      academicRequest;

  @override
  State<HolmiumScreen> createState() => _HolmiumScreenState();
}

class _HolmiumScreenState extends State<HolmiumScreen> {
  late final HolmiumService _service;
  late final Future<Map<String, dynamic>> Function(String action, Map<String, dynamic> payload)
      _academicRequest;

  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  List<Classroom> _rooms = [];
  String? _selectedRoomId;
  bool _loadingRooms = true;
  String? _roomsError;
  int _roomLoadVersion = 0;

  final List<_ChatMessage> _messages = [];
  bool _isLoading = false;
  String? _error;
  String? _lastFailedPrompt;
  bool _aiConsentAccepted = false;

  String? _currentAccountId;
  String? _activeRequestId;

  @override
  void initState() {
    super.initState();
    _service = widget.holmiumService ?? HolmiumService();
    _academicRequest = widget.academicRequest ??
        ((action, payload) => AppAuth.authenticatedRequest(
              action,
              payload,
              function: 'educonnect-academic',
            ));

    _currentAccountId = AppAuth.currentId;
    AppAuth.changes.addListener(_handleAuthChange);

    _loadClassrooms();
  }

  @override
  void dispose() {
    AppAuth.changes.removeListener(_handleAuthChange);
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _handleAuthChange() {
    _currentAccountId = AppAuth.currentId;
    if (mounted) {
      setState(() {
        _messages.clear();
        _activeRequestId = null;
        _isLoading = false;
        _error = null;
        _lastFailedPrompt = null;
        _aiConsentAccepted = false;
        _selectedRoomId = null;
        _rooms = [];
        _inputController.clear();
      });
      _loadClassrooms();
    }
  }

  Future<void> _loadClassrooms() async {
    if (!_service.chatAccess.canChat) {
      setState(() { _loadingRooms = false; _rooms = []; _selectedRoomId = null; });
      return;
    }
    final loadVersion = ++_roomLoadVersion;
    setState(() { _loadingRooms = true; _roomsError = null; });
    try {
      final loader = widget.loadRooms ?? RoomCatalog.rooms;
      final rooms = await loader();
      if (!mounted || loadVersion != _roomLoadVersion) return;

      String? selected;
      if (widget.initialRoomId != null &&
          rooms.any((r) => r.id == widget.initialRoomId)) {
        selected = widget.initialRoomId;
      } else if (rooms.isNotEmpty) {
        selected = rooms.first.id;
      }

      setState(() {
        _rooms = rooms;
        _selectedRoomId = selected;
        _loadingRooms = false;
      });
    } catch (_) {
      if (mounted && loadVersion == _roomLoadVersion) {
        setState(() {
          _loadingRooms = false;
          _rooms = [];
          _selectedRoomId = null;
          _roomsError = 'Não foi possível carregar as turmas.';
        });
      }
    }
  }

  Future<void> _scrollToBottom() async {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _promptConsentAndSend(String text) async {
    if (!_service.chatAccess.canChat || text.trim().isEmpty || _selectedRoomId == null || _isLoading) return;
    if (_aiConsentAccepted) {
      await _sendMessage(text);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Aviso de Privacidade'),
          content: const Text(
            'O HolMium é um assistente inteligente para consultas acadêmicas. '
            'Suas mensagens são processadas com IA para responder sobre eventos, avisos e materiais da sua turma. '
            'Suas mensagens e os conteúdos consultados podem ser enviados ao provedor externo de IA. '
            'Não envie senhas nem dados sensíveis. A IA pode errar; confira as fontes.\n\nDeseja continuar?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Concordar e continuar'),
            ),
          ],
        );
      },
    );

    if (!mounted) return;
    if (confirmed == true) {
      setState(() => _aiConsentAccepted = true);
      await _sendMessage(text);
    }
  }

  Future<void> _sendMessage(String text) async {
    final cleanText = text.trim();
    if (!_service.chatAccess.canChat || cleanText.isEmpty || _selectedRoomId == null || _isLoading) return;

    final currentRoom = _selectedRoomId!;
    final currentAccount = _currentAccountId;
    final requestId = HolmiumService.generateUuid();

    setState(() {
      _messages.add(_ChatMessage(role: 'user', text: cleanText));
      _isLoading = true;
      _error = null;
      _activeRequestId = requestId;
    });
    _inputController.clear();
    _scrollToBottom();

    try {
      final response = await _service.sendMessage(
        roomId: currentRoom,
        text: cleanText,
        requestId: requestId,
      );

      if (!mounted) return;
      if (_activeRequestId != requestId ||
          _selectedRoomId != currentRoom ||
          _currentAccountId != currentAccount) {
        return; // Stale response discarded
      }

      setState(() {
        _messages.add(_ChatMessage(
          role: 'assistant',
          text: response.text,
          references: response.references,
          proposals: response.proposals,
        ));
        _isLoading = false;
        _error = null;
        _lastFailedPrompt = null;
      });
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      if (_activeRequestId != requestId ||
          _selectedRoomId != currentRoom ||
          _currentAccountId != currentAccount) {
        return;
      }

      final errorMsg = e is HolmiumException
          ? e.message
          : 'O serviço HolMium está indisponível no momento. Tente novamente mais tarde.';

      setState(() {
        _error = errorMsg;
        _lastFailedPrompt = cleanText;
        _isLoading = false;
      });
      _scrollToBottom();
    }
  }

  Future<void> _handleOpenReference(HolmiumReference ref) async {
    try {
      final String action;
      final Map<String, dynamic> payload = {'room_id': ref.roomId};

      switch (ref.type) {
        case 'event':
          action = 'get_event';
          payload['event_id'] = ref.id;
          break;
        case 'notice':
          action = 'get_notice';
          payload['notice_id'] = ref.id;
          break;
        case 'material':
        default:
          action = 'get_material';
          payload['material_id'] = ref.id;
          break;
      }

      final res = await _academicRequest(action, payload);
      if (!mounted) return;

      if (res.isEmpty) {
        throw Exception('Sem dados');
      }

      // Safe navigation using existing canonical destinations
      if (ref.type == 'event') {
        if (GoRouter.maybeOf(context) != null) {
          context.push('/agenda');
        }
      } else if (ref.type == 'notice') {
        if (GoRouter.maybeOf(context) != null) {
          context.push('/subjects/${ref.roomId}/notices');
        }
      } else if (ref.type == 'material') {
        if (GoRouter.maybeOf(context) != null) {
          if (ref.subjectId != null && ref.subjectId!.isNotEmpty) {
            context.push('/subject/${ref.subjectId}?roomId=${ref.roomId}');
          } else {
            context.push('/subjects/${ref.roomId}');
          }
        }
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Item indisponível ou acesso não autorizado.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const primaryPurple = Color(0xFF6750A4);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(LucideIcons.sparkles, size: 20, color: primaryPurple),
                SizedBox(width: 8),
                Text(
                  'HolMium',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 19),
                ),
              ],
            ),
            if (_rooms.isNotEmpty && _selectedRoomId != null) ...[
              if (_rooms.length == 1)
                Text(
                  _rooms.first.name,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                )
              else
                DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _selectedRoomId,
                    isDense: true,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: primaryPurple,
                      fontWeight: FontWeight.w600,
                    ),
                    items: _rooms.map((r) {
                      return DropdownMenuItem<String>(
                        value: r.id,
                        child: Text(r.name),
                      );
                    }).toList(),
                    onChanged: (newId) {
                      if (newId != null && newId != _selectedRoomId) {
                        setState(() {
                          _selectedRoomId = newId;
                          _messages.clear();
                          _activeRequestId = null;
                          _isLoading = false;
                          _error = null;
                          _lastFailedPrompt = null;
                          _inputController.clear();
                        });
                      }
                    },
                  ),
                ),
            ],
          ],
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_loadingRooms)
              const LinearProgressIndicator(minHeight: 2)
            else if (_rooms.isEmpty)
              Expanded(
                child: Center(
                  child: Text(
                    _service.chatAccess.unavailableReason ?? _roomsError ?? 'Nenhuma turma disponível para consulta.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else
              Expanded(
                child: ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  itemCount: _messages.length + (_isLoading ? 1 : 0) + (_error != null ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index < _messages.length) {
                      final msg = _messages[index];
                      return _buildMessageTile(msg);
                    } else if (_isLoading && index == _messages.length) {
                      return _buildLoadingTile();
                    } else {
                      return _buildErrorTile();
                    }
                  },
                ),
              ),
            _buildInputBar(),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageTile(_ChatMessage msg) {
    final isUser = msg.role == 'user';
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment:
            isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment:
                isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!isUser) ...[
                CircleAvatar(
                  radius: 14,
                  backgroundColor: const Color(0xFF6750A4).withValues(alpha: 0.15),
                  child: const Icon(
                    LucideIcons.sparkles,
                    size: 15,
                    color: Color(0xFF6750A4),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: isUser
                        ? const Color(0xFF6750A4).withValues(alpha: 0.12)
                        : theme.colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(16),
                      topRight: const Radius.circular(16),
                      bottomLeft: Radius.circular(isUser ? 16 : 4),
                      bottomRight: Radius.circular(isUser ? 4 : 16),
                    ),
                  ),
                  child: Text(
                    msg.text,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (msg.references.isNotEmpty) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 36),
              child: HolmiumReferencesView(
                references: msg.references,
                onOpen: _handleOpenReference,
              ),
            ),
          ],
          if (msg.proposals.isNotEmpty) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(left: 36),
              child: Column(
                children: msg.proposals
                    .map((p) => HolmiumProposalCard(proposal: p))
                    .toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLoadingTile() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: const Color(0xFF6750A4).withValues(alpha: 0.15),
            child: const Icon(
              LucideIcons.sparkles,
              size: 15,
              color: Color(0xFF6750A4),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
                Text(
                  'HolMium está pensando...',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorTile() {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.errorContainer.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                LucideIcons.alertCircle,
                size: 16,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _error ?? 'Erro ao processar mensagem.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                ),
              ),
            ],
          ),
          if (_lastFailedPrompt != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () {
                  final prompt = _lastFailedPrompt!;
                  setState(() => _error = null);
                  _sendMessage(prompt);
                },
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: const Icon(LucideIcons.refreshCw, size: 14),
                label: const Text('Tentar novamente'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInputBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              enabled: _service.chatAccess.canChat && !_loadingRooms && _selectedRoomId != null && !_isLoading,
              controller: _inputController,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: (val) => _promptConsentAndSend(val),
              decoration: InputDecoration(
                hintText: 'Pergunte sobre aulas, avisos, materiais...',
                hintStyle: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                isDense: true,
                filled: true,
                fillColor: Theme.of(context).colorScheme.surfaceContainerLowest,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(22),
                  borderSide: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(22),
                  borderSide: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.7),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            tooltip: 'Enviar',
            onPressed: !_service.chatAccess.canChat || _loadingRooms || _selectedRoomId == null || _isLoading
                ? null
                : () => _promptConsentAndSend(_inputController.text),
            icon: const Icon(LucideIcons.sendHorizontal, size: 18),
            style: IconButton.styleFrom(
              backgroundColor: const Color(0xFF6750A4),
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}
