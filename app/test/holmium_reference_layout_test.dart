import 'package:educonnect/services/holmium_service.dart';
import 'package:educonnect/widgets/holmium_references.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ref = HolmiumReference(type: 'event', id: '11111111-1111-4111-8111-111111111111', roomId: '22222222-2222-4222-8222-222222222222', title: 'Evento', description: 'Descrição do evento para consulta.');
  testWidgets('description works in single card and vertical all-references modal', (tester) async {
    for (final refs in [[ref], [ref, ref]]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: ListView(children: [HolmiumReferencesView(references: refs, onOpen: (_) async {})]))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (refs.length > 1) {
        await tester.tap(find.text('Ver todos'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Referências da resposta'), findsOneWidget);
      }
    }
  });
  for (final brightness in Brightness.values) {
    testWidgets('proposal uses readable semantic colors in $brightness', (tester) async {
      final scheme = ColorScheme.fromSeed(seedColor: Colors.purple, brightness: brightness);
      await tester.pumpWidget(MaterialApp(theme: ThemeData(colorScheme: scheme), home: const Scaffold(body: HolmiumProposalCard(proposal: HolmiumProposal(id: 'draft', tool: 'calendar_draft_create', arguments: {'title': 'Título'})))));
      final card = tester.widget<Card>(find.byType(Card));
      final title = tester.widget<Text>(find.text('Título'));
      expect(card.color, scheme.tertiaryContainer);
      expect(title.style?.color, scheme.onTertiaryContainer);
    });
  }
}
