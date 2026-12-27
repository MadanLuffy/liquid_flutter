export 'sync_stream_stub.dart'
    if (dart.library.js_interop) 'sync_stream_web.dart'
    if (dart.library.io) 'sync_stream_io.dart';
