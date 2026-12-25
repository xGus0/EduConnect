import 'package:educonnect/widgets/bottom_nav.dart';
import 'package:educonnect/screens/subjects_screen.dart';
import 'package:educonnect/models/classroom.dart';
import 'package:educonnect/screens/notices_screen.dart';
import 'package:educonnect/services/app_auth.dart';
import 'package:educonnect/routes.dart';
import 'package:educonnect/services/classroom_notices.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('legacy notices selects class and deep link retains selected classroom', (tester) async {
    AppAuth.setSessionForTesting(token: 'fixture', account: {'id':'test','role':'student'});
    addTearDown(AppAuth.resetForTesting);
    appRouter.go('/notices');
    await tester.pumpWidget(MaterialApp.router(routerConfig: appRouter));
    await tester.pumpAndSettle();
    expect(appRouter.routeInformationProvider.value.uri.path, '/subjects');
    expect(tester.widget<SubjectsScreen>(find.byType(SubjectsScreen)).classroomId, '');
    appRouter.go('/subjects/room-b/notices');
    await tester.pumpAndSettle();
    final screen = tester.widget<SubjectsScreen>(find.byType(SubjectsScreen).last);
    expect(screen.classroomId, 'room-b');
    expect(screen.initialNotices, true);
    await tester.tap(find.byTooltip('Voltar'));
    await tester.pumpAndSettle();
    expect(appRouter.routeInformationProvider.value.uri.path, '/subjects/room-b');
  });
  testWidgets('notices loading error retry empty unavailable and denied are distinct', (tester) async {
    final pending = Completer<List<Map<String,dynamic>>>();
    var count = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: NoticesScreen(classroomId:'a', loadNotices: (_) {
      count++; return count == 1 ? pending.future : Future.value([]);
    }))));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    pending.completeError(Exception('offline'));
    await tester.pumpAndSettle();
    expect(find.text('Não foi possível carregar os avisos'), findsOneWidget);
    await tester.tap(find.text('Tentar novamente')); await tester.pumpAndSettle();
    expect(find.text('Nenhum aviso publicado'), findsOneWidget);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: NoticesScreen(classroomId:'a', loadNotices: (_) async => throw NoticesUnavailable()))));
    await tester.pumpAndSettle();
    expect(find.text('Avisos indisponíveis'), findsOneWidget);
    expect(find.text('Nenhum aviso publicado'), findsNothing);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: NoticesScreen(classroomId:'a', loadNotices: (_) async => throw const AuthFailure('denied', statusCode:403)))));
    await tester.pumpAndSettle();
    expect(find.text('Sem acesso aos avisos desta turma'), findsOneWidget);
  });
  testWidgets('changing classroom never renders old notices while new request waits', (tester) async {
    final pending = Completer<List<Map<String,dynamic>>>();
    Future<List<Map<String,dynamic>>> load(String id) async => id == 'a' ? [{'title':'Somente A','body':'Texto'}] : await pending.future;
    Widget view(String id) => MaterialApp(home: Scaffold(body: NoticesScreen(classroomId:id, loadNotices:load)));
    await tester.pumpWidget(view('a')); await tester.pumpAndSettle();
    expect(find.text('Somente A'), findsOneWidget);
    await tester.pumpWidget(view('b')); await tester.pump();
    expect(find.text('Somente A'), findsNothing);
    pending.complete([{'title':'Somente B','body':'Texto'}]); await tester.pumpAndSettle();
    expect(find.text('Somente B'), findsOneWidget);
  });

  testWidgets('class detail contains local notices tab', (tester) async {
    await tester.pumpWidget(MaterialApp(home: SubjectsScreen(classroomId: 'room-a',
      loadRoom: (_) async => const Classroom(id: 'room-a', name: 'Turma A', period: '', studentCount: 0, accentColor: Colors.blue, teacherName: ''),
      loadSubjects: (_) async => [])));
    await tester.pumpAndSettle();
    expect(find.text('Disciplinas'), findsOneWidget);
    expect(find.text('Avisos'), findsOneWidget);
    await tester.tap(find.text('Avisos'));
    await tester.pumpAndSettle();
    expect(find.text('Nenhum aviso publicado'), findsNothing);
  });

  testWidgets('global navigation has four destinations on native mobile', (tester) async {
    int? selected;
    await tester.pumpWidget(MaterialApp(home: Scaffold(bottomNavigationBar: BottomNav(currentIndex: 3, onTap: (value) => selected = value))));
    expect(find.text('Avisos'), findsNothing);
    expect(find.text('Baixar App'), findsNothing);
    for (final title in ['Início', 'Turmas', 'Agenda', 'Perfil']) {
      expect(find.text(title), findsOneWidget);
    }
    await tester.tap(find.text('Perfil'));
    expect(selected, 3);
  });
}
