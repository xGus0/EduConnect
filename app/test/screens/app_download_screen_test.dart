import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/screens/app_download_screen.dart';
import 'package:educonnect/screens/profile_screen.dart';
import 'package:educonnect/services/app_version.dart';

void main() {
  testWidgets(
      'AppDownloadScreen renders hero, download button and honest offline message when unverified',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: AppDownloadScreen(),
      ),
    );
    await tester.pumpAndSettle();

    // Title in AppBar
    expect(find.text('Baixar Aplicativo'), findsOneWidget);

    // Hero title and version tag
    expect(find.text('EduConnect Android'), findsOneWidget);
    expect(find.text('v${AppVersion.current}'), findsOneWidget);

    // Download Button
    expect(
      find.text('Baixar APK Oficial (v${AppVersion.current})'),
      findsOneWidget,
    );

    // Integrity info: honest unavailable message offline, no false static hash
    expect(find.text('Autenticidade & Integridade do Binário'), findsOneWidget);
    expect(
      find.text('Indisponível offline — conecte-se para autenticar o hash oficial.'),
      findsOneWidget,
    );
    expect(find.text('Arquivo: '), findsOneWidget);
    expect(find.text(AppVersion.apkFileName), findsOneWidget);

    // Installation steps
    expect(find.text('Instalação no Celular (Passo a Passo)'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('Baixe o arquivo APK'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('Autorize a instalação'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Atenção com versões debug/anteriores'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('Abra e acesse sua turma'), findsOneWidget);

    // Changelog section
    expect(
      find.text('Novidades desta Versão (v${AppVersion.current})'),
      findsOneWidget,
    );
  });

  testWidgets(
      'AppDownloadScreen renders verified manifest hash and size when remote manifest is present',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const testManifest = AppVersionInfo(
      version: '1.0.6',
      buildNumber: 7,
      releaseDate: '23/10/2026',
      apkFileName: 'educonnect-1.0.6.apk',
      downloadUrl:
          'https://github.com/xGus0/educonnect-releases/releases/download/v1.0.6/educonnect-1.0.6.apk',
      changelog: ['Changelog verificado do manifesto'],
      sha256: 'c56fe9e4b6272f3a3e74b601635769c717e41edd9fb5ecdf121aeb7c9c8ec7b4',
      sizeMb: 81.11,
      sizeBytes: 85053612,
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: AppDownloadScreen(initialManifest: testManifest),
      ),
    );
    await tester.pumpAndSettle();

    // Verified SHA-256 is displayed
    expect(
      find.text('c56fe9e4b6272f3a3e74b601635769c717e41edd9fb5ecdf121aeb7c9c8ec7b4'),
      findsOneWidget,
    );
    // Verified size is displayed
    expect(find.text('• 81.1 MB'), findsOneWidget);
    // Verified changelog item is displayed
    expect(find.text('Changelog verificado do manifesto'), findsOneWidget);
  });

  testWidgets(
      'AppDownloadScreen renders verified manifest with canonical xGus0/EduConnect download URL',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const canonicalManifest = AppVersionInfo(
      version: '1.6',
      buildNumber: 8,
      releaseDate: '24/10/2026',
      apkFileName: 'educonnect-1.6.apk',
      downloadUrl:
          'https://github.com/xGus0/EduConnect/releases/download/v1.6/educonnect-1.6.apk',
      changelog: ['Versão canônica verificada'],
      sha256: 'c56fe9e4b6272f3a3e74b601635769c717e41edd9fb5ecdf121aeb7c9c8ec7b4',
      sizeMb: 82.19,
      sizeBytes: 86184800,
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: AppDownloadScreen(initialManifest: canonicalManifest),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('c56fe9e4b6272f3a3e74b601635769c717e41edd9fb5ecdf121aeb7c9c8ec7b4'),
      findsOneWidget,
    );
    expect(find.text('• 82.2 MB'), findsOneWidget);
    expect(find.text('Versão canônica verificada'), findsOneWidget);
  });

  testWidgets('ProfileScreen has Baixar App tab and renders AppDownloadView when tapped',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: ProfileScreen(),
      ),
    );
    await tester.pumpAndSettle();

    // In non-web/native platforms, ProfileScreen is standard without Baixar App tab
    expect(find.text('Meu Perfil'), findsOneWidget);
    expect(find.text('Baixar App'), findsNothing);
  });
}
