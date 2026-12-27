import '../models/app_models.dart';
import 'sync_ops.dart';

/// Bidirectional row mappers converting Flutter models to/from the row shapes
/// used by `liquidtt/server/sync.mjs` so Flutter and React clients interoperate.
class SyncRowMappers {
  SyncRowMappers._();

  static SyncRow matterToRow(Matter m) => {
        'id': m.id,
        'name': m.name,
        'folderId': m.folderId,
        'owner': m.owner,
        'updatedAt': m.updatedAt,
      };

  static SyncRow docToRow(MatterDoc d) => {
        'id': d.id,
        'name': d.name,
        'kind': d.kind,
        'pageCount': d.pageCount,
        'size': d.size,
        'shortName': d.shortName,
        'exhibit': d.exhibit,
        'batesPrefix': d.batesPrefix,
        'batesStart': d.batesStart,
        'batesDigits': d.batesDigits,
        'hiddenPages': d.hiddenPages,
        'pageOrder': d.pageOrder,
        'squeeze': d.squeeze,
      };

  /// Splits `MatterDoc.pageTexts`, `pageTextLines`, and `pageRotations` into
  /// individual `pages` rows matching the React sync schema.
  static List<SyncRow> pagesForDoc(MatterDoc d) {
    final pageNums = <int>{
      ...d.pageTexts.keys,
      ...d.pageTextLines.keys,
      ...d.pageRotations.keys,
    }.toList()
      ..sort();
    return [
      for (final p in pageNums)
        {
          'id': '${d.id}_$p',
          'docId': d.id,
          'page': p,
          'text': d.pageTexts[p] ?? '',
          if (d.pageTextLines[p]?.isNotEmpty ?? false)
            'lines': d.pageTextLines[p]!.map((l) => l.toJson()).toList(),
          if (d.pageRotations.containsKey(p)) 'rotation': d.pageRotations[p],
        },
    ];
  }

  static SyncRow highlightToRow(PdfHighlight h) => {'id': h.id, ...h.toJson()};
  static PdfHighlight highlightFromRow(SyncRow r) => PdfHighlight.fromJson(r);

  static SyncRow excerptToRow(Excerpt e) =>
      {'id': e.id, 'itemType': 'excerpt', ...e.toJson()};
  static Excerpt excerptFromRow(SyncRow r) => Excerpt.fromJson(r);

  static SyncRow noteToRow(StickyNote n) =>
      {'id': n.id, 'itemType': 'note', ...n.toJson()};
  static StickyNote noteFromRow(SyncRow r) => StickyNote.fromJson(r);

  static SyncRow linkToRow(CanvasLink l) => {'id': l.id, ...l.toJson()};
  static CanvasLink linkFromRow(SyncRow r) => CanvasLink.fromJson(r);

  static SyncRow strokeToRow(CanvasStroke s) => {'id': s.id, ...s.toJson()};
  static CanvasStroke strokeFromRow(SyncRow r) => CanvasStroke.fromJson(r);

  static SyncRow bookmarkToRow(DocBookmark b) => {'id': b.id, ...b.toJson()};
  static DocBookmark bookmarkFromRow(SyncRow r) => DocBookmark.fromJson(r);

  static SyncRow docLinkToRow(DocLink l) => {'id': l.id, ...l.toJson()};
  static DocLink docLinkFromRow(SyncRow r) => DocLink.fromJson(r);
}
