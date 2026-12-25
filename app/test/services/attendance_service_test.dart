import 'package:flutter_test/flutter_test.dart';
import 'package:educonnect/services/attendance_service.dart';

void main() {
  group('AttendanceStudent and AttendanceSessionData unit tests', () {
    test('AttendanceStudent parses from JSON with correct statuses', () {
      final s1 = AttendanceStudent.fromJson({
        'account_id': '90000100000001',
        'name': 'Alex Henrique Santos de Oliveira',
        'username': 'alex_fixture',
        'status': 'present',
        'role': 'student',
      });
      expect(s1.accountId, '90000100000001');
      expect(s1.name, 'Alex Henrique Santos de Oliveira');
      expect(s1.status, AttendanceStatus.present);

      final s2 = AttendanceStudent.fromJson({
        'account_id': '90000100000003',
        'name': 'Marina Ribeiro Almeida',
        'username': 'marina_fixture',
        'status': 'absent',
        'role': 'student',
      });
      expect(s2.status, AttendanceStatus.absent);

      final s3 = AttendanceStudent.fromJson({
        'account_id': '90000100000004',
        'name': 'Outro Aluno',
        'username': 'outro',
        'status': 'justified',
        'role': 'student',
      });
      expect(s3.status, AttendanceStatus.justified);

      final s4 = AttendanceStudent.fromJson({
        'account_id': '90000100000005',
        'name': 'Aluno Sem Registro',
        'username': 'semregistro',
        'role': 'student',
      });
      expect(s4.status, isNull,
          reason: 'Student without attendance record must have null status, never assumed absent');
    });

    test('AttendanceSessionData computes KPIs accurately', () {
      final session = AttendanceSessionData(
        roomId: 'room-1',
        date: DateTime(2026, 10, 4),
        students: [
          AttendanceStudent(
            accountId: '1',
            name: 'Aluno 1',
            username: 'a1',
            role: 'student',
            status: AttendanceStatus.present,
          ),
          AttendanceStudent(
            accountId: '2',
            name: 'Aluno 2',
            username: 'a2',
            role: 'student',
            status: AttendanceStatus.absent,
          ),
          AttendanceStudent(
            accountId: '3',
            name: 'Aluno 3',
            username: 'a3',
            role: 'student',
            status: AttendanceStatus.justified,
          ),
          AttendanceStudent(
            accountId: '4',
            name: 'Aluno 4',
            username: 'a4',
            role: 'student',
            status: AttendanceStatus.present,
          ),
        ],
      );

      expect(session.totalCount, 4);
      expect(session.presentCount, 2);
      expect(session.absentCount, 1);
      expect(session.justifiedCount, 1);
      expect(session.presencePercentage, 50.0);
    });

    test('toJson generates expected payload for RPC', () {
      final student = AttendanceStudent(
        accountId: '90000100000001',
        name: 'Alex Henrique',
        username: 'alex_fixture',
        role: 'student',
        status: AttendanceStatus.present,
        notes: 'Chegou no horário',
      );
      final json = student.toJson();
      expect(json['account_id'], '90000100000001');
      expect(json['status'], 'present');
      expect(json['notes'], 'Chegou no horário');
    });

    test('AttendanceSessionData supports slotsCount and scope', () {
      final session = AttendanceSessionData(
        roomId: 'room-1',
        date: DateTime(2026, 10, 20),
        slotsCount: 2,
        scope: 'self',
        students: [
          AttendanceStudent(
            accountId: '1',
            name: 'Aluno 1',
            username: 'a1',
            role: 'student',
            status: AttendanceStatus.present,
          ),
        ],
      );
      expect(session.slotsCount, 2);
      expect(session.scope, 'self');
      expect(session.isAvailable, isTrue);
    });

    test('AttendanceSessionData handles unrecorded students without assuming absent', () {
      final session = AttendanceSessionData(
        roomId: 'room-1',
        date: DateTime(2026, 10, 20),
        students: [
          AttendanceStudent(
            accountId: '1',
            name: 'Aluno 1',
            username: 'a1',
            role: 'student',
            status: AttendanceStatus.present,
          ),
          AttendanceStudent(
            accountId: '2',
            name: 'Aluno 2',
            username: 'a2',
            role: 'student',
            status: null,
          ),
        ],
      );
      expect(session.totalCount, 2);
      expect(session.presentCount, 1);
      expect(session.absentCount, 0, reason: 'Unrecorded student must NOT count as absent');
      expect(session.unrecordedCount, 1);
      expect(session.presencePercentage, 100.0,
          reason: 'Presence percentage among recorded students is 100%');
    });

    test('loadAttendance fails closed with scope self, empty students and isAvailable false on network/auth error', () async {
      final session = await AttendanceService.loadAttendance(
        roomId: 'invalid-room',
        date: DateTime(2026, 10, 20),
      );
      expect(session.isAvailable, isFalse);
      expect(session.scope, 'self',
          reason: 'Error/invalid scope must fail closed to self, never granting room save privileges');
      expect(session.students, isEmpty);
    });

    test('saveAttendance returns false when no student has an explicit status', () async {
      final unrecorded = [
        AttendanceStudent(
          accountId: '1',
          name: 'Aluno 1',
          username: 'a1',
          role: 'student',
          status: null,
        ),
      ];
      final saved = await AttendanceService.saveAttendance(
        roomId: 'room-1',
        date: DateTime(2026, 10, 20),
        students: unrecorded,
      );
      expect(saved, isFalse,
          reason: 'Cannot save attendance session without any explicit student status');
    });

    test('loadSummary returns honest empty state on failure without fictitious metrics', () async {
      // Calling with invalid room or when offline should never return 91.5% or 54/59
      final summary = await AttendanceService.loadSummary(roomId: 'non-existent-room');
      final total = summary['total'] as Map<String, dynamic>?;
      expect(total, isNotNull);
      expect(total?['frequencia_pct'], isNull,
          reason: 'Zero/error frequency must be null, never fictitious 91.5%');
      expect(total?['presentes'], 0,
          reason: 'Presentes must be 0 on error, never fictitious 54');
      expect(total?['aulas_dadas'], 0,
          reason: 'Aulas dadas must be 0 on error, never fictitious 59');
      expect(summary['por_disciplina'], isEmpty);
      expect(summary['is_available'], isFalse);
    });
  });
}
