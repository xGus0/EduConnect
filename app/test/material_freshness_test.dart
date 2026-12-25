import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/services/room_catalog.dart';

void main() {
  test('successful empty server response overrides bundled materials', () async {
    var called = false;
    final materials = await RoomCatalog.materials('quim-bio-2', loadRemote: (id, name) async {
      called = true;
      return [];
    });
    expect(called, isTrue);
    expect(materials, isEmpty);
  });
  test('offline error preserves imported snapshot', () async {
    final materials = await RoomCatalog.materials('quim-bio-2', loadRemote: (id, name) async { throw StateError('offline'); });
    expect(materials, hasLength(4));
  });
}
