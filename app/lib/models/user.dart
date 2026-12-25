enum UserRole { student, leader, admin }

class User {
  final String id;
  final String name;
  final String publicId;
  final String avatarUrl;
  final UserRole role;
  final String? classroomId;

  const User({
    required this.id,
    required this.name,
    required this.publicId,
    required this.avatarUrl,
    required this.role,
    this.classroomId,
  });

  bool get isLeader => role == UserRole.leader;
  bool get isAdmin => role == UserRole.admin;
}
