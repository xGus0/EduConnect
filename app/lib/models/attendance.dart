import 'package:flutter/material.dart';

class AttendanceRecord {
  final String subjectName;
  final double percentage;
  final int present;
  final int total;
  final Color color;

  const AttendanceRecord({
    required this.subjectName,
    required this.percentage,
    required this.present,
    required this.total,
    required this.color,
  });
}
