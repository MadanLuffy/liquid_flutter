import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_flutter/services/sync_ops.dart';

void main() {
  group('sync_ops CRDT convergence', () {
    test('concurrent edits to different fields both survive regardless of order', () {
      final repA = SyncReplica(clientId: 'client_a');
      final repB = SyncReplica(clientId: 'client_b');

      final base = {'id': 'e1', 'note': 'initial', 'tag': 'key-fact', 'x': 10};
      final opA = recordLocalOp(
        repA,
        SyncTable.items,
        'e1',
        prev: base,
        next: {'id': 'e1', 'note': 'edited by A', 'tag': 'key-fact', 'x': 10},
      )!;
      final opB = recordLocalOp(
        repB,
        SyncTable.items,
        'e1',
        prev: base,
        next: {'id': 'e1', 'note': 'initial', 'tag': 'damages', 'x': 10},
      )!;

      // Apply A then B
      final repAB = SyncReplica(clientId: 'observer_1');
      var rowAB = applyRemoteOp(repAB, opA, current: base);
      rowAB = applyRemoteOp(repAB, opB, current: rowAB);

      // Apply B then A
      final repBA = SyncReplica(clientId: 'observer_2');
      var rowBA = applyRemoteOp(repBA, opB, current: base);
      rowBA = applyRemoteOp(repBA, opA, current: rowBA);

      expect(rowAB, rowBA);
      expect(rowAB?['note'], 'edited by A');
      expect(rowAB?['tag'], 'damages');
    });

    test('same-field conflict breaks ties deterministically by clientId', () {
      final repA = SyncReplica(clientId: 'client_a');
      final repB = SyncReplica(clientId: 'client_b');
      final base = {'id': 'n1', 'text': 'old'};

      final opA = recordLocalOp(
        repA,
        SyncTable.items,
        'n1',
        prev: base,
        next: {'id': 'n1', 'text': 'from A'},
      )!;
      final opB = recordLocalOp(
        repB,
        SyncTable.items,
        'n1',
        prev: base,
        next: {'id': 'n1', 'text': 'from B'},
      )!;

      final rep1 = SyncReplica(clientId: 'obs1');
      var r1 = applyRemoteOp(rep1, opA, current: base);
      r1 = applyRemoteOp(rep1, opB, current: r1);

      final rep2 = SyncReplica(clientId: 'obs2');
      var r2 = applyRemoteOp(rep2, opB, current: base);
      r2 = applyRemoteOp(rep2, opA, current: r2);

      expect(r1?['text'], 'from B');
      expect(r2?['text'], 'from B');
    });

    test('delete removes row and duplicate ops are idempotent', () {
      final repA = SyncReplica(clientId: 'client_a');
      final create = recordLocalOp(
        repA,
        SyncTable.highlights,
        'h1',
        next: {'id': 'h1', 'text': 'hello'},
      )!;
      final del = recordLocalOp(
        repA,
        SyncTable.highlights,
        'h1',
        prev: {'id': 'h1', 'text': 'hello'},
      )!;

      final obs = SyncReplica(clientId: 'obs');
      var row = applyRemoteOp(obs, create);
      expect(row?['text'], 'hello');
      row = applyRemoteOp(obs, del, current: row);
      expect(row, isNull);
      // Duplicate delete is idempotent
      row = applyRemoteOp(obs, del, current: row);
      expect(row, isNull);
    });
  });
}
