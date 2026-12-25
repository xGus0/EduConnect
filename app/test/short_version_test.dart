import 'package:educonnect/services/app_version.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('short releases sort numerically and by maturity', () {
    final ordered = [
      '1.0.6',
      '1.4a1',
      '1.4a2',
      '1.4b1',
      '1.4b10',
      '1.4rc1',
      '1.4',
      '1.5a1',
      '1.10'
    ];
    for (var i = 1; i < ordered.length; i++) {
      expect(AppVersion.compare(ordered[i], ordered[i - 1]), greaterThan(0),
          reason: '${ordered[i]} > ${ordered[i - 1]}');
    }
    expect(AppVersion.compare('1.4', '1.4.0'), 0);
    expect(AppVersion.compare('1.4b2', '1.4.0-beta.2'), 0);
    expect(AppVersion.compare('1.4+8', '1.4+9'), 0);
  });

  test('short prerelease manifests retain security validation', () {
    for (final version in ['1.4', '1.4a1', '1.4b2', '1.4rc1']) {
      final legacyInfo = AppVersionInfo.fromJson({
        'version': version,
        'build_number': 8,
        'apk_file_name': 'educonnect-$version.apk',
        'download_url':
            'https://github.com/xGus0/educonnect-releases/releases/download/v$version/educonnect-$version.apk',
        'sha256': 'a' * 64,
      });
      expect(legacyInfo.isValid, isTrue, reason: 'legacy $version');

      final canonicalInfo = AppVersionInfo.fromJson({
        'version': version,
        'build_number': 8,
        'apk_file_name': 'educonnect-$version.apk',
        'download_url':
            'https://github.com/xGus0/EduConnect/releases/download/v$version/educonnect-$version.apk',
        'sha256': 'a' * 64,
      });
      expect(canonicalInfo.isValid, isTrue, reason: 'canonical $version');
    }
  });

  test('invalid version identifiers are never silently repaired', () {
    for (final version in [
      'v1.4',
      ' 1.4',
      '1.4 ',
      '1.4beta1',
      '1.4a0',
      '1.4oops',
      '1.4.0-beta.0'
    ]) {
      expect(() => AppVersion.compare(version, '1.4'), throwsFormatException,
          reason: version);
    }
  });
}
