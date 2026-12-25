import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'supabase_config.dart';

class StudentRegistrationException implements Exception {
  final String message;
  final int? statusCode;

  const StudentRegistrationException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class RegistrationResult {
  final bool ok;
  final bool pending;

  const RegistrationResult({
    required this.ok,
    required this.pending,
  });
}

class StudentRegistrationService {
  final String baseUrl;
  final String apiKey;
  final http.Client? _httpClient;

  static final RegExp _usernameRegex = RegExp(r'^[A-Za-z][A-Za-z0-9_.]{2,39}$');
  static final RegExp _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  StudentRegistrationService({
    String? baseUrl,
    String? apiKey,
    http.Client? httpClient,
  })  : baseUrl = (baseUrl ?? SupabaseConfig.url).replaceAll(RegExp(r'/+$'), ''),
        apiKey = apiKey ?? SupabaseConfig.publishableKey,
        _httpClient = httpClient;

  http.Client get _client => _httpClient ?? http.Client();

  void validate({
    required String fullName,
    required String username,
    required String institutionalId,
    required String email,
    required String password,
  }) {
    final trimmedName = fullName.trim();
    if (trimmedName.isEmpty) {
      throw const StudentRegistrationException('Informe seu nome completo.');
    }
    if (trimmedName.length > 160) {
      throw const StudentRegistrationException(
          'Nome completo deve ter no máximo 160 caracteres.');
    }

    final trimmedUsername = username.trim();
    if (trimmedUsername.isEmpty || !_usernameRegex.hasMatch(trimmedUsername)) {
      throw const StudentRegistrationException(
        'Nome de usuário deve ter de 3 a 40 caracteres e começar com uma letra sem acento. Use apenas letras sem acentos, números, ponto (.) ou underline (_), sem espaços ou ç.',
      );
    }

    final trimmedInstId = institutionalId.trim();
    if (trimmedInstId.isEmpty) {
      throw const StudentRegistrationException('Informe a matrícula institucional.');
    }
    if (trimmedInstId.length > 64) {
      throw const StudentRegistrationException(
          'Matrícula institucional deve ter no máximo 64 caracteres.');
    }

    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty || trimmedEmail.length > 254 || !_emailRegex.hasMatch(trimmedEmail)) {
      throw const StudentRegistrationException('Informe um e-mail válido.');
    }

    if (password.length < 12) {
      throw const StudentRegistrationException(
          'A senha deve ter no mínimo 12 caracteres.');
    }
    final passwordBytes = utf8.encode(password).length;
    if (passwordBytes > 72) {
      throw const StudentRegistrationException(
          'A senha excede o limite de 72 bytes UTF-8.');
    }
  }

  Future<RegistrationResult> register({
    required String fullName,
    required String username,
    required String institutionalId,
    required String email,
    required String password,
  }) async {
    // 1. Client-side boundary validation
    validate(
      fullName: fullName,
      username: username,
      institutionalId: institutionalId,
      email: email,
      password: password,
    );

    final url = Uri.parse('$baseUrl/functions/v1/educonnect-staff');
    final payload = jsonEncode({
      'action': 'register',
      'full_name': fullName.trim(),
      'username': username.trim(),
      'institutional_id': institutionalId.trim(),
      'email': email.trim(),
      'password': password,
    });

    final headers = {
      'apikey': apiKey,
      'Content-Type': 'application/json; charset=utf-8',
    };

    final client = _client;
    final bool shouldCloseClient = _httpClient == null;

    try {
      final response = await client
          .post(url, headers: headers, body: payload)
          .timeout(const Duration(seconds: 15));

      Map<String, dynamic>? decoded;
      try {
        final parsed = jsonDecode(response.body);
        if (parsed is Map<String, dynamic>) {
          decoded = parsed;
        }
      } catch (_) {
        decoded = null;
      }

      if (response.statusCode == 200) {
        if (decoded != null && decoded['ok'] == true && decoded['pending'] == true) {
          return const RegistrationResult(ok: true, pending: true);
        }
        throw const StudentRegistrationException(
          'Resposta inválida do servidor. Tente novamente mais tarde.',
          statusCode: 200,
        );
      }

      final errorMsg = decoded?['error']?.toString();
      if (response.statusCode == 429) {
        throw StudentRegistrationException(
          errorMsg ?? 'Limite de tentativas excedido. Tente novamente mais tarde.',
          statusCode: 429,
        );
      }

      if (response.statusCode == 400) {
        throw StudentRegistrationException(
          errorMsg ?? 'Dados de cadastro inválidos.',
          statusCode: 400,
        );
      }

      throw StudentRegistrationException(
        errorMsg ?? 'Não foi possível processar o cadastro.',
        statusCode: response.statusCode,
      );
    } on StudentRegistrationException {
      rethrow;
    } on SocketException {
      throw const StudentRegistrationException(
        'Falha de conexão com o servidor. Verifique a internet e tente novamente.',
      );
    } on http.ClientException {
      throw const StudentRegistrationException(
        'Falha de conexão com o servidor. Verifique a internet e tente novamente.',
      );
    } on TimeoutException {
      throw const StudentRegistrationException(
        'Tempo limite esgotado ao contatar o servidor. Tente novamente.',
      );
    } catch (e) {
      throw StudentRegistrationException(
        'Erro inesperado ao realizar cadastro: $e',
      );
    } finally {
      if (shouldCloseClient) {
        client.close();
      }
    }
  }
}
