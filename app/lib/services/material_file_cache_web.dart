import 'dart:typed_data';

class MaterialFileCache {
  static final _entries = <String, (Uint8List, DateTime, String)>{};
  static const _quota = 20 * 1024 * 1024;
  static String _key(String a, String r, String m, int v) => '$a/$r/$m/$v';

  static Future<Uint8List?> read(String account, String room, String material, int version, String mime, int? size) async {
    final key = _key(account, room, material, version);
    final entry = _entries.remove(key);
    if (entry == null) return null;
    if (entry.$3 != mime || (size != null && entry.$1.length != size)) return null;
    _entries[key] = (entry.$1, DateTime.now(), mime);
    return entry.$1;
  }

  static Future<void> write(String account, String room, String material, int version, String mime, Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > 10485760) return;
    final key = _key(account, room, material, version);
    _entries.remove(key);
    _entries[key] = (bytes, DateTime.now(), mime);
    var size = _entries.values.fold<int>(0, (sum, entry) => sum + entry.$1.length);
    while (size > _quota && _entries.isNotEmpty) {
      final oldest = _entries.keys.first;
      size -= _entries.remove(oldest)!.$1.length;
    }
  }

  static Future<void> clearAccount(String account) async {
    _entries.removeWhere((key, _) => key.startsWith('$account/'));
  }
}
