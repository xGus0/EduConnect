import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/screens/agenda_screen.dart';
import 'package:educonnect/services/quimica_data.dart';

void main() {
  test('Fortaleza counter counts not-yet-started periods at exact boundaries',
      () {
    // 05/10 is a regular Monday, with eight active periods.
    const cases = <String, int>{
      '08:39': 7,
      '08:40': 7,
      '08:40:01': 6,
      '09:40': 6,
      '10:59': 5,
      '11:00': 5,
      '11:00:01': 4,
      '12:00': 4,
      '12:30': 4,
      '16:49': 1,
      '16:50': 1,
      '16:50:01': 0,
      '17:50': 0,
    };
    for (final entry in cases.entries) {
      final time = entry.key.split(':').map(int.parse).toList();
      final instant = DateTime.utc(
          2026, 10, 5, time[0] + 3, time[1], time.length == 3 ? time[2] : 0);
      expect(AgendaEventBuilder.remainingToday(instant), entry.value,
          reason: entry.key);
      expect(AgendaEventBuilder.remainingToday(instant.toLocal()), entry.value,
          reason: 'same instant in device zone');
    }
  });
  test(
      'free slots and holidays are never counted and literal bounds stay intact',
      () {
    expect(AgendaEventBuilder.remainingToday(DateTime.utc(2026, 10, 9, 15)), 0);
    expect(AgendaEventBuilder.remainingToday(DateTime.utc(2026, 11, 2, 10)), 0);
    final monday = AgendaEventBuilder.classesOn(DateTime(2026, 10, 5));
    expect(monday.map((s) => '${s.startTime}-${s.endTime}'), [
      '07:40-08:39',
      '08:40-09:39',
      '10:00-10:59',
      '11:00-12:00',
      '13:30-14:29',
      '14:30-15:29',
      '15:50-16:49',
      '16:50-17:50',
    ]);
    expect(QuimicaData.weeklySlots.length, 40);
  });
}
