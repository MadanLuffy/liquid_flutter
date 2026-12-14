import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'file_pick_helper.dart';

Future<List<PickedFileData>> pickFilesCrossPlatform({
  required List<String> extensions,
  required bool allowMultiple,
  required String dialogTitle,
}) async {
  final files = await FilePicker.pickFiles(
    dialogTitle: dialogTitle,
    type: extensions.isEmpty ? FileType.any : FileType.custom,
    allowedExtensions: extensions.isEmpty ? null : extensions,
  );
  final out = <PickedFileData>[];
  for (final f in files) {
    Uint8List bytes;
    try {
      bytes = await f.readAsBytes();
    } catch (_) {
      bytes = Uint8List(0);
    }
    if (bytes.isNotEmpty) {
      out.add(PickedFileData(f.name, bytes));
    }
    if (!allowMultiple && out.isNotEmpty) break;
  }
  return out;
}

Future<PickedFileData?> pickImageCrossPlatform({
  required String dialogTitle,
}) async {
  final files = await FilePicker.pickFiles(
    dialogTitle: dialogTitle,
    type: FileType.image,
  );
  if (files.isEmpty) return null;
  final f = files.first;
  Uint8List bytes;
  try {
    bytes = await f.readAsBytes();
  } catch (_) {
    bytes = Uint8List(0);
  }
  if (bytes.isEmpty) return null;
  return PickedFileData(f.name, bytes);
}
