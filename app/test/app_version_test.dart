import 'package:flutter/material.dart';
import 'package:educonnect/services/app_version.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('AppVersion comparison logic', () {
    test('compares semantic versions correctly', () {
      expect(AppVersion.compare('1.0.6', '1.0.5'), greaterThan(0));
      expect(AppVersion.compare('1.0.5', '1.0.6'), lessThan(0));
      expect(AppVersion.compare('1.0.6', '1.0.6'), equals(0));
      expect(AppVersion.compare('1.1.0', '1.0.9'), greaterThan(0));
      expect(AppVersion.compare('2.0.0', '1.9.9'), greaterThan(0));
      expect(
          AppVersion.compare('1.0.6+7', '1.0.6+6'), equals(0)); // semver prefix
      expect(AppVersion.compare('1.0.10', '1.0.9'), greaterThan(0));
    });

    test('current version matches short public version and internal build', () {
      expect(AppVersion.current, '1.8.3');
      expect(AppVersion.technicalVersion, '1.8.3');
      expect(AppVersion.buildNumber, 23);
      expect(AppVersion.apkFileName, 'educonnect-${AppVersion.current}.apk');
      expect(AppVersion.versionHistory.containsKey('1.7.9'), isTrue);
      expect(AppVersion.currentReleaseNotes, isNotEmpty);
      expect(AppVersion.versionHistory.containsKey('1.0.6'), isTrue);
      // Static false hash and size are removed (null) to prevent self-reference
      expect(AppVersion.sha256, isNull);
      expect(AppVersion.sizeMb, isNull);
      // Default download points to the canonical public releases repository
      expect(
        AppVersion.downloadUrl,
        'https://github.com/xGus0/EduConnect/releases/download/v${AppVersion.current}/educonnect-${AppVersion.current}.apk',
      );
      // Preserved official manifest endpoint
      expect(
        AppUpdateService.configuredManifestUrl,
        'https://educonnect.gusdev.online/releases/manifest.json',
      );
    });

    test(
        'release notes omit repetitive institutional disclaimer',
        () {
      final allNotes = [
        ...AppVersion.currentReleaseNotes,
        ...(AppVersion.versionHistory['1.0.6'] ?? []),
      ].join(' ');
      expect(allNotes.contains('sem vínculo institucional oficial'), isFalse);
      expect(
          allNotes.contains('Vínculo institucional oficial do IFCE'), isFalse);
    });
  });

  group('Manifest Security and Schema Validation', () {
    test('accepts valid manifest with allowed HTTPS origin and valid SHA-256',
        () {
      final validJson = {
        'version': '1.0.7',
        'build_number': 8,
        'release_date': '2026-10-23',
        'apk_file_name': 'educonnect-1.0.7.apk',
        'size_bytes': 85053612,
        'size_mb': 81.11,
        'sha256':
            'c56fe9e4b6272f3a3e74b601635769c717e41edd9fb5ecdf121aeb7c9c8ec7b4',
        'download_url':
            'https://github.com/xGus0/educonnect-releases/releases/download/v1.0.7/educonnect-1.0.7.apk',
        'changelog': ['Melhorias de desempenho'],
      };

      final info = AppVersionInfo.fromJson(validJson);
      expect(info.isValid, isTrue);
      expect(info.version, '1.0.7');
      expect(info.buildNumber, 8);
      expect(info.sha256,
          'c56fe9e4b6272f3a3e74b601635769c717e41edd9fb5ecdf121aeb7c9c8ec7b4');
    });

    test('accepts official domain educonnect.gusdev.online as download origin',
        () {
      final json = {
        'version': '1.0.7',
        'build_number': 8,
        'apk_file_name': 'educonnect-1.0.7.apk',
        'sha256':
            'c56fe9e4b6272f3a3e74b601635769c717e41edd9fb5ecdf121aeb7c9c8ec7b4',
        'download_url':
            'https://educonnect.gusdev.online/releases/educonnect-1.0.7.apk',
      };
      final info = AppVersionInfo.fromJson(json);
      expect(info.isValid, isTrue);
    });

    test('accepts canonical xGus0/EduConnect GitHub URL as valid download origin',
        () {
      final json = {
        'version': '1.0.7',
        'build_number': 8,
        'apk_file_name': 'educonnect-1.0.7.apk',
        'sha256':
            'c56fe9e4b6272f3a3e74b601635769c717e41edd9fb5ecdf121aeb7c9c8ec7b4',
        'download_url':
            'https://github.com/xGus0/EduConnect/releases/download/v1.0.7/educonnect-1.0.7.apk',
      };
      final info = AppVersionInfo.fromJson(json);
      expect(info.isValid, isTrue);
    });

    test('rejects arbitrary owner or repo on GitHub', () {
      final json1 = {
        'version': '1.0.7',
        'build_number': 8,
        'apk_file_name': 'educonnect-1.0.7.apk',
        'sha256':
            'c56fe9e4b6272f3a3e74b601635769c717e41edd9fb5ecdf121aeb7c9c8ec7b4',
        'download_url':
            'https://github.com/attacker/EduConnect/releases/download/v1.0.7/educonnect-1.0.7.apk',
      };
      expect(AppVersionInfo.fromJson(json1).isValid, isFalse);

      final json2 = {
        'version': '1.0.7',
        'build_number': 8,
        'apk_file_name': 'educonnect-1.0.7.apk',
        'sha256':
            'c56fe9e4b6272f3a3e74b601635769c717e41edd9fb5ecdf121aeb7c9c8ec7b4',
        'download_url':
            'https://github.com/xGus0/arbitrary-repo/releases/download/v1.0.7/educonnect-1.0.7.apk',
      };
      expect(AppVersionInfo.fromJson(json2).isValid, isFalse);
    });

    test('rejects insecure HTTP download_url', () {
      final json = {
        'version': '1.0.7',
        'build_number': 8,
        'apk_file_name': 'educonnect-1.0.7.apk',
        'sha256':
            'c56fe9e4b6272f3a3e74b601635769c717e41edd9fb5ecdf121aeb7c9c8ec7b4',
        'download_url':
            'http://educonnect.gusdev.online/releases/educonnect-1.0.7.apk',
      };
      final info = AppVersionInfo.fromJson(json);
      expect(info.isValid, isFalse);
    });

    test('rejects javascript: or arbitrary dangerous schemes', () {
      final json = {
        'version': '1.0.7',
        'build_number': 8,
        'apk_file_name': 'educonnect-1.0.7.apk',
        'sha256':
            'c56fe9e4b6272f3a3e74b601635769c717e41edd9fb5ecdf121aeb7c9c8ec7b4',
        'download_url': 'javascript:alert(1)',
      };
      final info = AppVersionInfo.fromJson(json);
      expect(info.isValid, isFalse);
    });

    test('rejects unapproved external origin', () {
      final json = {
        'version': '1.0.7',
        'build_number': 8,
        'apk_file_name': 'educonnect-1.0.7.apk',
        'sha256':
            'c56fe9e4b6272f3a3e74b601635769c717e41edd9fb5ecdf121aeb7c9c8ec7b4',
        'download_url': 'https://malicious-site.com/apk.apk',
      };
      final info = AppVersionInfo.fromJson(json);
      expect(info.isValid, isFalse);
    });

    test('rejects malformed SHA-256 (not 64 hex digits)', () {
      final json = {
        'version': '1.0.7',
        'build_number': 8,
        'apk_file_name': 'educonnect-1.0.7.apk',
        'sha256': 'short_hash_not_valid',
        'download_url':
            'https://github.com/xGus0/educonnect-releases/releases/download/v1.0.7/educonnect-1.0.7.apk',
      };
      final info = AppVersionInfo.fromJson(json);
      expect(info.isValid, isFalse);
    });

    test('rejects path traversal in apkFileName', () {
      final json = {
        'version': '1.0.7',
        'build_number': 8,
        'apk_file_name': '../../etc/passwd.apk',
        'sha256':
            'c56fe9e4b6272f3a3e74b601635769c717e41edd9fb5ecdf121aeb7c9c8ec7b4',
        'download_url':
            'https://github.com/xGus0/educonnect-releases/releases/download/v1.0.7/educonnect-1.0.7.apk',
      };
      final info = AppVersionInfo.fromJson(json);
      expect(info.isValid, isFalse);
    });
  });

  group('AppUpdateService manifest fetch and update check', () {
    test('returns AppVersionInfo when remote has newer valid version',
        () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          '''
          {
            "version": "1.9",
            "build_number": 22,
            "release_date": "2026-11-02",
            "apk_file_name": "educonnect-1.9.apk",
            "download_url": "https://github.com/xGus0/educonnect-releases/releases/download/v1.9/educonnect-1.9.apk",
            "sha256": "c56fe9e4b6272f3a3e74b601635769c717e41edd9fb5ecdf121aeb7c9c8ec7b4",
            "size_mb": 81.11,
            "changelog": ["Melhorias de desempenho", "Correção de bugs"],
            "force_update": false
          }
          ''',
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final result = await AppUpdateService.checkForUpdate(
        manifestUrl: 'https://educonnect.gusdev.online/releases/manifest.json',
        client: mockClient,
      );

      expect(result, isNotNull);
      expect(result!.version, '1.9');
      expect(result.buildNumber, 22);
      expect(result.apkFileName, 'educonnect-1.9.apk');
      expect(result.changelog.length, 2);
    });

    test('returns null when remote version is equal or older than current',
        () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          '''
          {
            "version": "1.0.6",
            "build_number": 7,
            "release_date": "2026-10-23",
            "apk_file_name": "educonnect-1.0.6.apk",
            "download_url": "https://github.com/xGus0/educonnect-releases/releases/download/v1.0.6/educonnect-1.0.6.apk",
            "sha256": "c56fe9e4b6272f3a3e74b601635769c717e41edd9fb5ecdf121aeb7c9c8ec7b4",
            "changelog": [],
            "force_update": false
          }
          ''',
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final result = await AppUpdateService.checkForUpdate(
        manifestUrl: 'https://educonnect.gusdev.online/releases/manifest.json',
        client: mockClient,
      );

      expect(result, isNull);
    });

    test(
        'fetchLatestManifest returns manifest even if equal to current version',
        () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          '''
          {
            "version": "1.0.6",
            "build_number": 7,
            "release_date": "2026-10-23",
            "apk_file_name": "educonnect-1.0.6.apk",
            "download_url": "https://github.com/xGus0/educonnect-releases/releases/download/v1.0.6/educonnect-1.0.6.apk",
            "sha256": "c56fe9e4b6272f3a3e74b601635769c717e41edd9fb5ecdf121aeb7c9c8ec7b4",
            "size_mb": 81.11,
            "changelog": ["Versão atual"],
            "force_update": false
          }
          ''',
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final result = await AppUpdateService.fetchLatestManifest(
        manifestUrl: 'https://educonnect.gusdev.online/releases/manifest.json',
        client: mockClient,
      );

      expect(result, isNotNull);
      expect(result!.version, '1.0.6');
      expect(result.sha256,
          'c56fe9e4b6272f3a3e74b601635769c717e41edd9fb5ecdf121aeb7c9c8ec7b4');
    });

    test(
        'handles Cloudflare Pages SPA HTML fallback returning HTTP 200 gracefully as honest error',
        () async {
      // The parent observed live: endpoint returns HTTP 200 text/html 1780 bytes index.html
      final mockClient = MockClient((request) async {
        return http.Response(
          '<!DOCTYPE html><html><head><title>EduConnect</title></head><body>SPA Root</body></html>',
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        );
      });

      final manifest = await AppUpdateService.fetchLatestManifest(
        manifestUrl: 'https://educonnect.gusdev.online/releases/manifest.json',
        client: mockClient,
      );
      expect(manifest, isNull);

      final update = await AppUpdateService.checkForUpdate(
        manifestUrl: 'https://educonnect.gusdev.online/releases/manifest.json',
        client: mockClient,
      );
      expect(update, isNull);
    });

    test('returns null gracefully on network failure', () async {
      final mockClient = MockClient((request) async {
        throw Exception('Network unreachable');
      });

      final result =
          await AppUpdateService.fetchLatestManifest(client: mockClient);
      expect(result, isNull);
    });

    test('returns null gracefully on HTTP 404 response', () async {
      final mockClient = MockClient((request) async {
        return http.Response('404: Not Found', 404);
      });

      final result =
          await AppUpdateService.fetchLatestManifest(client: mockClient);
      expect(result, isNull);
    });

    test('returns null when remote manifest fails security validation',
        () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          '''
          {
            "version": "1.0.7",
            "build_number": 8,
            "apk_file_name": "malicious.apk",
            "download_url": "http://insecure-domain.com/malicious.apk",
            "sha256": "invalid_hash"
          }
          ''',
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final result =
          await AppUpdateService.fetchLatestManifest(client: mockClient);
      expect(result, isNull);
    });

    testWidgets(
        'showUpdateAvailableDialog displays newer version information and actions',
        (tester) async {
      const updateInfo = AppVersionInfo(
        version: '1.9',
        buildNumber: 22,
        releaseDate: '2026-10-26',
        apkFileName: 'educonnect-1.9.apk',
        downloadUrl:
            'https://github.com/xGus0/educonnect-releases/releases/download/v1.9/educonnect-1.9.apk',
        changelog: ['Nova funcionalidade', 'Desempenho otimizado'],
        sha256:
            'c56fe9e4b6272f3a3e74b601635769c717e41edd9fb5ecdf121aeb7c9c8ec7b4',
        sizeMb: 82.5,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => AppUpdateService.showUpdateAvailableDialog(
                      context, updateInfo),
                  child: const Text('Check'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Check'));
      await tester.pumpAndSettle();

      expect(find.text('Nova Versão Disponível!'), findsOneWidget);
      expect(find.text('Atual: v${AppVersion.current}'), findsOneWidget);
      expect(find.text('Nova: v1.9'), findsOneWidget);
      expect(find.text('Nova funcionalidade'), findsOneWidget);
      expect(find.text('Desempenho otimizado'), findsOneWidget);
      expect(find.text('Mais tarde'), findsOneWidget);
      expect(find.text('Baixar Atualização'), findsOneWidget);
    });
  });

  group('atualização obrigatória por build mínima', () {
    AppVersionInfo parse(Map<String, dynamic> extra) => AppVersionInfo.fromJson({
          'version': AppVersion.current,
          'build_number': AppVersion.buildNumber,
          'release_date': '2026-10-27',
          'apk_file_name': AppVersion.apkFileName,
          'download_url': AppVersion.downloadUrl,
          'sha256': 'a' * 64,
          'changelog': const <String>[],
          ...extra,
        });

    test('min_supported_build acima da build instalada bloqueia o app', () {
      expect(
        parse({'min_supported_build': AppVersion.buildNumber + 1})
            .blocksInstalledBuild,
        isTrue,
      );
      expect(
        parse({'min_supported_build': AppVersion.buildNumber})
            .blocksInstalledBuild,
        isFalse,
      );
      expect(parse({}).blocksInstalledBuild, isFalse);
    });

    test('checkForUpdate devolve forceUpdate quando a build ficou obsoleta',
        () async {
      final body = """
      {
        "version": "${AppVersion.current}",
        "build_number": ${AppVersion.buildNumber},
        "release_date": "2026-10-27",
        "apk_file_name": "${AppVersion.apkFileName}",
        "download_url": "${AppVersion.downloadUrl}",
        "sha256": "${'a' * 64}",
        "changelog": ["Atualização obrigatória"],
        "force_update": true,
        "min_supported_build": ${AppVersion.buildNumber + 1}
      }
      """;
      final mockClient = MockClient(
        (request) async => http.Response(
          body,
          200,
          headers: {'content-type': 'application/json'},
        ),
      );

      final result = await AppUpdateService.checkForUpdate(
        manifestUrl: 'https://educonnect.gusdev.online/releases/manifest.json',
        client: mockClient,
      );

      expect(result, isNotNull);
      expect(result!.forceUpdate, isTrue);
      expect(result.minSupportedBuild, AppVersion.buildNumber + 1);
    });
  });
}
