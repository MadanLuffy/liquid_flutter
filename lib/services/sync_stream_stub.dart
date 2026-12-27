import 'dart:async';

/// Unified handle for a live SSE sync stream subscription.
class SyncStreamSubscription {
  final Future<void> Function() _cancel;

  const SyncStreamSubscription(this._cancel);

  Future<void> cancel() => _cancel();
}

/// Callback invoked for each parsed SSE `data:` payload.
typedef SyncStreamMessage = void Function(String data);

/// No-op stub; conditional export selects `sync_stream_web.dart` or
/// `sync_stream_io.dart`.
SyncStreamSubscription openSyncStream({
  required String url,
  required SyncStreamMessage onMessage,
  void Function(Object error)? onError,
}) {
  return SyncStreamSubscription(() async {});
}
