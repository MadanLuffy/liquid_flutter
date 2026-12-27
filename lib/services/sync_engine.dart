import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'api_service.dart';
import 'storage_service.dart';
import 'sync_api.dart';
import 'sync_ops.dart';

enum SyncStatusKind { offline, syncing, synced }

/// Stateful offline-first sync engine with persisted outbox, Lamport replica,
/// and exponential backoff retry.
class SyncEngine extends ChangeNotifier {
  SyncEngine._();

  static final SyncEngine instance = SyncEngine._();

  static const String _outboxKey = 'sync_outbox_v1';
  static const String _replicaKey = 'sync_replica_v1';

  SyncReplica _replica = SyncReplica(
    clientId: 'fl_${DateTime.now().microsecondsSinceEpoch}',
  );
  final List<({String matterId, SyncOp op})> _outbox = [];
  final Map<String, int> _lastSeq = {};

  SyncStatusKind _status = SyncStatusKind.offline;
  bool _loaded = false;
  bool _flushing = false;
  Timer? _retryTimer;
  int _retryAttempt = 0;

  SyncReplica get replica => _replica;
  SyncStatusKind get status => _status;
  int get pendingCount => _outbox.length;

  void init() {
    if (_loaded) return;
    _loaded = true;
    final rawRep = StorageService.instance.getString(_replicaKey);
    if (rawRep != null && rawRep.isNotEmpty) {
      try {
        _replica = SyncReplica.fromJson(
          jsonDecode(rawRep) as Map<String, dynamic>,
        );
      } catch (_) {}
    }
    final rawBox = StorageService.instance.getString(_outboxKey);
    if (rawBox != null && rawBox.isNotEmpty) {
      try {
        final list = jsonDecode(rawBox) as List;
        for (final item in list.whereType<Map>()) {
          final m = Map<String, dynamic>.from(item);
          final matterId = m['matterId'] as String? ?? '';
          final opRaw = m['op'];
          if (matterId.isNotEmpty && opRaw is Map) {
            _outbox.add((
              matterId: matterId,
              op: SyncOp.fromJson(Map<String, dynamic>.from(opRaw)),
            ));
          }
        }
      } catch (_) {}
    }
  }

  void _persist() {
    unawaited(
      StorageService.instance.setString(
        _replicaKey,
        jsonEncode(_replica.toJson()),
      ),
    );
    unawaited(
      StorageService.instance.setString(
        _outboxKey,
        jsonEncode([
          for (final e in _outbox)
            {'matterId': e.matterId, 'op': e.op.toJson()},
        ]),
      ),
    );
  }

  void enqueueOp(String matterId, SyncOp op) {
    _outbox.add((matterId: matterId, op: op));
    _persist();
    notifyListeners();
    if (ApiService.hasToken) {
      unawaited(flush());
    }
  }

  Future<void> flush() async {
    if (_flushing || _outbox.isEmpty || !ApiService.hasToken) return;
    _flushing = true;
    _status = SyncStatusKind.syncing;
    notifyListeners();

    try {
      final byMatter = <String, List<SyncOp>>{};
      for (final e in _outbox) {
        byMatter.putIfAbsent(e.matterId, () => <SyncOp>[]).add(e.op);
      }
      for (final entry in byMatter.entries) {
        await SyncApi.pushOps(matterId: entry.key, ops: entry.value);
      }
      _outbox.clear();
      _retryAttempt = 0;
      _status = SyncStatusKind.synced;
      _persist();
    } catch (_) {
      _status = SyncStatusKind.offline;
      _scheduleRetry();
    } finally {
      _flushing = false;
      notifyListeners();
    }
  }

  Future<List<SyncOp>> pull(String matterId) async {
    if (!ApiService.hasToken) return const [];
    final since = _lastSeq[matterId] ?? 0;
    try {
      final res = await SyncApi.pullOps(matterId: matterId, sinceSeq: since);
      _lastSeq[matterId] = res.lastSeq;
      _status = _outbox.isEmpty ? SyncStatusKind.synced : SyncStatusKind.syncing;
      notifyListeners();
      return res.ops;
    } catch (_) {
      _status = SyncStatusKind.offline;
      notifyListeners();
      return const [];
    }
  }

  void _scheduleRetry() {
    _retryTimer?.cancel();
    final sec = (1 << _retryAttempt.clamp(0, 5));
    _retryAttempt++;
    _retryTimer = Timer(Duration(seconds: sec), () {
      unawaited(flush());
    });
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    super.dispose();
  }
}
