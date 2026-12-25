import 'dart:math';

import 'app_auth.dart';

typedef HolmiumRequestFunction = Future<Map<String, dynamic>> Function(
  String action,
  Map<String, dynamic> payload,
);

class HolmiumReference {
  const HolmiumReference({
    required this.type,
    required this.id,
    required this.roomId,
    required this.title,
    this.subjectId,
    this.description,
    this.date,
  });

  final String type; // 'event' | 'notice' | 'material'
  final String id;
  final String roomId;
  final String title;
  final String? subjectId;
  final String? description;
  final String? date;

  static final RegExp _uuidRegex = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  static HolmiumReference? fromJson(Map<String, dynamic> json, String expectedRoomId) {
    final type = json['type'] is String ? json['type'] as String : null;
    final id = json['id'] is String ? json['id'] as String : null;
    final roomId = json['room_id'] is String ? json['room_id'] as String : null;
    final title = json['title'] is String ? json['title'] as String : null;

    if (type == null || !const {'event', 'notice', 'material'}.contains(type)) {
      return null;
    }
    if (id == null || !_uuidRegex.hasMatch(id)) {
      return null;
    }
    if (roomId == null || roomId != expectedRoomId || !_uuidRegex.hasMatch(roomId)) {
      return null;
    }
    if (title == null || title.trim().isEmpty) {
      return null;
    }

    return HolmiumReference(
      type: type,
      id: id,
      roomId: roomId,
      title: title.trim(),
      subjectId: json['subject_id'] is String ? json['subject_id'] as String : null,
      description: json['description'] is String ? json['description'] as String : null,
      date: json['date'] is String ? json['date'] as String : null,
    );
  }
}

class HolmiumProposal {
  const HolmiumProposal({
    required this.id,
    required this.tool,
    this.arguments = const {},
    this.status = 'pending',
  });

  final String id;
  final String tool;
  final Map<String, dynamic> arguments;
  final String status;

  static HolmiumProposal? fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    final tool = json['tool'] as String?;
    if (id == null || tool == null) return null;
    return HolmiumProposal(
      id: id,
      tool: tool,
      arguments: json['arguments'] is Map
          ? Map<String, dynamic>.from(json['arguments'] as Map)
          : const {},
      status: json['status'] as String? ?? 'pending',
    );
  }
}

class HolmiumChatResponse {
  const HolmiumChatResponse({
    required this.text,
    this.references = const [],
    this.proposals = const [],
  });

  final String text;
  final List<HolmiumReference> references;
  final List<HolmiumProposal> proposals;
}

class HolmiumException implements Exception {
  const HolmiumException(this.message, {this.errorCode});
  final String message;
  final String? errorCode;

  @override
  String toString() => message;
}

/// Local policy supplied only after capability discovery and authorization.
/// No discovery contract is published yet: unknown values deny chat, not the
/// separate legacy improve_text flow used by the agenda editor.
class HolmiumChatAccess {
  const HolmiumChatAccess({
    this.remoteServicesEnabled = false,
    this.chatEnabled,
    this.authorized,
    this.textOnly,
  });

  final bool remoteServicesEnabled;
  final bool? chatEnabled;
  final bool? authorized;
  final bool? textOnly;

  bool get canChat => remoteServicesEnabled && chatEnabled == true &&
      authorized == true && textOnly == false;

  String? get unavailableReason {
    if (canChat) return null;
    if (!remoteServicesEnabled) {
      return 'Chat indisponível: os serviços remotos de conversa não estão ativados nesta versão. '
          'A melhoria de texto autorizada continua disponível no editor da Agenda.';
    }
    if (textOnly == true) {
      return 'Chat indisponível: somente a melhoria de texto está autorizada. Use o editor da Agenda.';
    }
    return 'Chat indisponível: a capacidade de conversa e a autorização da conta ainda não foram confirmadas.';
  }
}

class HolmiumService {
  HolmiumService({this.request, this.chatAccess = const HolmiumChatAccess()});

  final HolmiumRequestFunction? request;
  final HolmiumChatAccess chatAccess;

  static String generateUuid() {
    final rand = Random.secure();
    final bytes = List<int>.generate(16, (_) => rand.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40; // RFC4122 v4
    bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20, 32)}';
  }

  Future<HolmiumChatResponse> sendMessage({
    required String roomId,
    required String text,
    String? requestId,
  }) async {
    if (!chatAccess.canChat) {
      throw HolmiumException(chatAccess.unavailableReason!, errorCode: 'chat_unavailable');
    }
    final cleanRoomId = roomId.trim();
    final cleanText = text.trim();
    if (cleanRoomId.isEmpty || cleanText.isEmpty) {
      throw const HolmiumException('Turma ou mensagem inválida.');
    }

    final reqId = requestId ?? generateUuid();
    final sender = request ??
        ((action, payload) => AppAuth.authenticatedRequest(
              action,
              payload,
              function: 'educonnect-ai',
            ));

    final Map<String, dynamic> response;
    try {
      response = await sender('chat', {
        'room_id': cleanRoomId,
        'text': cleanText,
        'request_id': reqId,
      });
    } on AuthFailure catch (e) {
      final code = e.errorCode ?? '';
      if (code == 'ai_disabled') {
        throw const HolmiumException(
          'O assistente HolMium está desativado para esta turma.',
          errorCode: 'ai_disabled',
        );
      }
      if (code == 'provider_unavailable') {
        throw const HolmiumException(
          'O provedor de inteligência artificial está indisponível no momento.',
          errorCode: 'provider_unavailable',
        );
      }
      if (code == 'denied') {
        throw const HolmiumException(
          'Acesso não autorizado aos dados da turma.',
          errorCode: 'denied',
        );
      }
      throw HolmiumException(e.message, errorCode: e.errorCode);
    } catch (e) {
      if (e is HolmiumException) rethrow;
      throw const HolmiumException(
        'O serviço HolMium está indisponível no momento. Tente novamente mais tarde.',
      );
    }

    if (response['text'] != null && response['text'] is! String) {
      throw const HolmiumException('Resposta inválida recebida do assistente.');
    }
    final responseText = response['text'] as String?;
    final rawRefs = response['references'];
    final rawProposals = response['proposals'];

    final parsedRefs = <HolmiumReference>[];
    if (rawRefs is List) {
      for (final item in rawRefs.take(20)) {
        if (item is Map) {
          final ref = HolmiumReference.fromJson(
            Map<String, dynamic>.from(item),
            cleanRoomId,
          );
          if (ref != null) parsedRefs.add(ref);
        }
      }
    }

    final parsedProposals = <HolmiumProposal>[];
    if (rawProposals is List) {
      for (final item in rawProposals) {
        if (item is Map) {
          final prop = HolmiumProposal.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (prop != null) parsedProposals.add(prop);
        }
      }
    }

    final cleanTextResponse = responseText?.trim() ?? '';
    if (cleanTextResponse.isEmpty && parsedRefs.isEmpty && parsedProposals.isEmpty) {
      throw const HolmiumException('Resposta vazia recebida do assistente.');
    }

    return HolmiumChatResponse(
      text: cleanTextResponse,
      references: parsedRefs,
      proposals: parsedProposals,
    );
  }

  Future<String> improveText({
    required String action,
    required String roomId,
    required String text,
    String? purpose,
  }) async {
    final cleanRoomId = roomId.trim();
    final cleanText = text.trim();
    if (cleanRoomId.isEmpty || cleanText.isEmpty) {
      throw const HolmiumException('Turma ou texto inválido.');
    }

    final sender = request ??
        ((act, payload) => AppAuth.authenticatedRequest(
              act,
              payload,
              function: 'educonnect-ai',
            ));

    final payload = <String, dynamic>{
      'room_id': cleanRoomId,
      'text': cleanText,
      if (purpose != null && purpose.isNotEmpty) 'purpose': purpose,
    };

    final Map<String, dynamic> response;
    try {
      response = await sender(action, payload);
    } on AuthFailure catch (e) {
      throw HolmiumException(e.message, errorCode: e.errorCode);
    } catch (e) {
      if (e is HolmiumException) rethrow;
      throw const HolmiumException('Não foi possível processar o texto com o assistente.');
    }

    final out = response['text'] as String?;
    if (out == null || out.trim().isEmpty) {
      throw const HolmiumException('Não foi possível aprimorar o texto.');
    }
    return out.trim();
  }
}
