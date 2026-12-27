/// Collaboration models for Phase 4.2: share roles, live presence rings, and
/// anchored comment threads.
enum ShareRole { view, comment, edit }

extension ShareRoleLabel on ShareRole {
  String get label => switch (this) {
        ShareRole.view => 'Can view',
        ShareRole.comment => 'Can comment',
        ShareRole.edit => 'Can edit',
      };

  bool get canComment => this == ShareRole.comment || this == ShareRole.edit;
  bool get canEdit => this == ShareRole.edit;
}

class CollaboratorPresence {
  final String userId;
  final String displayName;
  final int color;
  final String? selectedCardId;
  final int? activePage;
  final int updatedAt;

  const CollaboratorPresence({
    required this.userId,
    required this.displayName,
    required this.color,
    this.selectedCardId,
    this.activePage,
    required this.updatedAt,
  });

  factory CollaboratorPresence.fromJson(Map<String, dynamic> json) =>
      CollaboratorPresence(
        userId: json['userId'] as String? ?? '',
        displayName: json['displayName'] as String? ?? 'Collaborator',
        color: (json['color'] as num?)?.toInt() ?? 0xFF2563EB,
        selectedCardId: json['selectedCardId'] as String?,
        activePage: (json['activePage'] as num?)?.toInt(),
        updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
      );
}

class CommentReply {
  final String id;
  final String author;
  final String text;
  final int createdAt;

  const CommentReply({
    required this.id,
    required this.author,
    required this.text,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'author': author,
        'text': text,
        'createdAt': createdAt,
      };

  factory CommentReply.fromJson(Map<String, dynamic> json) => CommentReply(
        id: json['id'] as String? ?? '',
        author: json['author'] as String? ?? 'User',
        text: json['text'] as String? ?? '',
        createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
      );
}

class MatterComment {
  final String id;
  final String matterId;
  final String? cardId;
  final String? docId;
  final int? page;
  final String author;
  String text;
  bool resolved;
  final List<CommentReply> replies;
  final int createdAt;

  MatterComment({
    required this.id,
    required this.matterId,
    this.cardId,
    this.docId,
    this.page,
    required this.author,
    required this.text,
    this.resolved = false,
    List<CommentReply>? replies,
    required this.createdAt,
  }) : replies = replies ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'matterId': matterId,
        if (cardId != null) 'cardId': cardId,
        if (docId != null) 'docId': docId,
        if (page != null) 'page': page,
        'author': author,
        'text': text,
        'resolved': resolved,
        'replies': replies.map((r) => r.toJson()).toList(),
        'createdAt': createdAt,
      };

  factory MatterComment.fromJson(Map<String, dynamic> json) => MatterComment(
        id: json['id'] as String? ?? '',
        matterId: json['matterId'] as String? ?? '',
        cardId: json['cardId'] as String?,
        docId: json['docId'] as String?,
        page: (json['page'] as num?)?.toInt(),
        author: json['author'] as String? ?? 'User',
        text: json['text'] as String? ?? '',
        resolved: json['resolved'] == true,
        replies: ((json['replies'] as List?) ?? const [])
            .whereType<Map>()
            .map((r) => CommentReply.fromJson(Map<String, dynamic>.from(r)))
            .toList(),
        createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
      );
}
