import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'supabase_config.dart';

abstract class SessionVault {
  Future<String?> read({required String key});
  Future<void> write({required String key, required String? value});
  Future<void> delete({required String key});
  Future<void> deleteAll();
}

class FlutterSecureStorageVault implements SessionVault {
  const FlutterSecureStorageVault([
    this._storage = const FlutterSecureStorage(),
  ]);
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read({required String key}) => _storage.read(key: key);

  @override
  Future<void> write({required String key, required String? value}) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete({required String key}) => _storage.delete(key: key);

  @override
  Future<void> deleteAll() => _storage.deleteAll();
}

class MemorySessionVault implements SessionVault {
  final Map<String, String> _data = {};

  @override
  Future<String?> read({required String key}) async => _data[key];

  @override
  Future<void> write({required String key, required String? value}) async {
    if (value == null) {
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }

  @override
  Future<void> delete({required String key}) async => _data.remove(key);

  @override
  Future<void> deleteAll() async => _data.clear();
}

typedef StaffDiscoveryHandler = Future<Map<String, dynamic>> Function();

class AppAuth {
  AppAuth._();

  static SessionVault vault = const FlutterSecureStorageVault();
  static http.Client? httpClient;
  static StaffDiscoveryHandler? staffDiscoveryHandler;
  static Future<List<String>>? _discoveryFlight;
  static int _discoveryEpoch = 0;

  static const Set<String> _knownStaffRoles = {
    'developer',
    'programmer',
    'tester',
    'lider',
    'vice_lider',
    'comissao',
    'aluno',
  };

  static const _sessionKey = 'educonnect_server_session';
  static const _refreshTokenKey = 'educonnect_refresh_token';
  static const _accountKey = 'educonnect_account_cache';
  static const _requestIdKey = 'educonnect_refresh_request_id';
  static const _expiresAtKey = 'educonnect_expires_at';
  static const _refreshExpiresAtKey = 'educonnect_refresh_expires_at';
  static const _sessionExpiresAtKey = 'educonnect_session_expires_at';

  static final AuthChanges changes = AuthChanges();
  static String? _token;
  static String? _refreshToken;
  static Map<String, dynamic>? _account;
  static List<String> _staffRoles = const [];
  static bool _hasDiscoveredStaff = false;
  static bool _isOffline = false;

  static bool get isSignedIn =>
      (_token != null || _refreshToken != null) && _account != null;
  static bool get isOffline => _isOffline;
  static bool get hasDiscoveredStaffRoles => _hasDiscoveredStaff;
  static bool get isAdmin => isSignedIn && _account!['role'] == 'admin';
  static bool get isDeveloper =>
      isSignedIn &&
      (_account!['is_developer'] == true || _staffRoles.contains('developer'));

  static bool get isProgrammer =>
      isSignedIn && _staffRoles.contains('programmer');

  static bool get isTester =>
      isSignedIn && _staffRoles.contains('tester');

  static bool get canAccessStaffHub {
    if (!isSignedIn) return false;
    return isDeveloper || isProgrammer || isTester || _staffRoles.isNotEmpty;
  }

  static List<String> get currentStaffRoles {
    if (!isSignedIn) return const [];
    return _staffRoles;
  }

  static void updateStaffRoles(List<String> roles) {
    if (_account != null) {
      _staffRoles = List<String>.unmodifiable(roles);
      changes.changed();
    }
  }

  static Future<List<String>> discoverStaffRoles() {
    if (!isSignedIn) {
      _staffRoles = const [];
      return Future.value(const []);
    }
    if (_discoveryFlight != null) {
      return _discoveryFlight!;
    }
    late final Future<List<String>> flight;
    flight = _discoverStaffRolesInternal().whenComplete(() {
      if (identical(_discoveryFlight, flight)) {
        _discoveryFlight = null;
      }
    });
    return _discoveryFlight = flight;
  }

  static Future<List<String>> _discoverStaffRolesInternal() async {
    final expectedEpoch = _discoveryEpoch;
    final expectedToken = _token;
    final expectedAccountId = currentId;
    if (expectedToken == null || expectedAccountId == null) {
      _staffRoles = const [];
      return const [];
    }

    try {
      final Map<String, dynamic> result;
      if (staffDiscoveryHandler != null) {
        result = await staffDiscoveryHandler!();
      } else {
        result = await authenticatedRequest(
          'overview',
          const {},
          function: 'educonnect-staff',
        );
      }

      if (!isSignedIn ||
          _discoveryEpoch != expectedEpoch ||
          _token != expectedToken ||
          currentId != expectedAccountId) {
        return const [];
      }

      final hasExplicitError = result['error'] != null || result['ok'] == false;
      final rawRoles = result['roles'];
      final rawCaps = result['capabilities'];
      final rawRegs = result['registrations'];
      final rawBetas = result['betas'];
      final rawSuggs = result['suggestions'];

      final isValidOverviewShape = !hasExplicitError &&
          rawRoles is Iterable &&
          rawCaps is Map &&
          rawRegs is Iterable &&
          rawBetas is Iterable &&
          rawSuggs is Iterable;

      if (!isValidOverviewShape) {
        final hadRoles = _staffRoles.isNotEmpty;
        final hadDiscovered = _hasDiscoveredStaff;
        _staffRoles = const [];
        _hasDiscoveredStaff = true;
        if (hadRoles || !hadDiscovered) {
          changes.changed();
        }
        return const [];
      }

      final parsedRoles = <String>[];
      for (final r in rawRoles) {
        if (r is String &&
            _knownStaffRoles.contains(r) &&
            !parsedRoles.contains(r)) {
          parsedRoles.add(r);
        }
      }
      final newRoles = List<String>.unmodifiable(parsedRoles);
      final rolesChanged = !listEquals(_staffRoles, newRoles);
      final hadDiscovered = _hasDiscoveredStaff;

      _staffRoles = newRoles;
      _hasDiscoveredStaff = true;
      if (rolesChanged || !hadDiscovered) {
        changes.changed();
      }
      return _staffRoles;
    } on AuthFailure catch (e) {
      if (!isSignedIn ||
          _discoveryEpoch != expectedEpoch ||
          _token != expectedToken ||
          currentId != expectedAccountId) {
        return const [];
      }
      final hadRoles = _staffRoles.isNotEmpty;
      final hadDiscovered = _hasDiscoveredStaff;
      _staffRoles = const [];
      if (e.statusCode == 403) {
        _hasDiscoveredStaff = true;
      } else {
        _hasDiscoveredStaff = false;
      }
      if (hadRoles || hadDiscovered != _hasDiscoveredStaff) {
        changes.changed();
      }
      return const [];
    } catch (_) {
      if (!isSignedIn ||
          _discoveryEpoch != expectedEpoch ||
          _token != expectedToken ||
          currentId != expectedAccountId) {
        return const [];
      }
      final hadRoles = _staffRoles.isNotEmpty;
      final hadDiscovered = _hasDiscoveredStaff;
      _staffRoles = const [];
      _hasDiscoveredStaff = false;
      if (hadRoles || hadDiscovered != false) {
        changes.changed();
      }
      return const [];
    }
  }
  static bool get isTeacher {
    if (!isSignedIn) return false;
    final r = (_account!['role'] as String?)?.toLowerCase();
    return r == 'teacher' || r == 'professor' || r == 'docente';
  }
  static bool get isViceLeader {
    if (!isSignedIn) return false;
    final r = (_account!['role'] as String?)?.toLowerCase();
    final isVice = _account!['is_vice_leader'] == true;
    return r == 'vice_leader' ||
        r == 'vice_lider' ||
        r == 'vice-lider' ||
        r == 'vice' ||
        isVice;
  }

  static bool get isLeader {
    if (!isSignedIn) return false;
    final r = (_account!['role'] as String?)?.toLowerCase();
    final isLead = _account!['is_leader'] == true;
    return r == 'leader' || r == 'lider' || isLead || isViceLeader;
  }

  static String get effectiveRole {
    if (isDeveloper || isAdmin) return 'admin';
    if (isTeacher) return 'teacher';
    if (isViceLeader) return 'vice_leader';
    if (isLeader) return 'leader';
    return (_account?['role'] as String?)?.toLowerCase() ?? 'student';
  }
  static String? get currentToken => _token;
  static String? get currentRefreshToken => _refreshToken;
  static Map<String, dynamic>? get currentAccount => _account;
  static String? get currentName => _account?['name'] as String?;
  static String? get currentRole => _account?['role'] as String?;
  static String? get currentUsername => _account?['username'] as String?;
  static String? get currentId => _account?['id'] as String?;

  @visibleForTesting
  static void resetForTesting() {
    _token = null;
    _refreshToken = null;
    _account = null;
    _staffRoles = const [];
    _hasDiscoveredStaff = false;
    _isOffline = false;
    _discoveryEpoch++;
    _discoveryFlight = null;
    staffDiscoveryHandler = null;
    changes.changed();
  }

  @visibleForTesting
  static void setSessionForTesting({
    String? token,
    String? refreshToken,
    Map<String, dynamic>? account,
    List<String>? staffRoles,
    bool isOffline = false,
  }) {
    _discoveryEpoch++;
    _discoveryFlight = null;
    _token = token;
    _refreshToken = refreshToken;
    _account = account != null ? Map<String, dynamic>.from(account) : null;
    if (staffRoles != null) {
      _staffRoles = List<String>.unmodifiable(staffRoles);
      _hasDiscoveredStaff = true;
    } else if (account != null && account['staff_roles'] is Iterable) {
      _staffRoles = List<String>.unmodifiable(
        (account['staff_roles'] as Iterable).map((e) => e.toString()),
      );
      _hasDiscoveredStaff = true;
    } else {
      _staffRoles = const [];
      _hasDiscoveredStaff = false;
    }
    _isOffline = isOffline;
    changes.changed();
  }

  static String _generateRequestId() {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static Future<http.Response> _sendPost({
    required Uri uri,
    required Map<String, String> headers,
    required String body,
  }) async {
    final client = httpClient;
    if (client != null) {
      final request = http.Request('POST', uri);
      request.headers.addAll(headers);
      request.body = body;
      final streamedResponse = await client.send(request);
      return http.Response.fromStream(streamedResponse);
    }
    return http.post(uri, headers: headers, body: body);
  }

  static Future<Map<String, dynamic>> _postToFunction(
    String function,
    Map<String, dynamic> body, {
    String? token,
  }) {
    return readResponse(() => _sendPost(
          uri: Uri.parse('${SupabaseConfig.url}/functions/v1/$function'),
          headers: {
            'Content-Type': 'application/json',
            'apikey': SupabaseConfig.publishableKey,
            if (token != null) 'Authorization': 'Bearer $token',
          },
          body: jsonEncode(body),
        ).timeout(const Duration(seconds: 20)));
  }

  static Future<Map<String, dynamic>> authenticatedRequest(
    String action,
    Map<String, dynamic> payload, {
    String function = 'educonnect-auth',
  }) async {
    if (_token == null && _refreshToken != null) {
      try {
        await refresh();
      } on AuthOfflineFailure {
        // Continue with current credentials if offline
      } catch (_) {
        // Refresh failure handled inside refresh()
      }
    }

    final token = _token;
    if (token == null) {
      throw const AuthFailure('Entre novamente para continuar.');
    }

    try {
      return await _postToFunction(
        function,
        {'action': action, ...payload},
        token: token,
      );
    } on AuthFailure catch (e) {
      if (e.statusCode == 401 ||
          e.errorCode == 'session_expired' ||
          e.message.contains('expirada') ||
          e.message.contains('expired')) {
        if (_refreshToken != null) {
          try {
            // Another request may already have rotated this access token.
            if (_token == token) await refresh();
            final refreshedToken = _token;
            if (refreshedToken != null) {
              return await _postToFunction(
                function,
                {'action': action, ...payload},
                token: refreshedToken,
              );
            }
          } on AuthOfflineFailure {
            rethrow;
          } catch (_) {
            rethrow;
          }
        }
      }
      rethrow;
    }
  }

  static Future<Map<String, dynamic>> _request(
    String action,
    Map<String, dynamic> payload, {
    bool authenticated = false,
  }) async {
    if (authenticated) {
      return authenticatedRequest(action, payload);
    }
    return _postToFunction('educonnect-auth', {'action': action, ...payload});
  }

  static Future<Map<String, dynamic>> readResponse(
      Future<http.Response> Function() request) async {
    late final http.Response response;
    try {
      response = await request();
    } on SocketException {
      throw const AuthOfflineFailure(
          'Não foi possível conectar ao serviço. Verifique a conexão e tente novamente.');
    } on TimeoutException {
      throw const AuthOfflineFailure(
          'O serviço demorou a responder. Tente novamente.');
    } on http.ClientException {
      throw const AuthOfflineFailure(
          'Falha na comunicação com o serviço. Tente novamente.');
    }

    Map<String, dynamic> result;
    try {
      result = jsonDecode(response.body) as Map<String, dynamic>;
    } on FormatException {
      throw const AuthFailure('Resposta inválida do serviço. Tente mais tarde.');
    } on TypeError {
      throw const AuthFailure('Resposta inválida do serviço. Tente mais tarde.');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final errorMsg = result['error'] is String
          ? result['error'] as String
          : 'Serviço indisponível. Tente mais tarde.';
      final errorCode = result['error_code'] is String
          ? result['error_code'] as String
          : null;
      throw AuthFailure(errorMsg, errorCode: errorCode, statusCode: response.statusCode);
    }
    return result;
  }

  static Future<void> _accept(Map<String, dynamic> result) async {
    final token = result['token'] ?? result['session_token'];
    final account = result['account'];
    final refreshToken = result['refresh_token'];
    final expiresAt = result['expires_at'];
    final refreshExpiresAt = result['refresh_expires_at'];
    final sessionExpiresAt = result['session_expires_at'];

    if (token is! String || token.isEmpty || account is! Map) {
      throw const AuthFailure('Resposta de autenticação inválida.');
    }

    await vault.write(key: _sessionKey, value: token);
    _token = token;

    if (refreshToken is String && refreshToken.isNotEmpty) {
      await vault.write(key: _refreshTokenKey, value: refreshToken);
      _refreshToken = refreshToken;
    }

    if (expiresAt is String) {
      await vault.write(key: _expiresAtKey, value: expiresAt);
    }
    if (refreshExpiresAt is String) {
      await vault.write(key: _refreshExpiresAtKey, value: refreshExpiresAt);
    }
    if (sessionExpiresAt is String) {
      await vault.write(key: _sessionExpiresAtKey, value: sessionExpiresAt);
    }

    _account = Map<String, dynamic>.from(account);
    await vault.write(key: _accountKey, value: jsonEncode(_account));
    _isOffline = false;
    changes.changed();
  }

  static Future<void>? _refreshFlight;

  static Future<void> refresh() {
    if (_signOutFlight != null) {
      return Future<void>.error(
          const AuthFailure('Sessão encerrando. Entre novamente.'));
    }
    return _refreshFlight ??= _refreshOnce().whenComplete(() {
      _refreshFlight = null;
    });
  }

  static Future<void> _refreshOnce() async {
    final rToken = _refreshToken ?? await vault.read(key: _refreshTokenKey);
    if (rToken == null || rToken.isEmpty) {
      throw const AuthFailure('Sessão expirada. Entre novamente.');
    }

    // A timeout may hide a committed rotation. SQL only replays the response
    // when the consumed refresh token is retried with its original request ID.
    final requestId =
        await vault.read(key: _requestIdKey) ?? _generateRequestId();
    await vault.write(key: _requestIdKey, value: requestId);

    try {
      final result = await _request('refresh', {
        'refresh_token': rToken,
        'request_id': requestId,
      });
      await _accept(result);
      await vault.delete(key: _requestIdKey);
    } on AuthFailure catch (e) {
      if (e.isOffline) {
        _isOffline = true;
        changes.changed();
        throw AuthOfflineFailure(e.message);
      }
      await _signOutNow();
      rethrow;
    } catch (_) {
      _isOffline = true;
      changes.changed();
      throw const AuthOfflineFailure();
    }
  }

  static Future<void> activate({
    required String identifier,
    required String verificationCode,
    required String password,
  }) async {
    if (password.length < 12 || utf8.encode(password).length > 72) {
      throw const AuthFailure('Crie uma senha de 12 a 72 bytes.');
    }
    if (!RegExp(r'^[0-9]{4}$').hasMatch(verificationCode.trim())) {
      throw const AuthFailure(
          'Digite o código de 4 dígitos enviado no convite.');
    }
    await _accept(await _request('activate', {
      'identifier': identifier.trim(),
      'code': verificationCode.trim(),
      'password': password,
    }));
    try {
      await discoverStaffRoles();
    } catch (_) {}
  }

  static Future<void> requestPasswordRecovery(String identifier) async {
    final trimmed = identifier.trim();
    if (trimmed.isEmpty) {
      throw const AuthFailure('Informe seu usuário, e-mail ou matrícula.');
    }
    final result = await _postToFunction(
      'educonnect-auth',
      {
        'action': 'recovery_request',
        'identifier': trimmed,
      },
    );
    if (result['accepted'] != true) {
      throw const AuthFailure('Resposta inválida do serviço de recuperação.');
    }
  }

  static Future<String> verifyPasswordRecovery({
    required String identifier,
    required String code,
  }) async {
    final trimmedId = identifier.trim();
    final trimmedCode = code.trim();
    if (trimmedId.isEmpty) {
      throw const AuthFailure('Informe seu usuário, e-mail ou matrícula.');
    }
    if (!RegExp(r'^\d{6}$').hasMatch(trimmedCode)) {
      throw const AuthFailure('Informe o código de 6 dígitos.');
    }
    final result = await _postToFunction(
      'educonnect-auth',
      {
        'action': 'recovery_verify',
        'identifier': trimmedId,
        'code': trimmedCode,
      },
    );
    final resetToken = result['reset_token'];
    if (resetToken is! String || resetToken.isEmpty) {
      throw const AuthFailure('Código inválido ou expirado.');
    }
    return resetToken;
  }

  static Future<void> resetPassword({
    required String resetToken,
    required String newPassword,
  }) async {
    final trimmedToken = resetToken.trim();
    if (trimmedToken.isEmpty) {
      throw const AuthFailure('Token de redefinição inválido.');
    }
    if (newPassword.runes.length < 12) {
      throw const AuthFailure('A nova senha deve ter pelo menos 12 caracteres.');
    }
    if (utf8.encode(newPassword).length > 72) {
      throw const AuthFailure(
          'A senha excede o limite de 72 bytes. Reduza o tamanho.');
    }
    final result = await _postToFunction(
      'educonnect-auth',
      {
        'action': 'recovery_reset',
        'reset_token': trimmedToken,
        'password': newPassword,
      },
    );
    if (result['ok'] != true) {
      throw const AuthFailure('Não foi possível redefinir a senha.');
    }
  }

  static Future<void> signIn({
    required String identifier,
    required String password,
  }) async {
    await _accept(await _request('login', {
      'identifier': identifier.trim(),
      'password': password,
      'persist': true,
    }));
    try {
      await discoverStaffRoles();
    } catch (_) {}
  }

  static Future<void> restore({bool rethrowOfflineErrors = false}) async {
    _token = await vault.read(key: _sessionKey);
    _refreshToken = await vault.read(key: _refreshTokenKey);

    final cachedAccountStr = await vault.read(key: _accountKey);
    if (cachedAccountStr != null && cachedAccountStr.isNotEmpty) {
      try {
        _account = jsonDecode(cachedAccountStr) as Map<String, dynamic>;
      } catch (_) {}
    }

    if (_token == null && _refreshToken == null) {
      _account = null;
      _staffRoles = const [];
      _isOffline = false;
      return;
    }

    try {
      final result = await _request('me', {}, authenticated: true);
      final account = result['account'];
      if (account is! Map) throw const AuthFailure('Sessão inválida.');
      _account = Map<String, dynamic>.from(account);
      await vault.write(key: _accountKey, value: jsonEncode(_account));
      _isOffline = false;
      changes.changed();
      try {
        await discoverStaffRoles();
      } catch (_) {}
    } on AuthFailure catch (e) {
      if (e.isOffline) {
        // Network / timeout failure: keep token and enter offline state
        _isOffline = true;
        _staffRoles = const [];
        changes.changed();
        if (rethrowOfflineErrors) throw AuthOfflineFailure(e.message);
        return;
      }

      // If access expired/invalid but refresh token exists, try refreshing
      if (_refreshToken != null) {
        try {
          await refresh();
          try {
            await discoverStaffRoles();
          } catch (_) {}
          return;
        } on AuthOfflineFailure {
          _isOffline = true;
          _staffRoles = const [];
          changes.changed();
          if (rethrowOfflineErrors) throw const AuthOfflineFailure();
          return;
        } catch (_) {
          await signOut();
          if (rethrowOfflineErrors) rethrow;
          return;
        }
      }

      // Definitive failure without refresh token
      await signOut();
      if (rethrowOfflineErrors) rethrow;
    } catch (_) {
      _isOffline = true;
      _staffRoles = const [];
      changes.changed();
      if (rethrowOfflineErrors) throw const AuthOfflineFailure();
    }
  }

  static Future<Map<String, dynamic>> createStudent({
    required String name,
    required String username,
    required String email,
  }) {
    if (!isAdmin) throw const AuthFailure('Acesso restrito ao administrador.');
    return _request(
        'create_student',
        {
          'name': name.trim(),
          'username': username.trim(),
          'email': email.trim(),
        },
        authenticated: true);
  }

  static Future<List<Map<String, dynamic>>> listRooms() async {
    final result = await _request('list_rooms', {}, authenticated: true);
    final rooms = result['rooms'];
    if (rooms is! List) throw const AuthFailure('Resposta de turmas inválida.');
    try {
      return rooms
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
    } catch (_) {
      throw const AuthFailure('Resposta de turmas inválida.');
    }
  }

  static Future<Map<String, dynamic>> createRoom(String name) async {
    if (!isDeveloper) {
      throw const AuthFailure('Acesso restrito ao desenvolvedor.');
    }
    final result = await _request('create_room', {'name': name.trim()},
        authenticated: true);
    return Map<String, dynamic>.from(result['room'] as Map);
  }

  static Future<Map<String, dynamic>> upsertMember({
    required String roomId,
    required String accountId,
    required String role,
  }) async {
    if (!isAdmin && !isDeveloper) throw const AuthFailure('Acesso restrito.');
    final result = await _request(
        'upsert_member',
        {
          'room_id': roomId,
          'account_id': accountId.trim(),
          'role': role,
        },
        authenticated: true);
    return Map<String, dynamic>.from(result['member'] as Map);
  }

  static Future<Map<String, dynamic>> createSubject({
    required String roomId,
    required String name,
  }) async {
    final result = await _request(
        'create_subject',
        {
          'room_id': roomId,
          'name': name.trim(),
        },
        authenticated: true);
    return Map<String, dynamic>.from(result['subject'] as Map);
  }

  static Future<Map<String, dynamic>> updateSubject({
    required String subjectId,
    required String name,
  }) async {
    final result = await _request(
        'update_subject',
        {
          'subject_id': subjectId,
          'name': name.trim(),
        },
        authenticated: true);
    return Map<String, dynamic>.from(result['subject'] as Map);
  }

  static Future<void>? _signOutFlight;

  static Future<void> signOut() {
    return _signOutFlight ??= _signOutAfterRefresh().whenComplete(() {
      _signOutFlight = null;
    });
  }

  static Future<void> _signOutAfterRefresh() async {
    try {
      await _refreshFlight;
    } catch (_) {
      // Failed/offline refresh must not prevent local logout.
    }
    await _signOutNow();
  }

  static Future<void> _signOutNow() async {
    final token = _token;
    final rToken = _refreshToken;
    if (token != null || rToken != null) {
      try {
        await _postToFunction(
          'educonnect-auth',
          {
            'action': 'logout',
            if (rToken != null) 'refresh_token': rToken,
          },
          token: token,
        );
      } catch (_) {
        // Offline or server error: continue with local wipe
      }
    }

    _token = null;
    _refreshToken = null;
    _account = null;
    _staffRoles = const [];
    _isOffline = false;
    _discoveryEpoch++;
    _discoveryFlight = null;

    await vault.delete(key: _sessionKey);
    await vault.delete(key: _refreshTokenKey);
    await vault.delete(key: _accountKey);
    await vault.delete(key: _requestIdKey);
    await vault.delete(key: _expiresAtKey);
    await vault.delete(key: _refreshExpiresAtKey);
    await vault.delete(key: _sessionExpiresAtKey);

    changes.changed();
  }
}

class AuthChanges extends ChangeNotifier {
  void changed() => notifyListeners();
}

class AuthFailure implements Exception {
  const AuthFailure(
    this.message, {
    this.isOffline = false,
    this.errorCode,
    this.statusCode,
  });
  final String message;
  final bool isOffline;
  final String? errorCode;
  final int? statusCode;

  @override
  String toString() => message;
}

class AuthOfflineFailure extends AuthFailure {
  const AuthOfflineFailure([
    super.message =
        'Não foi possível conectar ao serviço. Verifique a conexão e tente novamente.',
  ]) : super(isOffline: true);
}
