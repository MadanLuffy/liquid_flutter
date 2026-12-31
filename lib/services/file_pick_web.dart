import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'file_pick_helper.dart';

Future<Uint8List?> _readFileBytes(web.File file) {
  final completer = Completer<Uint8List?>();
  final reader = web.FileReader();

  late final JSFunction onLoad;
  late final JSFunction onError;

  void cleanup() {
    reader.removeEventListener('load', onLoad);
    reader.removeEventListener('error', onError);
    reader.removeEventListener('abort', onError);
  }

  onLoad = ((web.Event _) {
    cleanup();
    if (completer.isCompleted) return;
    try {
      final result = reader.result;
      if (result != null && result.isA<JSArrayBuffer>()) {
        final bytes = (result as JSArrayBuffer).toDart.asUint8List();
        completer.complete(bytes.isNotEmpty ? Uint8List.fromList(bytes) : null);
        return;
      }
      completer.complete(null);
    } catch (_) {
      completer.complete(null);
    }
  }).toJS;

  onError = ((web.Event _) {
    cleanup();
    if (!completer.isCompleted) completer.complete(null);
  }).toJS;

  reader.addEventListener('load', onLoad);
  reader.addEventListener('error', onError);
  reader.addEventListener('abort', onError);
  reader.readAsArrayBuffer(file);
  return completer.future;
}

Future<List<PickedFileData>> _runWebInput({
  required String accept,
  required bool allowMultiple,
}) async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = accept
    ..multiple = allowMultiple;
  input.style
    ..position = 'fixed'
    ..left = '-9999px'
    ..top = '0'
    ..width = '1px'
    ..height = '1px'
    ..opacity = '0';

  web.document.body?.appendChild(input);

  final completer = Completer<List<PickedFileData>>();
  var done = false;

  late final JSFunction onChange;
  late final JSFunction onCancel;

  void cleanup() {
    input.removeEventListener('change', onChange);
    input.removeEventListener('cancel', onCancel);
    input.remove();
  }

  Future<void> readAll(web.FileList? list) async {
    final out = <PickedFileData>[];
    if (list != null) {
      for (var i = 0; i < list.length; i++) {
        final file = list.item(i);
        if (file == null) continue;
        final bytes = await _readFileBytes(file);
        if (bytes != null && bytes.isNotEmpty) {
          out.add(PickedFileData(file.name, bytes));
        }
      }
    }
    cleanup();
    if (!completer.isCompleted) completer.complete(out);
  }

  // Must be synchronous for dart2js strict JS interop.
  onChange = ((web.Event _) {
    if (done) return;
    done = true;
    unawaited(readAll(input.files));
  }).toJS;

  onCancel = ((web.Event _) {
    if (done) return;
    done = true;
    cleanup();
    if (!completer.isCompleted) completer.complete(const []);
  }).toJS;

  input.addEventListener('change', onChange);
  input.addEventListener('cancel', onCancel);
  input.click();

  return completer.future;
}

Future<List<PickedFileData>> pickFilesCrossPlatform({
  required List<String> extensions,
  required bool allowMultiple,
  required String dialogTitle,
}) {
  final parts = <String>[
    for (final ext in extensions) '.$ext',
    if (extensions.contains('pdf')) 'application/pdf',
  ];
  return _runWebInput(
    accept: parts.isEmpty ? '*/*' : parts.join(','),
    allowMultiple: allowMultiple,
  );
}

Future<PickedFileData?> pickImageCrossPlatform({
  required String dialogTitle,
}) async {
  final list = await _runWebInput(accept: 'image/*', allowMultiple: false);
  return list.firstOrNull;
}
