import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';

class MaterialFileCache {
  static const _ttl = Duration(days: 7);
  static const _quota = 100 * 1024 * 1024;
  static final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
  static final _accountId = RegExp(r'^[0-9]{14}$');
  static Directory? _root;

  static Future<Directory> _directory() async {
    return _root ??= Directory('${(await getApplicationSupportDirectory()).path}/material_cache');
  }

  static String? _key(String account, String room, String material, int version) {
    if (!_accountId.hasMatch(account) || !_uuid.hasMatch(room) || !_uuid.hasMatch(material) || version < 0) return null;
    return '$account/$room/$material/$version';
  }

  static Future<Uint8List?> read(String account, String room, String material, int version, String mime, int? size) async {
    final key = _key(account, room, material, version);
    if (key == null) return null;
    try {
      final dir = Directory('${(await _directory()).path}/$key');
      final manifest = jsonDecode(await File('${dir.path}/manifest.json').readAsString()) as Map<String, dynamic>;
      final fetched = DateTime.parse(manifest['fetched_at'] as String);
      if (DateTime.now().toUtc().difference(fetched) > _ttl || manifest['mime_type'] != mime ||
          (size != null && manifest['size'] != size)) { await dir.delete(recursive: true); return null; }
      final bytes = await File('${dir.path}/content').readAsBytes();
      if (bytes.isEmpty || bytes.length > 10485760 || bytes.length != manifest['size'] ||
          (size != null && bytes.length != size)) { await dir.delete(recursive: true); return null; }
      manifest['last_access_at'] = DateTime.now().toUtc().toIso8601String();
      await File('${dir.path}/manifest.json').writeAsString(jsonEncode(manifest), flush: true);
      return bytes;
    } catch (_) { return null; }
  }

  static Future<void> write(String account, String room, String material, int version, String mime, Uint8List bytes) async {
    final key = _key(account, room, material, version);
    if (key == null || bytes.isEmpty || bytes.length > 10485760) return;
    try {
      final root = await _directory();
      final dir = Directory('${root.path}/$key');
      await dir.create(recursive: true);
      final part = File('${dir.path}/content.part');
      await part.writeAsBytes(bytes, flush: true);
      await part.rename('${dir.path}/content');
      final now = DateTime.now().toUtc().toIso8601String();
      await File('${dir.path}/manifest.json').writeAsString(jsonEncode({
        'mime_type': mime, 'size': bytes.length, 'fetched_at': now, 'last_access_at': now, 'version': version,
      }), flush: true);
      await _evict(root, account);
    } catch (_) { /* Cache is best effort; never claim offline availability. */ }
  }

  static Future<void> _evict(Directory root, String account) async {
    final accountDir = Directory('${root.path}/$account');
    if (!await accountDir.exists()) return;
    final entries = <(File, int, DateTime)>[];
    await for (final entity in accountDir.list(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('manifest.json')) continue;
      try {
        final data = jsonDecode(await entity.readAsString()) as Map<String, dynamic>;
        final file = File('${entity.parent.path}/content');
        entries.add((file, await file.length(), DateTime.parse(data['last_access_at'] as String)));
      } catch (_) { await entity.parent.delete(recursive: true); }
    }
    entries.sort((a, b) => a.$3.compareTo(b.$3));
    var total = entries.fold<int>(0, (sum, e) => sum + e.$2);
    for (final entry in entries) {
      if (total <= _quota) break;
      await entry.$1.parent.delete(recursive: true);
      total -= entry.$2;
    }
  }

  static Future<void> clearAccount(String account) async {
    if (!_accountId.hasMatch(account)) return;
    final dir = Directory('${(await _directory()).path}/$account');
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}
