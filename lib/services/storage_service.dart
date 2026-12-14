import 'dart:typed_data';

import 'package:hive_ce_flutter/hive_flutter.dart';

/// Thin, cross-platform persistence layer.
///
/// Uses Hive (IndexedDB on web, files on desktop/mobile) so the whole app keeps
/// working offline with no backend required.
class StorageService {
  StorageService._();

  static final StorageService instance = StorageService._();
  static const String _boxName = 'briefly_v1';

  late Box<dynamic> _box;
  final Map<String, Object?> _mem = {};
  bool _ready = false;

  bool get ready => _ready;

  Future<void> init() async {
    if (_ready) return;
    await Hive.initFlutter();
    _box = await Hive.openBox<dynamic>(_boxName);
    _ready = true;
  }

  String? getString(String key) {
    final value = _ready ? _box.get(key) : _mem[key];
    return value is String ? value : null;
  }

  Future<void> setString(String key, String value) async {
    if (_ready) {
      await _box.put(key, value);
    } else {
      _mem[key] = value;
    }
  }

  Uint8List? getBytes(String key) {
    final value = _ready ? _box.get(key) : _mem[key];
    if (value is Uint8List) return value;
    if (value is List<int>) return Uint8List.fromList(value);
    return null;
  }

  Future<void> setBytes(String key, Uint8List bytes) async {
    if (_ready) {
      await _box.put(key, bytes);
    } else {
      _mem[key] = bytes;
    }
  }

  bool has(String key) => _ready ? _box.containsKey(key) : _mem.containsKey(key);

  Future<void> remove(String key) async {
    if (_ready) {
      await _box.delete(key);
    } else {
      _mem.remove(key);
    }
  }

  Future<void> clearAll() async {
    if (_ready) {
      await _box.clear();
    } else {
      _mem.clear();
    }
  }
}
