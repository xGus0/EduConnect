import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/models/classroom.dart';
import 'package:educonnect/screens/home_screen.dart';
import 'package:educonnect/screens/subjects_screen.dart';

void main() {
  const room = Classroom(
    id: 'chem-2',
    name: '2 Química',
    period: 'Tarde',
    studentCount: 0,
    accentColor: Colors.teal,
    teacherName: '',
  );

  testWidgets('home does not show sample rooms or invented schedule',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Sala 7A'), findsNothing);
    expect(find.text('Sala 8B'), findsNothing);
    expect(find.text('Sala 9C'), findsNothing);
    expect(find.text('Prof. Ricardo'), findsNothing);
    expect(find.text('4 aulas'), findsNothing);
  });

  testWidgets('home renders rooms returned by its live room loader',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(loadRooms: () async => [room]),
    ));
    await tester.pumpAndSettle();
    expect(find.text('2 Química'), findsOneWidget);
    expect(find.text('Sala 7A'), findsNothing);
  });

  testWidgets(
      'subjects does not substitute a fabricated room for an unknown ID',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: SubjectsScreen(classroomId: 'does-not-exist'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Sala 7A'), findsNothing);
    expect(find.text('Prof. Ana Costa'), findsNothing);
  });

  testWidgets('subjects shows a loaded real room without fake courses',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: SubjectsScreen(
        classroomId: room.id,
        loadRoom: (_) async => room,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('2 Química'), findsWidgets);
    expect(find.text('Matemática'), findsNothing);
  });
}
