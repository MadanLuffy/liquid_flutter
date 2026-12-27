import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'sync_stream_stub.dart';

export 'sync_stream_stub.dart' show SyncStreamMessage, SyncStreamSubscription;

/// Native (iOS / Android / desktop) SSE transport using a streamed HTTP GET
/// connection that parses standard `data:` event lines.
SyncStreamSubscription openSyncStream({
  required String url,
  required SyncStreamMessage onMessage,
  void Function(Object error)? onError,
}) {
  final client = http.Client();
  var closed = false;

  unawaited(() async {
    try {
      final req = http.Request('GET', Uri.parse(url));
      req.headers['Accept'] = 'text/event-stream';
      final resp = await client.send(req);
      final lines = resp.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final line in lines) {
        if (closed) break;
        if (line.startsWith('data:')) {
          final payload = line.substring(5).trim();
          if (payload.isNotEmpty) onMessage(payload);
        }
      }
    } catch (e) {
      if (!closed) onError?.call(e);
    } finally {
      client.close();
    }
  }());

  return SyncStreamSubscription(() async {
    closed = true;
    client.close();
  });
}
