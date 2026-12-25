import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/models/subject.dart';
import 'package:educonnect/screens/subject_detail_screen.dart';

const subject = Subject(id:'quim-bio-2', name:'Biologia II', teacherName:'', progress:0, color:Colors.blue, icon:Icons.book);
const item = SubjectScheduleItem(id:'a',title:'Aula',dayOfWeek:'Segunda',timeRange:'07:30 - 08:20',room:'');
void main() {
 test('subject class already started advances to next week', () {
  final event = item.toCalendarEvent(subjectName:'Biologia',subjectId:'bio', now:DateTime.utc(2026,10,5,13));
  expect(event.startsAt!.toUtc(),DateTime.utc(2026,10,12,10,30));
 });
 testWidgets('empty authoritative materials are not replaced by snapshot', (t) async {
  await t.pumpWidget(MaterialApp(home:SubjectDetailScreen(subjectId:subject.id, subject:subject, scheduleItems:const [], loadMaterials:(_) async => [])));
  await t.pumpAndSettle();
  expect(find.text('Nenhum material publicado'),findsOneWidget);
 });
 testWidgets('ICS without delivery never claims export success', (t) async {
  await t.pumpWidget(MaterialApp(home:SubjectDetailScreen(subjectId:subject.id, subject:subject, materials:const [], scheduleItems:const [item])));
  await t.pumpAndSettle();
  await t.tap(find.byTooltip('Exportar ICS'));
  await t.pumpAndSettle();
  expect(find.textContaining('Nenhum arquivo foi salvo'),findsOneWidget);
 });
 testWidgets('missing material URL never announces download', (t) async {
  await t.pumpWidget(MaterialApp(home:SubjectDetailScreen(subjectId:subject.id, subject:subject, materials:const [SubjectMaterial(id:'x', title:'Original',uploadDate:'',fileSize:'')], scheduleItems:const [])));
  await t.pumpAndSettle();
  await t.tap(find.byKey(const ValueKey('material-menu-x')));
  await t.pumpAndSettle();
  await t.tap(find.text('Baixar arquivo'));
  await t.pumpAndSettle();
  expect(find.text('Não foi possível abrir o arquivo original.'),findsOneWidget);
 });
}
