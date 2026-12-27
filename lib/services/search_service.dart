import 'dart:async';
import 'dart:convert';

import '../models/app_models.dart';
import 'search_index.dart';
import 'storage_service.dart';

/// Cached matter-level and library-wide full-text search service backed by
/// [SearchEngine]. Re-indexes only when a matter's document revision changes
/// and persists lightweight index snapshots in Hive via [StorageService].
class SearchService {
  SearchService._();

  static final SearchService instance = SearchService._();

  static const String _keyPrefix = 'search_idx_';
  final Map<String, ({int stamp, SearchEngine engine})> _matterCache = {};

  int _stampFor(Matter matter) {
    var h = matter.docs.length;
    for (final d in matter.docs) {
      h = h * 31 + d.id.hashCode;
      h = h * 31 + d.pageCount;
      h = h * 31 + d.pageTexts.length;
    }
    return h ^ matter.excerpts.length ^ matter.notes.length;
  }

  void _persistSnapshot(String matterId, int stamp) {
    unawaited(
      StorageService.instance.setString(
        '$_keyPrefix$matterId',
        jsonEncode({'stamp': stamp, 'ts': nowMs()}),
      ),
    );
  }

  SearchEngine engineForMatter(Matter matter) {
    final stamp = _stampFor(matter);
    final cached = _matterCache[matter.id];
    if (cached != null && cached.stamp == stamp) return cached.engine;

    final engine = SearchEngine();
    for (final doc in matter.docs) {
      final pages = <IndexPage>[];
      for (final entry in doc.pageTexts.entries) {
        if (entry.value.trim().isNotEmpty) {
          pages.add(IndexPage(page: entry.key, text: entry.value));
        }
      }
      if (pages.isNotEmpty) {
        engine.upsert(doc.id, pages);
      }
    }
    _matterCache[matter.id] = (stamp: stamp, engine: engine);
    _persistSnapshot(matter.id, stamp);
    return engine;
  }

  void invalidateMatter(String matterId) {
    _matterCache.remove(matterId);
  }

  void clear() {
    _matterCache.clear();
  }

  SearchResult searchMatter(
    Matter matter,
    String query, {
    int limit = 120,
    String? documentId,
  }) {
    return engineForMatter(matter).search(
      query,
      limit: limit,
      documentId: documentId,
    );
  }

  /// Searches matter names, document names, excerpt text, and notes across
  /// the entire library.
  List<({Matter matter, String? docId, int? page, String label, String snippet})>
      searchLibrary(List<Matter> matters, String query, {int limit = 40}) {
    final q = query.trim().toLowerCase();
    if (q.length < 2) return const [];
    final out = <({
      Matter matter,
      String? docId,
      int? page,
      String label,
      String snippet,
    })>[];
    for (final m in matters) {
      if (out.length >= limit) break;
      if (m.name.toLowerCase().contains(q)) {
        out.add((
          matter: m,
          docId: null,
          page: null,
          label: m.name,
          snippet: '${m.docs.length} doc(s) · ${m.excerpts.length} excerpt(s)',
        ));
      }
      for (final d in m.docs) {
        if (out.length >= limit) break;
        if (d.name.toLowerCase().contains(q)) {
          out.add((
            matter: m,
            docId: d.id,
            page: 1,
            label: d.name,
            snippet: 'Document in ${m.name}',
          ));
        }
      }
      for (final e in m.excerpts) {
        if (out.length >= limit) break;
        final text = e.displayText;
        if (text.toLowerCase().contains(q)) {
          out.add((
            matter: m,
            docId: e.docId,
            page: e.page,
            label: '${e.docName} · p.${e.page}',
            snippet: makeSnippet(text, findSearchMatches(text, q)).snippet,
          ));
        }
      }
      for (final n in m.notes) {
        if (out.length >= limit) break;
        if (n.text.toLowerCase().contains(q)) {
          out.add((
            matter: m,
            docId: null,
            page: null,
            label: 'Note in ${m.name}',
            snippet: makeSnippet(n.text, findSearchMatches(n.text, q)).snippet,
          ));
        }
      }
    }
    return out;
  }
}
