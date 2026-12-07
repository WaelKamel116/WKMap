import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:isolate';

import 'package:flutter/services.dart' show rootBundle;

/// Reads a JSON file of the map data (assets/data/...). tools/build_area.py
/// writes the large files gzip-compressed ("name.json.gz", about 7 times
/// smaller on the phone); a plain "name.json" is read when there is no .gz.
/// Big files are unpacked and decoded off the UI thread so the map keeps moving.
Future<Map<String, dynamic>> loadDataJson(String path) async {
  final file = 'assets/data/$path';
  try {
    final data = await rootBundle.load('$file.gz');
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    if (bytes.length < 200 * 1024) return _decodeGz(bytes);
    return await Isolate.run(() => _decodeGz(bytes));
  } catch (_) {
    final text = await rootBundle.loadString(file, cache: false);
    if (text.length < 1024 * 1024) return jsonDecode(text) as Map<String, dynamic>;
    return await Isolate.run(() => jsonDecode(text) as Map<String, dynamic>);
  }
}

Map<String, dynamic> _decodeGz(List<int> bytes) => jsonDecode(utf8.decode(gzip.decode(bytes))) as Map<String, dynamic>;
