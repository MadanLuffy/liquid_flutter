import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'sync_stream_stub.dart';

export 'sync_stream_stub.dart' show SyncStreamMessage, SyncStreamSubscription;

/// Web SSE transport backed by the browser's native `EventSource`, using a
/// short-lived stream ticket query parameter (from `SyncApi.fetchStreamTicket`).
SyncStreamSubscription openSyncStream({
  required String url,
  required SyncStreamMessage onMessage,
  void Function(Object error)? onError,
}) {
  final es = web.EventSource(url);
  es.onmessage = (web.MessageEvent event) {
    final data = event.data;
    if (data != null) {
      onMessage('$data');
    }
  }.toJS;
  es.onerror = (web.Event _) {
    onError?.call(StateError('SSE connection interrupted'));
  }.toJS;
  return SyncStreamSubscription(() async {
    es.close();
  });
}
