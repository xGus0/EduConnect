import 'dart:async';
import 'dart:io';

import 'app_auth.dart';

typedef StaffTransport = Future<Map<String, dynamic>> Function(
  String action,
  Map<String, dynamic> payload,
);

final _uuidRegex = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  caseSensitive: false,
);

class StaffPortalException implements Exception {
  final String message;
  final int? statusCode;
  final bool isOffline;
  final bool isForbidden;
  final bool isUnauthorized;
  final bool isMalformed;

  const StaffPortalException({
    required this.message,
    this.statusCode,
    this.isOffline = false,
    this.isForbidden = false,
    this.isUnauthorized = false,
    this.isMalformed = false,
  });

  @override
  String toString() => message;
}

class StaffRegistration {
  final String id;
  final String fullName;
  final String username;
  final String email;
  final DateTime? submittedAt;

  const StaffRegistration({
    required this.id,
    required this.fullName,
    required this.username,
    required this.email,
    this.submittedAt,
  });

  factory StaffRegistration.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final fullName = json['full_name'];
    final username = json['username'];
    final email = json['email'];
    final submittedAtStr = json['submitted_at'];

    if (id is! String || fullName is! String || username is! String || email is! String) {
      throw const FormatException('Registro de inscrição inválido');
    }

    return StaffRegistration(
      id: id,
      fullName: fullName,
      username: username,
      email: email,
      submittedAt: submittedAtStr is String ? DateTime.tryParse(submittedAtStr) : null,
    );
  }
}

class StaffBeta {
  final String id;
  final String version;
  final String changelog;
  final String status;

  const StaffBeta({
    required this.id,
    required this.version,
    required this.changelog,
    required this.status,
  });

  factory StaffBeta.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final version = json['version'];
    final changelog = json['changelog'] ?? '';
    final status = json['status'];

    if (id is! String || version is! String || status is! String) {
      throw const FormatException('Registro beta inválido');
    }

    return StaffBeta(
      id: id,
      version: version,
      changelog: changelog is String ? changelog : '',
      status: status,
    );
  }
}

class StaffSuggestion {
  final String id;
  final String title;
  final String description;
  final String status;

  const StaffSuggestion({
    required this.id,
    required this.title,
    required this.description,
    required this.status,
  });

  factory StaffSuggestion.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final title = json['title'];
    final description = json['description'];
    final status = json['status'];

    if (id is! String || title is! String || description is! String || status is! String) {
      throw const FormatException('Registro de sugestão inválido');
    }

    return StaffSuggestion(
      id: id,
      title: title,
      description: description,
      status: status,
    );
  }
}

class StaffCapabilities {
  final bool canReviewRegistrations;
  final bool canInviteTesters;
  final bool canManageBetas;

  const StaffCapabilities({
    this.canReviewRegistrations = false,
    this.canInviteTesters = false,
    this.canManageBetas = false,
  });

  factory StaffCapabilities.fromJson(Map<String, dynamic> json) {
    return StaffCapabilities(
      canReviewRegistrations: json['can_review_registrations'] == true,
      canInviteTesters: json['can_invite_testers'] == true,
      canManageBetas: json['can_manage_betas'] == true,
    );
  }
}

class BetaChecklist {
  final bool launch;
  final bool login;
  final bool calendar;

  const BetaChecklist({
    required this.launch,
    required this.login,
    required this.calendar,
  });

  Map<String, dynamic> toJson() => {
        'launch': launch,
        'login': login,
        'calendar': calendar,
      };
}

class StaffOverview {
  final List<String> roles;
  final List<StaffRegistration> registrations;
  final List<StaffBeta> betas;
  final List<StaffSuggestion> suggestions;
  final StaffCapabilities capabilities;

  const StaffOverview({
    required this.roles,
    required this.registrations,
    required this.betas,
    required this.suggestions,
    required this.capabilities,
  });

  bool get isDeveloper =>
      roles.contains('developer') || capabilities.canReviewRegistrations;
  bool get isProgrammer => roles.contains('programmer');
  bool get isTester => roles.contains('tester');
  bool get hasStaffAccess => isDeveloper || isProgrammer || isTester;

  factory StaffOverview.fromJson(Map<String, dynamic> json) {
    final rolesRaw = json['roles'];
    final regRaw = json['registrations'];
    final betasRaw = json['betas'];
    final sugRaw = json['suggestions'];
    final capsRaw = json['capabilities'];

    if (rolesRaw is! List ||
        regRaw is! List ||
        betasRaw is! List ||
        sugRaw is! List ||
        capsRaw is! Map<String, dynamic>) {
      throw const FormatException('Payload de StaffOverview corrompido');
    }

    final roles = <String>[];
    for (final r in rolesRaw) {
      if (r is! String) {
        throw const FormatException('Item de roles inválido');
      }
      roles.add(r);
    }

    final registrations = <StaffRegistration>[];
    for (final r in regRaw) {
      if (r is! Map<String, dynamic>) {
        throw const FormatException('Item de registrations inválido');
      }
      registrations.add(StaffRegistration.fromJson(r));
    }

    final betas = <StaffBeta>[];
    for (final b in betasRaw) {
      if (b is! Map<String, dynamic>) {
        throw const FormatException('Item de betas inválido');
      }
      betas.add(StaffBeta.fromJson(b));
    }

    final suggestions = <StaffSuggestion>[];
    for (final s in sugRaw) {
      if (s is! Map<String, dynamic>) {
        throw const FormatException('Item de suggestions inválido');
      }
      suggestions.add(StaffSuggestion.fromJson(s));
    }

    return StaffOverview(
      roles: roles,
      registrations: registrations,
      betas: betas,
      suggestions: suggestions,
      capabilities: StaffCapabilities.fromJson(capsRaw),
    );
  }
}

class StaffMutationResult {
  final bool acknowledged;
  final StaffOverview? overview;
  final Object? reloadError;

  const StaffMutationResult({
    required this.acknowledged,
    this.overview,
    this.reloadError,
  });

  bool get reloadFailed => reloadError != null;
}

class StaffPortalService {
  final StaffTransport _transport;

  StaffPortalService({StaffTransport? transport})
      : _transport = transport ?? _defaultTransport;

  static Future<Map<String, dynamic>> _defaultTransport(
    String action,
    Map<String, dynamic> payload,
  ) async {
    try {
      return await AppAuth.authenticatedRequest(
        action,
        payload,
        function: 'educonnect-staff',
      );
    } on AuthOfflineFailure catch (e) {
      throw StaffPortalException(
        message: e.message,
        isOffline: true,
      );
    } on AuthFailure catch (e) {
      if (e.statusCode == 403 || e.message.toLowerCase().contains('restrito')) {
        throw StaffPortalException(
          message: e.message,
          statusCode: 403,
          isForbidden: true,
        );
      }
      if (e.statusCode == 401) {
        throw StaffPortalException(
          message: e.message,
          statusCode: 401,
          isUnauthorized: true,
        );
      }
      throw StaffPortalException(
        message: e.message,
        statusCode: e.statusCode,
      );
    } on SocketException catch (_) {
      throw const StaffPortalException(
        message: 'Falha na conexão com o servidor. Verifique sua rede.',
        isOffline: true,
      );
    } on TimeoutException catch (_) {
      throw const StaffPortalException(
        message: 'Tempo limite esgotado. Tente novamente.',
        isOffline: true,
      );
    } catch (e) {
      throw StaffPortalException(
        message: 'Erro inesperado na comunicação com o servidor: $e',
      );
    }
  }

  Future<StaffOverview> loadOverview() async {
    final Map<String, dynamic> response;
    try {
      response = await _transport('overview', const {});
    } on StaffPortalException {
      rethrow;
    } catch (e) {
      throw StaffPortalException(
        message: 'Falha ao obter dados do painel: $e',
      );
    }

    if (response['error'] != null) {
      final err = response['error'].toString();
      final isForbidden = err == 'forbidden' || err.toLowerCase().contains('restrito');
      throw StaffPortalException(
        message: isForbidden
            ? 'Acesso restrito à equipe EduConnect. Sua conta não possui permissões de staff.'
            : err,
        statusCode: isForbidden ? 403 : null,
        isForbidden: isForbidden,
      );
    }

    if (response['ok'] == false) {
      final err = response['error']?.toString() ?? 'Falha ao carregar dados do painel.';
      final isForbidden = err == 'forbidden' || err.toLowerCase().contains('restrito');
      throw StaffPortalException(
        message: isForbidden
            ? 'Acesso restrito à equipe EduConnect. Sua conta não possui permissões de staff.'
            : err,
        statusCode: isForbidden ? 403 : null,
        isForbidden: isForbidden,
      );
    }

    if (response.isEmpty ||
        response['roles'] == null ||
        response['capabilities'] == null ||
        response['registrations'] == null ||
        response['betas'] == null ||
        response['suggestions'] == null) {
      throw const StaffPortalException(
        message: 'Dados do painel inválidos ou corrompidos.',
        isMalformed: true,
      );
    }

    final StaffOverview overview;
    try {
      overview = StaffOverview.fromJson(response);
    } catch (_) {
      throw const StaffPortalException(
        message: 'Dados do painel inválidos ou corrompidos.',
        isMalformed: true,
      );
    }

    if (!overview.hasStaffAccess) {
      throw const StaffPortalException(
        message: 'Acesso restrito à equipe EduConnect. Sua conta não possui permissões de staff.',
        statusCode: 403,
        isForbidden: true,
      );
    }

    return overview;
  }

  Future<StaffMutationResult> _executeMutation(
    String action,
    Map<String, dynamic> payload,
  ) async {
    final Map<String, dynamic> res;
    try {
      res = await _transport(action, payload);
    } on StaffPortalException {
      rethrow;
    } catch (e) {
      throw StaffPortalException(message: 'Erro na operação: $e');
    }

    if (res['ok'] != true) {
      final msg = res['error'] is String
          ? res['error'] as String
          : 'Confirmação da operação inválida do servidor.';
      throw StaffPortalException(message: msg);
    }

    try {
      final updated = await loadOverview();
      return StaffMutationResult(
        acknowledged: true,
        overview: updated,
      );
    } catch (reloadErr) {
      return StaffMutationResult(
        acknowledged: true,
        overview: null,
        reloadError: reloadErr,
      );
    }
  }

  Future<StaffMutationResult> reviewRegistration({
    required String registrationId,
    required bool approve,
  }) async {
    final cleanId = registrationId.trim();
    if (!_uuidRegex.hasMatch(cleanId)) {
      throw ArgumentError.value(registrationId, 'registrationId', 'UUID inválido');
    }
    return _executeMutation('review_registration', {
      'registration_id': cleanId,
      'approve': approve,
    });
  }

  Future<StaffMutationResult> createBeta({
    required String version,
    required String changelog,
  }) async {
    final cleanVersion = version.trim();
    final cleanChangelog = changelog.trim();

    if (cleanVersion.isEmpty || cleanVersion.length > 64) {
      throw ArgumentError.value(
        version,
        'version',
        'Versão deve ter entre 1 e 64 caracteres.',
      );
    }
    if (cleanChangelog.length > 4000) {
      throw ArgumentError.value(
        changelog,
        'changelog',
        'Changelog excede o limite de 4000 caracteres.',
      );
    }

    return _executeMutation('create_beta', {
      'version': cleanVersion,
      'changelog': cleanChangelog,
    });
  }

  Future<StaffMutationResult> setBetaStatus({
    required String betaId,
    required String status,
  }) async {
    final cleanBetaId = betaId.trim();
    final cleanStatus = status.trim().toLowerCase();

    if (!_uuidRegex.hasMatch(cleanBetaId)) {
      throw ArgumentError.value(betaId, 'betaId', 'UUID inválido');
    }
    const allowed = ['draft', 'testing', 'released', 'archived'];
    if (!allowed.contains(cleanStatus)) {
      throw ArgumentError.value(status, 'status', 'Status inválido');
    }

    return _executeMutation('set_beta_status', {
      'beta_id': cleanBetaId,
      'status': cleanStatus,
    });
  }

  Future<StaffMutationResult> verifyBeta({
    required String betaId,
    required BetaChecklist checklist,
  }) async {
    final cleanBetaId = betaId.trim();
    if (!_uuidRegex.hasMatch(cleanBetaId)) {
      throw ArgumentError.value(betaId, 'betaId', 'UUID inválido');
    }

    return _executeMutation('verify_beta', {
      'beta_id': cleanBetaId,
      'checklist': checklist.toJson(),
    });
  }

  Future<StaffMutationResult> suggest({
    required String title,
    required String description,
  }) async {
    final cleanTitle = title.trim();
    final cleanDesc = description.trim();

    if (cleanTitle.isEmpty || cleanTitle.length > 200) {
      throw ArgumentError.value(
        title,
        'title',
        'Título deve ter entre 1 e 200 caracteres.',
      );
    }
    if (cleanDesc.isEmpty || cleanDesc.length > 4000) {
      throw ArgumentError.value(
        description,
        'description',
        'Descrição deve ter entre 1 e 4000 caracteres.',
      );
    }

    return _executeMutation('suggest', {
      'title': cleanTitle,
      'description': cleanDesc,
    });
  }

  Future<StaffMutationResult> inviteTester({
    required String accountId,
  }) async {
    final cleanAcc = accountId.trim();
    if (cleanAcc.isEmpty || cleanAcc.length > 64) {
      throw ArgumentError.value(
        accountId,
        'accountId',
        'Identificador de conta deve ter entre 1 e 64 caracteres.',
      );
    }
    if (cleanAcc.startsWith('@')) {
      throw ArgumentError.value(
        accountId,
        'accountId',
        'Identificador de conta não deve conter "@". Envie sem o prefixo.',
      );
    }

    return _executeMutation('invite_tester', {
      'account_id': cleanAcc,
    });
  }

  Future<StaffMutationResult> retryOutbox({
    required String outboxId,
  }) async {
    final cleanOutboxId = outboxId.trim();
    if (!_uuidRegex.hasMatch(cleanOutboxId)) {
      throw ArgumentError.value(outboxId, 'outboxId', 'UUID inválido');
    }

    return _executeMutation('retry_outbox', {
      'outbox_id': cleanOutboxId,
    });
  }
}
