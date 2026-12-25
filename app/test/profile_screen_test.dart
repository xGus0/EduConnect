import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/services/app_version.dart';
import 'package:educonnect/screens/profile_screen.dart';
import 'package:educonnect/services/quimica_data.dart';

void main() {
  testWidgets('não mostra o bloco de créditos no rodapé', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: ProfileScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Usuário'), findsOneWidget);
    expect(find.text(AppVersion.developer), findsNothing);
    expect(find.text(AppVersion.website), findsNothing);
    expect(find.text('IFCE Campus Maracanaú • Software Acadêmico'), findsNothing);
  });

  testWidgets('renders profile screen with student info, stats and shortcuts',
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

    // Verify Title
    expect(find.text('Meu Perfil'), findsOneWidget);

    // Verify Stats
    expect(find.text('16'), findsOneWidget);
    expect(find.text('Disciplinas'), findsOneWidget);
    expect(find.text(QuimicaData.weeklySlots.length.toString()), findsOneWidget);
    expect(find.text('32h'), findsNothing);
    expect(find.text('Aulas / Sem.'), findsOneWidget);
    expect(find.text('100%'), findsNothing);
    expect(find.text('Indisponível'), findsOneWidget);
    expect(find.text('Presença'), findsOneWidget);

    // Verify Academic Info
    expect(find.text('Informações Acadêmicas'), findsOneWidget);
    expect(
        find.text(
            'Instituto Federal de Educação, Ciência e Tecnologia do Ceará | Campus Maracanaú'),
        findsOneWidget);
    expect(find.text('Técnico em Química (Integrado)'), findsOneWidget);
    expect(find.text('2 Química'), findsOneWidget);
    expect(find.text('EEEP Joaquim Nogueira'), findsNothing);
    expect(find.text('SALA 11 B1'), findsNothing);
    expect(find.text('Regular / Ativa'), findsNothing);
    expect(find.textContaining('Matrícula'), findsNothing);

    // Verify Action shortcuts are absent from profile
    expect(find.text('Atalhos & Gerenciamento'), findsNothing);
    expect(find.text('Grade Semanal Completa'), findsNothing);
    expect(find.text('Minhas 16 Disciplinas'), findsNothing);
    expect(find.text('Configurações do App'), findsNothing);
    expect(find.byTooltip('Configurações'), findsOneWidget);

    // Verify Sign out button
    expect(find.text('Sair da Conta'), findsOneWidget);
  });

  testWidgets('tapping Sair da Conta displays confirmation dialog',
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

    final signOutBtn = find.text('Sair da Conta');
    await tester.tap(signOutBtn);
    await tester.pumpAndSettle();

    expect(find.text('Sair da conta?'), findsOneWidget);
    expect(find.text('Cancelar'), findsOneWidget);
  });

  testWidgets('renders personal presence percentage from injected loader and requests accountId',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    int callCount = 0;
    String? requestedRoomId;
    String? requestedAccountId;

    Future<Map<String, dynamic>> loader({required String roomId, String? accountId}) async {
      callCount++;
      requestedRoomId = roomId;
      requestedAccountId = accountId;
      return {
        'room_id': roomId,
        'por_disciplina': const <Map<String, dynamic>>[],
        'total': const <String, dynamic>{
          'aulas_dadas': 20,
          'aluno_aulas_total': 20,
          'presentes': 19,
          'ausentes': 1,
          'justificadas': 0,
          'frequencia_pct': 95.0,
          'previstas_na_grade': 20,
        },
        'escopo': 'self',
        'is_available': true,
      };
    }

    await tester.pumpWidget(
      MaterialApp(
        home: ProfileScreen(
          roomId: 'test-room-id',
          accountId: 'my-student-id',
          loadAttendanceSummary: loader,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(callCount, 1);
    expect(requestedRoomId, 'test-room-id');
    expect(requestedAccountId, 'my-student-id');
    expect(find.text('95%'), findsOneWidget);
    expect(find.text('Presença'), findsOneWidget);

    // Rebuild without updating key props does NOT trigger a second request
    await tester.pumpWidget(
      MaterialApp(
        home: ProfileScreen(
          roomId: 'test-room-id',
          accountId: 'my-student-id',
          loadAttendanceSummary: loader,
        ),
      ),
    );
    await tester.pump();
    expect(callCount, 1, reason: 'ProfileScreen should not recreate summary future on basic rebuilds');
  });

  testWidgets('removes institutional footer chips from identity card and academic header while keeping updates',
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

    // Institutional chips removed
    expect(find.text('IFCE Maracanaú'), findsNothing);
    expect(find.text('OFICIAL IFCE'), findsNothing);

    // Updates section kept intact
    expect(find.text('Versão & Atualizações'), findsOneWidget);
    expect(find.text('Verificar Atualizações'), findsOneWidget);
    expect(find.text('Novidades da Versão'), findsOneWidget);
  });

  testWidgets('uses ClampingScrollPhysics and does not reserve 96dp empty bottom scroll padding',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: ProfileScreen(),
      ),
    );
    await tester.pumpAndSettle();

    final scrollableFinder = find.byType(Scrollable);
    expect(scrollableFinder, findsOneWidget);
    final scrollableState = tester.state<ScrollableState>(scrollableFinder);
    expect(scrollableState.position.physics, isA<ClampingScrollPhysics>());

    // Verify there is no padding with bottom: 96
    final paddings = tester.widgetList<Padding>(find.byType(Padding));
    final has96Padding = paddings.any((p) {
      final edge = p.padding;
      if (edge is EdgeInsets) {
        return edge.bottom == 96;
      }
      return false;
    });
    expect(has96Padding, isFalse, reason: 'ProfileScreen should not have 96dp bottom padding');
  });

  testWidgets('on compact screen (320x568) content scrolls without blank tail area',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: ProfileScreen(),
      ),
    );
    await tester.pumpAndSettle();

    final scrollableFinder = find.byType(Scrollable);
    final scrollableState = tester.state<ScrollableState>(scrollableFinder);
    final maxScroll = scrollableState.position.maxScrollExtent;

    // Must be scrollable because 320x568 is small
    expect(maxScroll, greaterThan(0));

    // Scroll to the end
    while (scrollableState.position.pixels < scrollableState.position.maxScrollExtent) {
      scrollableState.position.jumpTo(scrollableState.position.maxScrollExtent);
      await tester.pumpAndSettle();
    }

    final endExtent = scrollableState.position.maxScrollExtent;
    expect(scrollableState.position.pixels, equals(endExtent));

    // Verify bottom-most elements are in view
    expect(find.text('Sair da Conta'), findsOneWidget);

    // Dragging further beyond end does not move offset beyond endExtent
    await tester.drag(scrollableFinder, const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(scrollableState.position.pixels, equals(scrollableState.position.maxScrollExtent));
  });

  testWidgets('on standard phone (412x915) content ends cleanly at bottom without empty tail',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: ProfileScreen(),
      ),
    );
    await tester.pumpAndSettle();

    final scrollableFinder = find.byType(Scrollable);
    final scrollableState = tester.state<ScrollableState>(scrollableFinder);

    if (scrollableState.position.maxScrollExtent > 0) {
      scrollableState.position.jumpTo(scrollableState.position.maxScrollExtent);
      await tester.pumpAndSettle();

      final endExtent = scrollableState.position.maxScrollExtent;
      expect(scrollableState.position.pixels, equals(endExtent));

      // Drag beyond end
      await tester.drag(scrollableFinder, const Offset(0, -100));
      await tester.pumpAndSettle();
      expect(scrollableState.position.pixels, equals(scrollableState.position.maxScrollExtent));
    }

    expect(find.text('Sair da Conta'), findsOneWidget);
  });

  testWidgets(
      'exibe nome completo canônico em até 2 linhas no cabeçalho sem truncamento por elipse em tela estreita',
      (tester) async {
    tester.view.physicalSize = const Size(500, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const canonicalFullName = 'Alex Henrique Santos de Oliveira';
    AppAuth.setSessionForTesting(
      token: 'fixture-token',
      account: {
        'id': '90000100000001',
        'name': canonicalFullName,
        'role': 'student',
        'staff_roles': ['developer'],
      },
    );
    addTearDown(AppAuth.resetForTesting);

    await tester.pumpWidget(
      const MaterialApp(
        home: ProfileScreen(),
      ),
    );
    await tester.pumpAndSettle();

    final nameFinder = find.text(canonicalFullName);
    expect(nameFinder, findsOneWidget);

    final renderParagraph = tester.renderObject<RenderParagraph>(nameFinder);
    expect(
      renderParagraph.didExceedMaxLines,
      isFalse,
      reason: 'Nome completo no cabeçalho não deve ser truncado por elipse',
    );

    final textWidget = tester.widget<Text>(nameFinder);
    expect(textWidget.maxLines, 2);
    expect(tester.takeException(), isNull);
  });
}
