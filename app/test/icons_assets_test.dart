import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:educonnect/widgets/edu_animated_icon.dart';

/// Os 22 nomes que vieram dos arquivos `assets/icons/*.svg`. Eles continuam
/// sendo a chave pública do widget, mas agora resolvem para ícones Lucide —
/// nenhum SVG é carregado em tempo de execução.
const _legacyNames = [
  'account',
  'account-add',
  'account-alert',
  'account-alert-loop',
  'account-delete',
  'account-remove',
  'blocks-shuffle-loading',
  'calendar-twotone',
  'clock',
  'close-square-twotone',
  'cog',
  'confirm-square-twotone',
  'downloading-loop',
  'file-document-plus-filled',
  'hazard-lights-off-loop',
  'home-md',
  'log-in',
  'log-out',
  'moon-filled-loop',
  'moon-filled-to-sunny-filled-loop-transition',
  'uploading-loop',
  'wifi-fade-loading',
];

void main() {
  test('todos os nomes legados estão mapeados para Lucide', () {
    for (final name in _legacyNames) {
      expect(
        EduIcons.catalog.containsKey(name),
        isTrue,
        reason: '$name precisa de um ícone equivalente',
      );
    }
  });

  test('mapeamento semântico esperado', () {
    expect(EduIcons.resolve('home-md'), LucideIcons.house);
    expect(EduIcons.resolve('calendar-twotone'), LucideIcons.calendarDays);
    expect(EduIcons.resolve('confirm-square-twotone'), LucideIcons.squareCheck);
    expect(EduIcons.resolve('close-square-twotone'), LucideIcons.squareX);
    expect(EduIcons.resolve('file-document-plus-filled'), LucideIcons.filePlus);
    expect(EduIcons.resolve('hazard-lights-off-loop'), LucideIcons.triangleAlert);
    expect(EduIcons.resolve('cog'), LucideIcons.settings);
    expect(EduIcons.resolve('log-out'), LucideIcons.logOut);
    // O nome com sufixo .svg continua aceito.
    expect(EduIcons.resolve('clock.svg'), LucideIcons.clock);
  });

  test('nome desconhecido cai no fallback honesto, nunca em nulo', () {
    expect(EduIcons.resolve('icone-que-nao-existe'), LucideIcons.circleAlert);
  });

  testWidgets('renderiza Icon do Flutter (sem SvgPicture)', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: EduAnimatedIcon(iconName: 'calendar-twotone')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Icon), findsOneWidget);
    final icon = tester.widget<Icon>(find.byType(Icon));
    expect(icon.icon, LucideIcons.calendarDays);
  });
}
