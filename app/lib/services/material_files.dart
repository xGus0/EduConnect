import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_auth.dart';
import 'material_file_cache.dart';
import 'supabase_config.dart';

class MaterialFileRef {
  const MaterialFileRef({required this.materialId, required this.roomId, required this.subjectId,
    this.accountId, this.version = 0, this.storageBucket, this.storagePath, this.legacyUrl,
    this.mimeType, this.fileSizeBytes, this.fileName});
  final String materialId, roomId, subjectId;
  final String? accountId, storageBucket, storagePath, legacyUrl, mimeType, fileName;
  final int version;
  final int? fileSizeBytes;
  static const allowedBuckets = {'materiais', 'atividades'};
  // ponytail: bucket list is static; add dynamic bucket capabilities when multi-tenant storage arrives.
  bool get isPrivate => allowedBuckets.contains(storageBucket) && storagePath != null && storagePath!.isNotEmpty;
}

class LoadedMaterialFile {
  const LoadedMaterialFile(this.bytes, this.mimeType, this.fileName, {this.fromCache = false});
  final Uint8List bytes;
  final String mimeType, fileName;
  final bool fromCache;
}

class MaterialFileException implements Exception {
  const MaterialFileException(this.message);
  final String message;
  @override String toString() => message;
}

class MaterialFiles {
  MaterialFiles._();
  static const maxBytes = 10485760;
  static const types = <String, String>{
    'pdf': 'application/pdf',
    'png': 'image/png',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'webp': 'image/webp',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'odt': 'application/vnd.oasis.opendocument.text',
    'txt': 'text/plain',
    'md': 'text/plain',
  };
  static final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
  @visibleForTesting
  static http.Client? httpClient;
  static http.Client get _client => httpClient ?? AppAuth.httpClient ?? _defaultClient;
  static final _defaultClient = http.Client();

  static String requestId() {
    final rand = Random.secure();
    return List.generate(32, (_) => rand.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  static String safeName(String name) {
    if (name.isEmpty || name.length > 180 || RegExp(r'[/\\\x00-\x1f\x7f]').hasMatch(name) || !name.contains('.')) {
      throw const MaterialFileException('Nome de arquivo inválido.');
    }
    return name;
  }

  static String? detect(Uint8List bytes) {
    if (bytes.length >= 5 && String.fromCharCodes(bytes.take(5)) == '%PDF-') return 'application/pdf';
    if (bytes.length >= 8 && listEquals(bytes.take(8).toList(), [137,80,78,71,13,10,26,10])) return 'image/png';
    if (bytes.length >= 3 && bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255) return 'image/jpeg';
    if (bytes.length >= 12 && String.fromCharCodes(bytes.take(4)) == 'RIFF' &&
        String.fromCharCodes(bytes.skip(8).take(4)) == 'WEBP') { return 'image/webp'; }
    // ZIP-based: DOCX, PPTX, XLSX, ODT
    if (bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4B && bytes[2] == 0x03 && bytes[3] == 0x04) {
      try {
        final dir = ZipDirectory();
        dir.read(InputMemoryStream(bytes));
        if (dir.fileHeaders.isEmpty || dir.fileHeaders.length > 2000) {
          return null;
        }

        final names = <String>{};
        int totalUncompressed = 0;
        ZipFileHeader? odtMimeHeader;

        for (final h in dir.fileHeaders) {
          final n = h.filename;
          if (n.contains('../') || n.contains(r'..\') || n.startsWith('/') || n.startsWith(r'\') || n.contains('\x00')) {
            return null;
          }
          if (!names.add(n)) {
            return null;
          }
          if (h.uncompressedSize > 12 * 1024 * 1024) {
            return null;
          }
          totalUncompressed += h.uncompressedSize;
          if (totalUncompressed > 12 * 1024 * 1024) {
            return null;
          }
          if (n == 'mimetype') {
            odtMimeHeader = h;
          }
        }

        if (odtMimeHeader != null) {
          if (odtMimeHeader.uncompressedSize > 100) return null;
          final archive = ZipDecoder().decodeBytes(bytes, verify: false);
          final mimeEntry = archive.findFile('mimetype');
          if (mimeEntry != null) {
            final content = utf8.decode(mimeEntry.content as List<int>, allowMalformed: true).trim();
            if (content == 'application/vnd.oasis.opendocument.text') {
              return 'application/vnd.oasis.opendocument.text';
            }
          }
        }

        if (names.contains('word/document.xml')) {
          return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
        }
        if (names.contains('ppt/presentation.xml')) {
          return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
        }
        if (names.contains('xl/workbook.xml')) {
          return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
        }
      } catch (_) {
        return null;
      }
      return null;
    }
    // Plain text / Markdown
    if (bytes.isNotEmpty && !bytes.take(4096).contains(0)) {
      try {
        utf8.decode(bytes, allowMalformed: false);
        return 'text/plain';
      } catch (_) {
        if (!bytes.any((b) => b == 0 || (b < 9 && b != 7) || (b > 13 && b < 32 && b != 27))) {
          return 'text/plain';
        }
      }
    }
    return null;
  }

  static Future<({Uint8List bytes, String name, String mime})> prepareFile(XFile file) async {
    final name = safeName(file.name);
    final mime = types[name.split('.').last.toLowerCase()];
    if (mime == null) throw const MaterialFileException('Formato não suportado. Use PDF, imagem, DOCX, PPTX, XLSX, ODT ou TXT.');
    final size = await file.length();
    if (size < 1 || size > maxBytes) throw const MaterialFileException('Escolha um arquivo de até 10 MiB.');
    final bytes = await file.readAsBytes();
    if (bytes.length != size || detect(bytes) != mime) throw const MaterialFileException('Arquivo alterado ou formato inválido.');
    return (bytes: bytes, name: name, mime: mime);
  }

  static Future<Map<String, dynamic>> _request(String action, Map<String, dynamic> payload) =>
    AppAuth.authenticatedRequest(action, payload, function: 'educonnect-academic');

  static Future<Map<String, dynamic>> capabilities(String roomId, String subjectId) async {
    final result = await _request('list_materials', {'room_id': roomId, 'subject_id': subjectId,
      'query': '', 'limit': 1, 'cursor': null, 'include_archived': false});
    final caps = result['capabilities'];
    if (caps is! Map) throw const MaterialFileException('Permissões indisponíveis.');
    return Map<String, dynamic>.from(caps);
  }

  static Future<List<Map<String, dynamic>>> list(String roomId, String subjectId) async {
    final rows = <Map<String, dynamic>>[];
    String? cursor;
    final visited = <String>{};
    do {
      final result = await _request('list_materials', {'room_id': roomId, 'subject_id': subjectId,
        'query': '', 'limit': 50, 'cursor': cursor, 'include_archived': false});
      final items = result['materials'];
      if (items is! List || result['capabilities'] is! Map) throw const MaterialFileException('Lista de materiais inválida.');
      for (final item in items) {
        if (item is! Map || item['room_id'] != roomId || item['subject_id'] != subjectId) {
          throw const MaterialFileException('Resposta de materiais inválida.');
        }
        rows.add(Map<String, dynamic>.from(item));
      }
      cursor = result['next_cursor'] as String?;
      if (cursor != null && !visited.add(cursor)) throw const MaterialFileException('Paginação inválida.');
    } while (cursor != null);
    return rows;
  }

  /// Substitui o arquivo de um material existente (autorizado por
  /// `can_upload_documents`). A RPC exige `expected_version`, então a versão
  /// vem do próprio registro — nunca é inventada.
  static Future<Map<String, dynamic>> replaceFile({
    required String roomId,
    required String subjectId,
    required String materialId,
    required int expectedVersion,
    required String title,
    required String category,
    required XFile file,
    void Function(String phase)? onPhase,
  }) async {
    if (!_uuid.hasMatch(roomId) || !_uuid.hasMatch(subjectId) || !_uuid.hasMatch(materialId)) {
      throw const MaterialFileException('Turma, disciplina ou material inválido.');
    }
    if (title.trim().isEmpty || title.trim().length > 160) {
      throw const MaterialFileException('Informe um título de até 160 caracteres.');
    }
    if (!['pdf', 'slide', 'exercise', 'handout', 'other'].contains(category)) {
      throw const MaterialFileException('Categoria inválida.');
    }
    final caps = await capabilities(roomId, subjectId);
    if (caps['can_upload_documents'] != true) {
      throw const MaterialFileException('Você não tem permissão para alterar materiais.');
    }

    String? uploadId;
    var uploaded = false;
    var committed = false;
    final commitId = requestId();
    try {
      onPhase?.call('Validando arquivo');
      final selected = await prepareFile(file);
      onPhase?.call('Preparando upload');
      final prepared = await _request('prepare_material_upload', {
        'room_id': roomId,
        'subject_id': subjectId,
        'request_id': requestId(),
        'file_name': selected.name,
        'file_size_bytes': selected.bytes.length,
        'mime_type': selected.mime,
      });
      uploadId = prepared['upload_id'] as String?;
      final path = prepared['storage_path'] as String?;
      final token = prepared['token'] as String?;
      if (prepared['bucket'] != 'materiais' ||
          uploadId == null ||
          path == null ||
          token == null ||
          !path.startsWith('$roomId/$uploadId/original.')) {
        throw const MaterialFileException('Autorização de upload inválida.');
      }
      onPhase?.call('Enviando arquivo');
      await Supabase.instance.client.storage.from('materiais').uploadBinaryToSignedUrl(
            path,
            token,
            selected.bytes,
            FileOptions(contentType: selected.mime, upsert: false),
          );
      uploaded = true;

      final payload = {
        'room_id': roomId,
        'request_id': commitId,
        'expected_version': expectedVersion,
        'material': {
          'id': materialId,
          'subject_id': subjectId,
          'title': title.trim(),
          'description': '',
          'kind': selected.mime.startsWith('image/') ? 'image' : 'link',
          'category': category,
          'status': 'published',
          'text': null,
          'url': null,
          'upload_id': uploadId,
          'file_name': selected.name,
          'file_size_bytes': selected.bytes.length,
          'mime_type': selected.mime,
          'storage_path': path,
        },
      };
      onPhase?.call('Salvando material');
      Map<String, dynamic> response;
      try {
        response = await _request('upsert_material', payload);
      } on AuthOfflineFailure {
        response = await _request('upsert_material', payload);
      }
      final saved = response['material'];
      if (saved is! Map || saved['id'] != materialId) {
        throw const MaterialFileException('Servidor não confirmou a substituição.');
      }
      committed = true;
      return Map<String, dynamic>.from(saved);
    } catch (_) {
      if (uploadId != null && !uploaded && !committed) {
        try {
          await _request('abort_material_upload', {'room_id': roomId, 'upload_id': uploadId});
        } catch (_) {}
      }
      rethrow;
    }
  }

  /// Renomeia um material sem arquivo (link/texto). A RPC recusa edição de
  /// metadados quando existe `storage_path` — nesse caso a alteração é a
  /// substituição do arquivo, não um rename silencioso.
  static Future<Map<String, dynamic>> renameLink({
    required String roomId,
    required String subjectId,
    required String materialId,
    required int expectedVersion,
    required String title,
    required String category,
    String? url,
    String? text,
  }) async {
    if (!_uuid.hasMatch(roomId) || !_uuid.hasMatch(subjectId) || !_uuid.hasMatch(materialId)) {
      throw const MaterialFileException('Turma, disciplina ou material inválido.');
    }
    if (title.trim().isEmpty || title.trim().length > 160) {
      throw const MaterialFileException('Informe um título de até 160 caracteres.');
    }
    final caps = await capabilities(roomId, subjectId);
    if (caps['can_upload_documents'] != true) {
      throw const MaterialFileException('Você não tem permissão para alterar materiais.');
    }
    final response = await _request('upsert_material', {
      'room_id': roomId,
      'request_id': requestId(),
      'expected_version': expectedVersion,
      'material': {
        'id': materialId,
        'subject_id': subjectId,
        'title': title.trim(),
        'description': '',
        'kind': url != null ? 'link' : 'text',
        'category': category,
        'status': 'published',
        'url': url,
        'text': text,
      },
    });
    final saved = response['material'];
    if (saved is! Map || saved['id'] != materialId) {
      throw const MaterialFileException('Servidor não confirmou a alteração.');
    }
    return Map<String, dynamic>.from(saved);
  }

  /// Arquiva (remove da listagem) um material, preservando o histórico.
  static Future<void> archive({
    required String roomId,
    required String subjectId,
    required String materialId,
    required int expectedVersion,
  }) async {
    if (!_uuid.hasMatch(roomId) || !_uuid.hasMatch(subjectId) || !_uuid.hasMatch(materialId)) {
      throw const MaterialFileException('Turma, disciplina ou material inválido.');
    }
    final caps = await capabilities(roomId, subjectId);
    if (caps['can_upload_documents'] != true) {
      throw const MaterialFileException('Você não tem permissão para remover materiais.');
    }
    final response = await _request('archive_material', {
      'room_id': roomId,
      'subject_id': subjectId,
      'material_id': materialId,
      'expected_version': expectedVersion,
      'request_id': requestId(),
    });
    final saved = response['material'];
    if (saved is! Map || saved['id'] != materialId) {
      throw const MaterialFileException('Servidor não confirmou a remoção.');
    }
  }

  static Future<Map<String, dynamic>> create({required String roomId, required String subjectId,
    required String title, required String category, XFile? file, String? link,
    void Function(String phase)? onPhase}) async {
    if (!_uuid.hasMatch(roomId) || !_uuid.hasMatch(subjectId)) throw const MaterialFileException('Turma ou disciplina inválida.');
    if (title.trim().isEmpty || title.trim().length > 160) throw const MaterialFileException('Informe um título de até 160 caracteres.');
    if (!['pdf','slide','exercise','handout','other'].contains(category)) throw const MaterialFileException('Categoria inválida.');
    final caps = await capabilities(roomId, subjectId);
    if (caps['can_upload_documents'] != true) throw const MaterialFileException('Você não tem permissão para adicionar materiais.');
    String? uploadId;
    bool uploaded = false;
    bool committed = false;
    final commitId = requestId();
    try {
      final material = <String, dynamic>{'subject_id': subjectId, 'title': title.trim(),
        'description': '', 'category': category, 'status': 'published', 'text': null};
      if (file != null) {
        onPhase?.call('Validando arquivo');
        final selected = await prepareFile(file);
        onPhase?.call('Preparando upload');
        final prepared = await _request('prepare_material_upload', {'room_id': roomId,
          'subject_id': subjectId, 'request_id': requestId(), 'file_name': selected.name,
          'file_size_bytes': selected.bytes.length, 'mime_type': selected.mime});
        uploadId = prepared['upload_id'] as String?;
        final path = prepared['storage_path'] as String?;
        final token = prepared['token'] as String?;
        if (prepared['bucket'] != 'materiais' || uploadId == null || path == null || token == null ||
            !path.startsWith('$roomId/$uploadId/original.')) {
          throw const MaterialFileException('Autorização de upload inválida.');
        }
        onPhase?.call('Enviando arquivo');
        await Supabase.instance.client.storage.from('materiais').uploadBinaryToSignedUrl(path, token,
          selected.bytes, FileOptions(contentType: selected.mime, upsert: false));
        uploaded = true;
        material.addAll({'kind': selected.mime.startsWith('image/') ? 'image' : 'link',
          'url': null, 'upload_id': uploadId, 'file_name': selected.name,
          'file_size_bytes': selected.bytes.length, 'mime_type': selected.mime, 'storage_path': path});
      } else {
        final uri = Uri.tryParse(link?.trim() ?? '');
        if (uri == null || uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
          throw const MaterialFileException('Selecione um arquivo ou informe um link HTTPS válido.');
        }
        material.addAll({'kind': 'link', 'url': uri.toString()});
      }
      final payload = {'room_id': roomId, 'request_id': commitId, 'expected_version': null, 'material': material};
      onPhase?.call('Salvando material');
      Map<String, dynamic> response;
      try { response = await _request('upsert_material', payload); }
      on AuthOfflineFailure {
        // A resposta pode ter se perdido após o commit: repetir a mesma mutation idempotente.
        response = await _request('upsert_material', payload);
      }
      final saved = response['material'];
      if (saved is! Map || saved['id'] is! String || saved['room_id'] != roomId || saved['subject_id'] != subjectId) {
        throw const MaterialFileException('Servidor não confirmou o material.');
      }
      committed = true;
      return Map<String, dynamic>.from(saved);
    } catch (_) {
      // Uma falha de transporte após upload pode significar commit efetuado: não apagar objeto.
      if (uploadId != null && !uploaded && !committed) {
        try { await _request('abort_material_upload', {'room_id': roomId, 'upload_id': uploadId}); } catch (_) {}
      }
      rethrow;
    }
  }

  static Uri? validatedUrl(String? source) {
    final uri = Uri.tryParse(source ?? '');
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty ||
        (uri.host != Uri.parse(SupabaseConfig.url).host)) { return null; }
    return uri;
  }

  static Future<Uri> externalUri(MaterialFileRef ref) async {
    if (ref.isPrivate) {
      if (!_uuid.hasMatch(ref.roomId) || !_uuid.hasMatch(ref.materialId)) throw const MaterialFileException('Identidade do material inválida.');
      final result = await _request('material_file_url', {'room_id': ref.roomId, 'material_id': ref.materialId});
      final uri = validatedUrl(result['url'] as String?);
      if (uri == null) throw const MaterialFileException('Link autorizado inválido.');
      return uri;
    }
    if (ref.storageBucket != null || ref.storagePath != null) {
      throw const MaterialFileException('Arquivo original indisponível.');
    }
    return validatedUrl(ref.legacyUrl) ?? (throw const MaterialFileException('Arquivo original indisponível.'));
  }

  static Future<LoadedMaterialFile> load(MaterialFileRef ref, {bool refresh = false}) async {
    final account = AppAuth.currentId;
    if (account == null || (ref.accountId != null && ref.accountId != account)) {
      throw const MaterialFileException('Entre novamente para abrir o material.');
    }
    final pathForMime = ref.fileName ?? ref.storagePath ?? Uri.tryParse(ref.legacyUrl ?? '')?.path ?? '';
    final mime = ref.mimeType ?? types[pathForMime.split('.').last.toLowerCase()];
    if (mime == null || !types.containsValue(mime)) throw const MaterialFileException('Pré-visualização indisponível para este formato.');
    Uint8List? cached;
    if (ref.isPrivate && !refresh) {
      cached = await MaterialFileCache.read(account, ref.roomId, ref.materialId, ref.version, mime, ref.fileSizeBytes);
    }
    Uri uri;
    try {
      uri = await externalUri(ref); // Revalidar autorização antes de utilizar cache privado.
      if (cached != null) return LoadedMaterialFile(cached, mime, ref.fileName ?? 'material', fromCache: true);
    } on AuthOfflineFailure {
      if (cached != null && AppAuth.isSignedIn) return LoadedMaterialFile(cached, mime, ref.fileName ?? 'material', fromCache: true);
      rethrow;
    }
    http.StreamedResponse response;
    try {
      response = await _client.send(http.Request('GET', uri)..followRedirects = false).timeout(const Duration(seconds: 30));
      var hops = 0;
      while ([301,302,303,307,308].contains(response.statusCode) && hops++ < 3) {
        final location = response.headers['location'];
        final next = validatedUrl(location == null ? null : uri.resolve(location).toString());
        if (next == null) throw const MaterialFileException('Redirecionamento inseguro.');
        uri = next;
        response = await _client.send(http.Request('GET', uri)..followRedirects = false).timeout(const Duration(seconds: 30));
      }
      if (response.statusCode != 200) throw MaterialFileException('Download indisponível (${response.statusCode}).');
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.stream.timeout(const Duration(seconds: 30))) {
        builder.add(chunk);
        if (builder.length > maxBytes) throw const MaterialFileException('Arquivo maior que 10 MiB.');
      }
      final bytes = builder.takeBytes();
      if (bytes.isEmpty || (ref.fileSizeBytes != null && ref.fileSizeBytes != bytes.length) || detect(bytes) != mime) {
        throw const MaterialFileException('Arquivo inválido ou incompleto.');
      }
      if (ref.isPrivate && RegExp(r'^[0-9]{14}$').hasMatch(account)) {
        await MaterialFileCache.write(account, ref.roomId, ref.materialId, ref.version, mime, bytes);
      }
      return LoadedMaterialFile(bytes, mime, ref.fileName ?? 'material.${types.entries.firstWhere((e) => e.value == mime).key}');
    } on TimeoutException { throw const MaterialFileException('Tempo de download esgotado.'); }
  }

  static Future<void> clearAccount(String accountId) => MaterialFileCache.clearAccount(accountId);
}
