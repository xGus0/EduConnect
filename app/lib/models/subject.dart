import 'package:flutter/material.dart';

class Subject {
  final String id;
  final String name;
  final String teacherName;
  final double progress;
  final Color color;
  final IconData icon;
  final String roomCode;
  final int weeklyClasses;
  final String? syllabus;

  const Subject({
    required this.id,
    required this.name,
    required this.teacherName,
    required this.progress,
    required this.color,
    required this.icon,
    this.roomCode = '',
    this.weeklyClasses = 0,
    this.syllabus,
  });
}
