import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Debug-only JSONL recorder used when auditing OQB page/API coverage.
/// Network payloads are source-redacted by assets/oqb_network_probe.js.
class CaptureLog {
  CaptureLog._();

  static final CaptureLog instance = CaptureLog._();

  File? _file;
  Future<void> _tail = Future<void>.value();

  void record(String type, Map<String, Object?> data) {
    if (!kDebugMode) return;
    final line = jsonEncode({
      'capturedAt': DateTime.now().toIso8601String(),
      'type': type,
      ...data,
    });
    _tail = _tail.then((_) async {
      final file = await _resolveFile();
      await file.writeAsString('$line\n', mode: FileMode.append, flush: true);
    }).catchError((_) {});
  }

  Future<File> _resolveFile() async {
    final existing = _file;
    if (existing != null) return existing;
    final root = await getApplicationSupportDirectory();
    return _file = File('${root.path}/oqb_capture.jsonl');
  }
}
