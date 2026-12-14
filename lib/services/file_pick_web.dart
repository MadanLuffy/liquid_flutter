import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'file_pick_helper.dart';

Future<List<PickedFileData>> _runWebInput({
  required String accept,
  required bool allowMultiple,
}) async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = accept
    ..multiple = allowMultiple
    ..style.display = 'none';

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

  onChange = ((web.Event _) async {
    if (done) return;
    done = true;
    final list = input.files;
    final out = <PickedFileData>[];
    if (list != null) {
      for (var i = 0; i < list.length; i++) {
        final file = list.item(i);
        if (file == null) continue;
        try {
          final buf = await file.arrayBuffer().toDart;
          final bytes = buf.toDart.asUint8List();
          if (bytes.isNotEmpty) {
            out.add(PickedFileData(file.name, bytes));
          }
        } catch (_) {}
      }
    }
    cleanup();
    if (!completer.isCompleted) completer.complete(out);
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
