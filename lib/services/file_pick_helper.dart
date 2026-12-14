import 'dart:typed_data';

import 'file_pick_native.dart'
    if (dart.library.js_interop) 'file_pick_web.dart' as impl;

class PickedFileData {
  final String name;
  final Uint8List bytes;

  const PickedFileData(this.name, this.bytes);
}

Future<List<PickedFileData>> pickDocumentFiles({
  List<String> extensions = const ['pdf'],
  bool allowMultiple = true,
  String dialogTitle = 'Open files',
}) =>
    impl.pickFilesCrossPlatform(
      extensions: extensions,
      allowMultiple: allowMultiple,
      dialogTitle: dialogTitle,
    );

Future<PickedFileData?> pickImageFile({String dialogTitle = 'Pick an image'}) =>
    impl.pickImageCrossPlatform(dialogTitle: dialogTitle);
