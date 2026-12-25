import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/widgets/donut_chart.dart';

void main() {
  group('DonutChart widget tests', () {
    testWidgets('renders single percentage mode', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: DonutChart(
              percentage: 0.85,
              centerLabel: '85%',
              centerSubLabel: 'Concluído',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('85%'), findsOneWidget);
      expect(find.text('Concluído'), findsOneWidget);
      expect(find.byType(CustomPaint), findsWidgets);
    });

    testWidgets('renders multi-segment mode with legend', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: DonutChart(
              centerLabel: '94%',
              centerSubLabel: 'Presença Média',
              segments: [
                DonutSegment(
                  label: 'Presentes no App',
                  value: 28,
                  color: Colors.green,
                ),
                DonutSegment(
                  label: 'Presentes s/ App',
                  value: 5,
                  color: Colors.teal,
                ),
                DonutSegment(
                  label: 'Ausentes',
                  value: 2,
                  color: Colors.red,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('94%'), findsOneWidget);
      expect(find.text('Presença Média'), findsOneWidget);
      expect(find.textContaining('Presentes no App'), findsOneWidget);
      expect(find.textContaining('Presentes s/ App'), findsOneWidget);
      expect(find.textContaining('Ausentes'), findsOneWidget);
    });

    testWidgets('renders SemiDonutChart half-circle mode with percentage inside', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SemiDonutChart(
              percentage: 0.92,
              centerLabel: '92%',
              centerSubLabel: 'presença',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('92%'), findsOneWidget);
      expect(find.text('presença'), findsOneWidget);
      expect(find.byType(CustomPaint), findsWidgets);
    });

    testWidgets('renders SquareGaugeChart squircle mode with percentage inside', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SquareGaugeChart(
              percentage: 0.94,
              centerLabel: '94%',
              centerSubLabel: 'presença',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('94%'), findsOneWidget);
      expect(find.text('presença'), findsOneWidget);
      expect(find.byType(CustomPaint), findsWidgets);
    });
  });
}
