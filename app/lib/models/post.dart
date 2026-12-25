class Post {
  final String id;
  final String authorName;
  final String authorRole;
  final String content;
  final DateTime createdAt;
  final PostType type;
  final String? attachmentName;
  final String? attachmentUrl;

  const Post({
    required this.id,
    required this.authorName,
    required this.authorRole,
    required this.content,
    required this.createdAt,
    required this.type,
    this.attachmentName,
    this.attachmentUrl,
  });
}

enum PostType { announcement, material, assignment }
