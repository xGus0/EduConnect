import 'package:educonnect/services/app_version.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> fixture() => {
  'version': '1.0.6',
  'build_number': 7,
  'apk_file_name': 'educonnect-1.0.6.apk',
  'download_url': 'https://github.com/xGus0/educonnect-releases/releases/download/v1.0.6/educonnect-1.0.6.apk',
  'sha256': 'a' * 64,
  'size_bytes': 1024,
  'size_mb': 1024 / (1024 * 1024),
};

void main() {
  test('a missing digest is not a verified release', () {
    final data = fixture()..remove('sha256');
    expect(AppVersionInfo.fromJson(data).isValid, isFalse);
  });
  test('another GitHub repository cannot distribute this app', () {
    final data = fixture()..['download_url'] = 'https://github.com/attacker/app/releases/download/v1.0.6/educonnect-1.0.6.apk';
    expect(AppVersionInfo.fromJson(data).isValid, isFalse);
  });
  test('GitHub subdomains are not approved release origins', () {
    final data = fixture()..['download_url'] = 'https://attacker.github.com/xGus0/educonnect-releases/releases/download/v1.0.6/educonnect-1.0.6.apk';
    expect(AppVersionInfo.fromJson(data).isValid, isFalse);
  });
  test('version tag must match manifest version literally', () {
    final data = fixture()..['download_url'] = 'https://github.com/xGus0/educonnect-releases/releases/download/v9.0.0/educonnect-1.0.6.apk';
    expect(AppVersionInfo.fromJson(data).isValid, isFalse);
  });
  test('whitespace in identifiers is rejected rather than repaired', () {
    final data = fixture()..['version'] = ' 1.0.6';
    expect(AppVersionInfo.fromJson(data).isValid, isFalse);
  });
  test('valid dedicated release manifest is accepted', () {
    expect(AppVersionInfo.fromJson(fixture()).isValid, isTrue);
  });
  test('valid canonical release manifest from xGus0/EduConnect is accepted', () {
    final data = fixture()
      ..['download_url'] =
          'https://github.com/xGus0/EduConnect/releases/download/v1.0.6/educonnect-1.0.6.apk';
    expect(AppVersionInfo.fromJson(data).isValid, isTrue);
  });
  test('arbitrary owner or repository on GitHub is rejected', () {
    final data1 = fixture()
      ..['download_url'] =
          'https://github.com/xGus0/some-other-repo/releases/download/v1.0.6/educonnect-1.0.6.apk';
    expect(AppVersionInfo.fromJson(data1).isValid, isFalse);

    final data2 = fixture()
      ..['download_url'] =
          'https://github.com/other-user/EduConnect/releases/download/v1.0.6/educonnect-1.0.6.apk';
    expect(AppVersionInfo.fromJson(data2).isValid, isFalse);
  });
  test('tag mismatch on canonical URL is rejected', () {
    final data = fixture()
      ..['download_url'] =
          'https://github.com/xGus0/EduConnect/releases/download/v9.0.0/educonnect-1.0.6.apk';
    expect(AppVersionInfo.fromJson(data).isValid, isFalse);
  });
  test('filename mismatch on canonical URL is rejected', () {
    final data = fixture()
      ..['download_url'] =
          'https://github.com/xGus0/EduConnect/releases/download/v1.0.6/other.apk';
    expect(AppVersionInfo.fromJson(data).isValid, isFalse);
  });
  test('query parameters or fragments on canonical URL are rejected', () {
    final data1 = fixture()
      ..['download_url'] =
          'https://github.com/xGus0/EduConnect/releases/download/v1.0.6/educonnect-1.0.6.apk?token=evil';
    expect(AppVersionInfo.fromJson(data1).isValid, isFalse);

    final data2 = fixture()
      ..['download_url'] =
          'https://github.com/xGus0/EduConnect/releases/download/v1.0.6/educonnect-1.0.6.apk#fragment';
    expect(AppVersionInfo.fromJson(data2).isValid, isFalse);
  });
}
