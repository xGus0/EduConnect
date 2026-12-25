import 'package:educonnect/services/app_version.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Release Contract & Security Safeguards', () {
    test('enforces target repository and endpoint standards', () {
      // Manifest must point to the official domain endpoint
      expect(
        AppUpdateService.configuredManifestUrl,
        'https://educonnect.gusdev.online/releases/manifest.json',
      );

      // Default APK download must point to the canonical public releases repository
      expect(
        AppVersion.downloadUrl,
        startsWith('https://github.com/xGus0/EduConnect/releases/download/'),
      );
      expect(AppVersion.downloadUrl, endsWith('.apk'));
    });

    test('prohibits baked-in false static hash and size self-reference', () {
      // Verifies that neither sha256 nor sizeMb are hardcoded to old or fake build values
      expect(AppVersion.sha256, isNull);
      expect(AppVersion.sizeMb, isNull);
    });

    test('enforces allowed download origins whitelist', () {
      expect(AppVersionInfo.allowedDownloadHosts, contains('educonnect.gusdev.online'));
      expect(AppVersionInfo.allowedDownloadHosts, contains('github.com'));
      expect(AppVersionInfo.allowedDownloadHosts, contains('objects.githubusercontent.com'));
    });

    test('validates dual acceptance of canonical xGus0/EduConnect and legacy repository', () {
      final canonical = AppVersionInfo.fromJson({
        'version': '1.6',
        'build_number': 8,
        'apk_file_name': 'educonnect-1.6.apk',
        'download_url':
            'https://github.com/xGus0/EduConnect/releases/download/v1.6/educonnect-1.6.apk',
        'sha256': 'a' * 64,
      });
      final legacy = AppVersionInfo.fromJson({
        'version': '1.6',
        'build_number': 8,
        'apk_file_name': 'educonnect-1.6.apk',
        'download_url':
            'https://github.com/xGus0/educonnect-releases/releases/download/v1.6/educonnect-1.6.apk',
        'sha256': 'a' * 64,
      });
      final untrusted = AppVersionInfo.fromJson({
        'version': '1.6',
        'build_number': 8,
        'apk_file_name': 'educonnect-1.6.apk',
        'download_url':
            'https://github.com/untrusted-org/EduConnect/releases/download/v1.6/educonnect-1.6.apk',
        'sha256': 'a' * 64,
      });

      expect(canonical.isValid, isTrue);
      expect(legacy.isValid, isTrue);
      expect(untrusted.isValid, isFalse);
    });

    test('validates that 1.0.6+7 is forward-compatible and monotonically increasing', () {
      expect(AppVersion.compare(AppVersion.current, '1.0.5'), greaterThan(0));
      expect(AppVersion.compare(AppVersion.current, '1.0.4'), greaterThan(0));
      expect(AppVersion.buildNumber, greaterThan(6));
    });

    test('changelog omits repetitive institutional disclaimer', () {
      for (final note in AppVersion.currentReleaseNotes) {
        expect(note.contains('Vínculo institucional oficial do IFCE'), isFalse);
      }
      expect(
        AppVersion.currentReleaseNotes.any((n) => n.contains('sem vínculo institucional oficial')),
        isFalse,
      );
    });
  });
}
