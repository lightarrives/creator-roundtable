import 'dart:convert';

import 'package:crypto/crypto.dart';

String creatorGraphBatchKey(Object input) =>
    sha256.convert(utf8.encode(jsonEncode(input))).toString();

/// Saves validated batch output and its input key together. A saved empty list
/// represents a batch that completed without finding any relationships.
class CreatorGraphCheckpoint {
  CreatorGraphCheckpoint(Object? saved, {required this.save})
      : _batches = {
          if (saved is Map)
            for (final entry in saved.entries)
              if (entry.key is String && entry.value is List)
                entry.key as String: [
                  for (final item in (entry.value as List).whereType<Map>())
                    Map<String, Object>.from(item),
                ],
        };

  final Map<String, List<Map<String, Object>>> _batches;
  final Future<void> Function(String key, List<Map<String, Object>> output)
      save;

  List<Map<String, Object>>? operator [](String key) => _batches[key];

  Future<void> record(String key, List<Map<String, Object>> output) async {
    await save(key, output);
    _batches[key] = output;
  }
}
