import 'dart:convert';

/// Row-level Lamport CRDT sync protocol matching `liquidtt/src/lib/syncOps.ts`.
/// Every field keeps the Lamport clock of its last write so concurrent edits
/// to different fields converge regardless of delivery order or duplicates.
enum SyncTable {
  matter,
  documents,
  pages,
  bookmarks,
  highlights,
  items,
  connections,
  inkStrokes,
  docLinks,
}

typedef SyncRow = Map<String, dynamic>;

class SyncClock {
  final int rev;
  final String clientId;

  const SyncClock(this.rev, this.clientId);

  static const SyncClock base = SyncClock(0, '');

  bool isLaterThan(SyncClock? other) {
    if (other == null) return true;
    return rev > other.rev || (rev == other.rev && clientId.compareTo(other.clientId) > 0);
  }

  List<dynamic> toJson() => [rev, clientId];

  static SyncClock? fromJson(dynamic raw) {
    if (raw is List && raw.length >= 2 && raw[0] is num && raw[1] is String) {
      return SyncClock((raw[0] as num).toInt(), raw[1] as String);
    }
    return null;
  }
}

class SyncOp {
  final SyncTable table;
  final String id;
  final int rev;
  final String clientId;
  final int ts;
  final Map<String, dynamic>? patch;
  final bool full;
  final bool deleted;

  const SyncOp({
    required this.table,
    required this.id,
    required this.rev,
    required this.clientId,
    required this.ts,
    this.patch,
    this.full = false,
    this.deleted = false,
  });

  SyncClock get clock => SyncClock(rev, clientId);

  Map<String, dynamic> toJson() => {
        'table': table.name,
        'id': id,
        'rev': rev,
        'clientId': clientId,
        'ts': ts,
        if (patch != null) 'patch': patch,
        if (full) 'full': true,
        if (deleted) 'deleted': true,
      };

  factory SyncOp.fromJson(Map<String, dynamic> json) {
    final tableName = json['table'] as String? ?? 'items';
    final table = SyncTable.values.firstWhere(
      (t) => t.name == tableName,
      orElse: () => SyncTable.items,
    );
    return SyncOp(
      table: table,
      id: json['id'] as String? ?? '',
      rev: (json['rev'] as num?)?.toInt() ?? 0,
      clientId: json['clientId'] as String? ?? '',
      ts: (json['ts'] as num?)?.toInt() ?? 0,
      patch: json['patch'] is Map
          ? Map<String, dynamic>.from(json['patch'] as Map)
          : null,
      full: json['full'] == true,
      deleted: json['deleted'] == true,
    );
  }
}

class RowClockState {
  final Map<String, SyncClock> fields;
  SyncClock? born;
  SyncClock? del;
  SyncRow? ghost;

  RowClockState({
    Map<String, SyncClock>? fields,
    this.born,
    this.del,
    this.ghost,
  }) : fields = fields ?? {};

  Map<String, dynamic> toJson() => {
        'f': fields.map((k, v) => MapEntry(k, v.toJson())),
        if (born != null) 'born': born!.toJson(),
        if (del != null) 'del': del!.toJson(),
        if (ghost != null) 'ghost': ghost,
      };

  factory RowClockState.fromJson(Map<String, dynamic> json) {
    final fields = <String, SyncClock>{};
    final rawF = json['f'];
    if (rawF is Map) {
      for (final e in rawF.entries) {
        final c = SyncClock.fromJson(e.value);
        if (c != null) fields['${e.key}'] = c;
      }
    }
    return RowClockState(
      fields: fields,
      born: SyncClock.fromJson(json['born']),
      del: SyncClock.fromJson(json['del']),
      ghost: json['ghost'] is Map
          ? Map<String, dynamic>.from(json['ghost'] as Map)
          : null,
    );
  }
}

class SyncReplica {
  final String clientId;
  int clock;
  final Map<String, RowClockState> rows;

  SyncReplica({
    required this.clientId,
    this.clock = 0,
    Map<String, RowClockState>? rows,
  }) : rows = rows ?? {};

  static String rowKey(SyncTable table, String id) => '${table.name}/$id';

  RowClockState stateFor(SyncTable table, String id, {bool existsLocally = false}) {
    final k = rowKey(table, id);
    final st = rows.putIfAbsent(k, RowClockState.new);
    if (existsLocally && st.born == null) st.born = SyncClock.base;
    return st;
  }

  Map<String, dynamic> toJson() => {
        'clientId': clientId,
        'clock': clock,
        'rows': rows.map((k, v) => MapEntry(k, v.toJson())),
      };

  factory SyncReplica.fromJson(Map<String, dynamic> json) {
    final rows = <String, RowClockState>{};
    final rawRows = json['rows'];
    if (rawRows is Map) {
      for (final e in rawRows.entries) {
        if (e.value is Map) {
          rows['${e.key}'] =
              RowClockState.fromJson(Map<String, dynamic>.from(e.value as Map));
        }
      }
    }
    return SyncReplica(
      clientId: json['clientId'] as String? ?? 'client_0',
      clock: (json['clock'] as num?)?.toInt() ?? 0,
      rows: rows,
    );
  }
}

bool _jsonEqual(dynamic a, dynamic b) {
  if (identical(a, b) || a == b) return true;
  if (a == null || b == null) return false;
  if (a is! Map && a is! List) return false;
  return jsonEncode(a) == jsonEncode(b);
}

/// Computes field-level diff between [prev] and [next]; `null` clears a removed field.
Map<String, dynamic>? diffSyncRow(SyncRow prev, SyncRow next) {
  final patch = <String, dynamic>{};
  for (final k in next.keys) {
    if (k == 'id') continue;
    if (!_jsonEqual(prev[k], next[k])) {
      patch[k] = next[k];
    }
  }
  for (final k in prev.keys) {
    if (k == 'id') continue;
    if (!next.containsKey(k)) {
      patch[k] = null;
    }
  }
  return patch.isEmpty ? null : patch;
}

Map<String, dynamic> _wholeRow(SyncRow row) => {
      for (final e in row.entries)
        if (e.key != 'id') e.key: e.value,
    };

/// Records a local create, edit, or delete and returns the [SyncOp] to queue.
SyncOp? recordLocalOp(
  SyncReplica rep,
  SyncTable table,
  String id, {
  SyncRow? prev,
  SyncRow? next,
  int? ts,
}) {
  if (prev == null && next == null) return null;
  final nowTs = ts ?? DateTime.now().millisecondsSinceEpoch;
  final st = rep.stateFor(table, id, existsLocally: prev != null);

  if (next == null) {
    rep.clock += 1;
    final clk = SyncClock(rep.clock, rep.clientId);
    st.del = clk;
    st.ghost = Map<String, dynamic>.from(prev!);
    return SyncOp(
      table: table,
      id: id,
      rev: rep.clock,
      clientId: rep.clientId,
      ts: nowTs,
      deleted: true,
    );
  }

  final isCreate = prev == null;
  final patch = isCreate ? _wholeRow(next) : diffSyncRow(prev, next);
  if (patch == null || patch.isEmpty) return null;

  rep.clock += 1;
  final clk = SyncClock(rep.clock, rep.clientId);
  if (isCreate) st.born = clk;
  for (final k in patch.keys) {
    st.fields[k] = clk;
  }
  return SyncOp(
    table: table,
    id: id,
    rev: rep.clock,
    clientId: rep.clientId,
    ts: nowTs,
    patch: patch,
    full: isCreate,
  );
}

/// Applies a remote [SyncOp] onto [current] row state using field-level LWW
/// clocks. Returns the updated row (or `null` if deleted).
SyncRow? applyRemoteOp(
  SyncReplica rep,
  SyncOp op, {
  SyncRow? current,
}) {
  if (op.rev > rep.clock) rep.clock = op.rev;
  final clk = op.clock;
  final st = rep.stateFor(op.table, op.id, existsLocally: current != null);

  if (op.deleted) {
    if (clk.isLaterThan(st.del)) {
      st.del = clk;
      if (current != null) st.ghost = Map<String, dynamic>.from(current);
    }
    final alive = st.born != null && (st.del == null || st.born!.isLaterThan(st.del));
    return alive ? current : null;
  }

  final working = current != null
      ? Map<String, dynamic>.from(current)
      : (st.ghost != null
          ? Map<String, dynamic>.from(st.ghost!)
          : <String, dynamic>{'id': op.id});

  if (op.full && clk.isLaterThan(st.born)) {
    st.born = clk;
  }

  final patch = op.patch;
  if (patch != null) {
    for (final e in patch.entries) {
      if (e.key == 'id') continue;
      if (clk.isLaterThan(st.fields[e.key])) {
        st.fields[e.key] = clk;
        if (e.value == null) {
          working.remove(e.key);
        } else {
          working[e.key] = e.value;
        }
      }
    }
  }

  final alive = st.born == null || st.del == null || st.born!.isLaterThan(st.del);
  if (!alive) {
    st.ghost = working;
    return null;
  }
  st.ghost = null;
  return working;
}
