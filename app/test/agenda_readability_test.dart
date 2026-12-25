import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/models/calendar_event.dart';
import 'package:educonnect/widgets/agenda_event_editor.dart';

void main() {
  testWidgets('sheet uses root navigator above nested navigation and keyboard',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 24);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    final root = GlobalKey<NavigatorState>();
    final nested = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
        navigatorKey: root,
        home: Scaffold(
          bottomNavigationBar:
              const SizedBox(height: 80, child: Text('shell navigation')),
          body: Navigator(
              key: nested,
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                    builder: (context) => Center(
                        child: TextButton(
                            onPressed: () => AgendaEventEditor.show(
                                  context: context,
                                  roomId: 'fixture-room',
                                  capabilities: const {
                                    'can_publish_events': true
                                  },
                                ),
                            child: const Text('open'))),
                  )),
        )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(root.currentState!.canPop(), isTrue);
    expect(nested.currentState!.canPop(), isFalse);
    final editor = find.byType(AgendaEventEditor);
    expect(find.ancestor(of: editor, matching: find.byType(SafeArea)),
        findsWidgets);
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    final submit = find.byKey(const Key('agenda_editor_submit_button'));
    // The last action remains reachable in the reduced keyboard viewport.
    final scrollable =
        find.descendant(of: editor, matching: find.byType(Scrollable)).first;
    await tester.drag(scrollable, const Offset(0, -1800));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(submit.hitTestable(), findsOneWidget);
    expect(tester.getRect(editor).bottom, lessThanOrEqualTo(380));
    root.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });
  testWidgets('imported title and description are complete selectable text',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final title =
        List.filled(6, 'Título longo importado sem truncamento').join(' ');
    final description =
        List.generate(18, (i) => 'Orientação $i completa.').join('\n');
    final event = CalendarEvent(
        id: 'fixture',
        roomId: 'fixture-room',
        title: title,
        description: description,
        kind: 'avaliacao',
        allDay: true,
        timezone: 'America/Fortaleza',
        status: 'published',
        version: 1,
        sourceKey: 'fixture:read-only',
        startDate: DateTime(2026, 10, 28),
        endDateExclusive: DateTime(2026, 10, 29));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AgendaEventEditor(
      roomId: event.roomId,
      initialEvent: event,
      capabilities: const {'can_publish_events': true},
    ))));
    final heading =
        find.byWidgetPredicate((w) => w is SelectableText && w.data == title);
    expect(heading, findsOneWidget);
    expect(tester.widget<SelectableText>(heading).maxLines, isNull);
    final body = find
        .byWidgetPredicate((w) => w is SelectableText && w.data == description);
    await tester.ensureVisible(body);
    expect(body, findsOneWidget);
    expect(tester.widget<SelectableText>(body).maxLines, isNull);
    expect(
        find.byKey(const Key('agenda_editor_description_input')), findsNothing);
    expect(find.byKey(const Key('agenda_editor_title_input')), findsNothing);
    expect(event.sourceKey, 'fixture:read-only');
    expect(event.isImported, isTrue);
    expect(tester.takeException(), isNull);
  });
}
