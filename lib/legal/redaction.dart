import 'dart:ui';

import '../models/app_models.dart';

/// Phase 5 legal redaction mark stored per document page in normalized 0..1
/// coordinates. When [applied] is true, exports/previews mask the covered area.
class RedactionMark {
  final String id;
  final String docId;
  final int page;
  final List<double> rectNorm; // [x, y, w, h]
  String reason;
  bool applied;
  final int createdAt;

  RedactionMark({
    required this.id,
    required this.docId,
    required this.page,
    required this.rectNorm,
    this.reason = 'Confidential',
    this.applied = false,
    required this.createdAt,
  });

  Rect get rect => rectNorm.length >= 4
      ? Rect.fromLTWH(rectNorm[0], rectNorm[1], rectNorm[2], rectNorm[3])
      : Rect.zero;

  Map<String, dynamic> toJson() => {
        'id': id,
        'docId': docId,
        'page': page,
        'rectNorm': rectNorm,
        'reason': reason,
        'applied': applied,
        'createdAt': createdAt,
      };

  factory RedactionMark.fromJson(Map<String, dynamic> json) => RedactionMark(
        id: json['id'] as String? ?? newId('red_'),
        docId: json['docId'] as String? ?? '',
        page: (json['page'] as num?)?.toInt() ?? 1,
        rectNorm: ((json['rectNorm'] as List?) ?? const [0, 0, 0, 0])
            .whereType<num>()
            .map((e) => e.toDouble())
            .toList(),
        reason: json['reason'] as String? ?? 'Confidential',
        applied: json['applied'] == true,
        createdAt: (json['createdAt'] as num?)?.toInt() ?? nowMs(),
      );
}

/// Masks any text lines overlapped by applied [redactions] on `(docId, page)`
/// so exported plain text or snippets never leak redacted text.
List<DocTextLine> applyRedactionsToLines({
  required List<DocTextLine> lines,
  required List<RedactionMark> redactions,
  required String docId,
  required int page,
  String placeholder = '[REDACTED]',
}) {
  final active = redactions
      .where((r) => r.applied && r.docId == docId && r.page == page)
      .toList();
  if (active.isEmpty) return lines;

  return [
    for (final l in lines)
      if (active.any((r) => r.rect.overlaps(
            Rect.fromLTWH(l.left, l.top, l.width, l.height),
          )))
        DocTextLine(
          text: placeholder,
          left: l.left,
          top: l.top,
          width: l.width,
          height: l.height,
        )
      else
        l,
  ];
}
