import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 博主媒体存储位置配置（默认目录 + 可选自定义目录 + 历史目录回退列表）。
class RoundtableMediaStorage {
  const RoundtableMediaStorage({
    required this.defaultPath,
    this.customPath,
    this.previousPaths = const <String>[],
  });

  final String defaultPath;
  final String? customPath;
  final List<String> previousPaths;

  bool get isCustom =>
      customPath != null &&
      customPath!.trim().isNotEmpty &&
      normalizePath(customPath!) != normalizePath(defaultPath);

  String get effectivePath =>
      isCustom ? normalizePath(customPath!) : normalizePath(defaultPath);

  /// 查找已归档文件时的检索顺序：当前目录 -> 历史目录 -> 默认目录。
  List<String> get searchPaths {
    final seen = <String>{};
    final result = <String>[];
    for (final raw in [effectivePath, ...previousPaths, defaultPath]) {
      final path = normalizePath(raw);
      if (path.isNotEmpty && seen.add(path)) {
        result.add(path);
      }
    }
    return result;
  }

  static String normalizePath(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed == '/') return trimmed;
    return trimmed.replaceFirst(RegExp(r'[/\\]+$'), '');
  }
}

Future<Directory> defaultRoundtableMediaStorageDirectory() async {
  try {
    return Directory(
        '${(await getApplicationSupportDirectory()).path}/creator-assets');
  } on MissingPluginException {
    return Directory('${Directory.systemTemp.path}/zhiban-creator-assets');
  }
}

/// 默认博主媒体存储目录提供器（测试可覆盖）。
final roundtableDefaultMediaDirProvider =
    Provider<Future<Directory> Function()>(
  (ref) => defaultRoundtableMediaStorageDirectory,
);

/// 系统文件夹选择器提供器（测试可覆盖）。
final roundtableDirectoryPickerProvider =
    Provider<Future<String?> Function({String? initialDirectory})>(
  (ref) => ({String? initialDirectory}) => getDirectoryPath(
        initialDirectory: initialDirectory,
        confirmButtonText: '选择存储位置',
      ),
);

/// 博主圆桌「媒体存储位置」配置。
final roundtableMediaStorageProvider = AsyncNotifierProvider<
    RoundtableMediaStorageNotifier, RoundtableMediaStorage>(
  RoundtableMediaStorageNotifier.new,
);

class RoundtableMediaStorageNotifier
    extends AsyncNotifier<RoundtableMediaStorage> {
  static const _customPathKey = 'creator_roundtable.media_storage_dir.v1';
  static const _historyKey = 'creator_roundtable.media_storage_history.v1';
  static const _maxHistory = 10;

  @override
  Future<RoundtableMediaStorage> build() async {
    final defaultDir = await ref.read(roundtableDefaultMediaDirProvider)();
    final defaultPath = RoundtableMediaStorage.normalizePath(defaultDir.path);
    final prefs = await SharedPreferences.getInstance();
    final rawCustom = prefs.getString(_customPathKey);
    final normalizedCustom = rawCustom == null || rawCustom.trim().isEmpty
        ? null
        : RoundtableMediaStorage.normalizePath(rawCustom);
    final customPath =
        normalizedCustom == defaultPath ? null : normalizedCustom;
    final history = <String>[
      for (final item in prefs.getStringList(_historyKey) ?? const <String>[])
        if (RoundtableMediaStorage.normalizePath(item).isNotEmpty)
          RoundtableMediaStorage.normalizePath(item),
    ];
    return RoundtableMediaStorage(
      defaultPath: defaultPath,
      customPath: customPath,
      previousPaths: history,
    );
  }

  /// 设置自定义媒体存储目录，写入前校验目录可创建且可写。
  Future<RoundtableMediaStorage> setCustomPath(String rawPath) async {
    final current = state.value ?? await future;
    final normalized = RoundtableMediaStorage.normalizePath(rawPath);
    if (normalized.isEmpty) {
      throw const FormatException('请选择有效的本地文件夹。');
    }
    if (normalized == RoundtableMediaStorage.normalizePath(current.defaultPath)) {
      return resetToDefault();
    }
    _ensureWritable(Directory(normalized));
    final history = _recordHistory(
      current.previousPaths,
      current.isCustom ? current.effectivePath : null,
      exclude: normalized,
    );
    final next = RoundtableMediaStorage(
      defaultPath: current.defaultPath,
      customPath: normalized,
      previousPaths: history,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_customPathKey, normalized);
    await prefs.setStringList(_historyKey, history);
    state = AsyncData(next);
    return next;
  }

  /// 恢复默认媒体存储目录，并将旧自定义目录记入回退列表以保持历史文件可读。
  Future<RoundtableMediaStorage> resetToDefault() async {
    final current = state.value ?? await future;
    final history = _recordHistory(
      current.previousPaths,
      current.isCustom ? current.effectivePath : null,
      exclude: current.defaultPath,
    );
    final next = RoundtableMediaStorage(
      defaultPath: current.defaultPath,
      customPath: null,
      previousPaths: history,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_customPathKey);
    await prefs.setStringList(_historyKey, history);
    state = AsyncData(next);
    return next;
  }

  List<String> _recordHistory(
    List<String> existing,
    String? candidate, {
    required String exclude,
  }) {
    final normalizedExclude = RoundtableMediaStorage.normalizePath(exclude);
    final seen = <String>{normalizedExclude};
    final out = <String>[];
    for (final raw in [
      if (candidate != null) candidate,
      ...existing,
    ]) {
      final path = RoundtableMediaStorage.normalizePath(raw);
      if (path.isNotEmpty && seen.add(path)) {
        out.add(path);
        if (out.length >= _maxHistory) break;
      }
    }
    return out;
  }

  void _ensureWritable(Directory directory) {
    try {
      directory.createSync(recursive: true);
      final probe = File(
        '${directory.path}/.zhiban_storage_probe_${DateTime.now().microsecondsSinceEpoch}',
      );
      probe.writeAsStringSync('ok', flush: true);
      if (probe.existsSync()) {
        probe.deleteSync();
      }
    } on FileSystemException {
      throw const FormatException('所选文件夹不可写，请更换其他本地目录或检查系统磁盘权限。');
    }
  }
}
