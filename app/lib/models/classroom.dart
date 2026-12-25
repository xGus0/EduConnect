import 'package:flutter/material.dart';

class Classroom {
  final String id;
  final String name;
  final String period;
  final int studentCount;
  final Color accentColor;
  final String teacherName;
  final String roomCode;
  final int subjectCount;
  final String status;

  const Classroom({
    required this.id,
    required this.name,
    required this.period,
    required this.studentCount,
    required this.accentColor,
    required this.teacherName,
    this.roomCode = '',
    this.subjectCount = 0,
    this.status = 'Ativa',
  });
}
