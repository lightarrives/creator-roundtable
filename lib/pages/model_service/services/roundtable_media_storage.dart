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

  /// 将用户选择的自定义路径规范化为专属子目录 `creator-assets`，
  /// 避免直接散落在桌面或已有其他文件的目录中。
  static String resolveCustomStoragePath(String rawPath, String defaultPath) {
    final normalized = normalizePath(rawPath);
    if (normalized.isEmpty) return '';
    final normalizedDefault = normalizePath(defaultPath);
    if (normalized == normalizedDefault) return normalizedDefault;
    final segments = normalized
        .split(RegExp(r'[/\\]+'))
        .where((s) => s.isNotEmpty)
        .toList();
    if (segments.isNotEmpty && segments.last == 'creator-assets') {
      return normalized;
    }
    return '$normalized${Platform.pathSeparator}creator-assets';
  }

  static String normalizePath(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed == '/') return trimmed;
    return trimmed.replaceFirst(RegExp(r'[/\\]+$'), '');
  }
}

/// 待迁移旧媒体数据的统计摘要。
class RoundtableMediaInventory {
  const RoundtableMediaInventory({
    required this.fileCount,
    required this.totalBytes,
    required this.sourcePaths,
  });

  final int fileCount;
  final int totalBytes;
  final List<String> sourcePaths;

  bool get hasFiles => fileCount > 0;
}

/// 媒体目录迁移结果。
class RoundtableMediaMigrationResult {
  const RoundtableMediaMigrationResult({
    required this.movedFiles,
    required this.skippedFiles,
    required this.failedFiles,
    required this.movedBytes,
    this.firstError,
  });

  final int movedFiles;
  final int skippedFiles;
  final int failedFiles;
  final int movedBytes;
  final String? firstError;
}

String formatMediaStorageBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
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
    final normalized = RoundtableMediaStorage.resolveCustomStoragePath(
      rawPath,
      current.defaultPath,
    );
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

  /// 扫描除目标路径外所有旧存储目录中的可迁移文件数量与总大小。
  /// 仅扫描本应用管理的 `media/`、`seat-portraits/` 及根目录 UUID 资产文件，
  /// 绝不递归遍历用户目录中的无关文件。
  Future<RoundtableMediaInventory> inspectMigratableData(
      String targetPath, {
      bool resetDefault = false,
  }) async {
    final current = state.value ?? await future;
    final resolvedTarget = resetDefault
        ? RoundtableMediaStorage.normalizePath(current.defaultPath)
        : RoundtableMediaStorage.resolveCustomStoragePath(
            targetPath,
            current.defaultPath,
          );
    final normalizedTarget = _canonicalPath(resolvedTarget);
    var fileCount = 0;
    var totalBytes = 0;
    final sources = <String>[];

    for (final rawSource in current.searchPaths) {
      final normalizedSource = _canonicalPath(rawSource);
      if (normalizedSource.isEmpty || normalizedSource == normalizedTarget) {
        continue;
      }
      final files = _collectMigratableFiles(
        Directory(rawSource),
        excludePrefix: normalizedTarget,
      );
      if (files.isEmpty) continue;
      sources.add(rawSource);
      for (final item in files) {
        fileCount++;
        totalBytes += item.bytes;
      }
    }
    return RoundtableMediaInventory(
      fileCount: fileCount,
      totalBytes: totalBytes,
      sourcePaths: sources,
    );
  }

  /// 将旧存储目录中的数据全部迁移到新目录，并切换当前存储位置配置。
  Future<
      ({
        RoundtableMediaStorage storage,
        RoundtableMediaMigrationResult migration,
      })> migrateAndSwitchPath(
    String targetPath, {
    bool resetDefault = false,
    void Function(int completed, int total, String currentName)? onProgress,
  }) async {
    final current = state.value ?? await future;
    final normalizedTarget = resetDefault
        ? RoundtableMediaStorage.normalizePath(current.defaultPath)
        : RoundtableMediaStorage.resolveCustomStoragePath(
            targetPath,
            current.defaultPath,
          );
    if (normalizedTarget.isEmpty) {
      throw const FormatException('请选择有效的本地文件夹。');
    }
    final targetDir = Directory(normalizedTarget);
    _ensureWritable(targetDir);

    final canonicalTarget = _canonicalPath(normalizedTarget);
    final tasks = <({
      String sourceRoot,
      File file,
      String relativePath,
      int bytes,
    })>[];

    for (final rawSource in current.searchPaths) {
      final canonicalSource = _canonicalPath(rawSource);
      if (canonicalSource.isEmpty || canonicalSource == canonicalTarget) {
        continue;
      }
      final items = _collectMigratableFiles(
        Directory(rawSource),
        excludePrefix: canonicalTarget,
      );
      for (final item in items) {
        tasks.add((
          sourceRoot: rawSource,
          file: item.file,
          relativePath: item.relativePath,
          bytes: item.bytes,
        ));
      }
    }

    var movedFiles = 0;
    var skippedFiles = 0;
    var failedFiles = 0;
    var movedBytes = 0;
    String? firstError;
    final touchedRoots = <String>{};

    for (var i = 0; i < tasks.length; i++) {
      final task = tasks[i];
      touchedRoots.add(task.sourceRoot);
      final name = task.relativePath.split(RegExp(r'[/\\]')).last;
      onProgress?.call(i, tasks.length, name);

      final destPath = '$normalizedTarget${Platform.pathSeparator}${task.relativePath}';
      final destFile = File(destPath);
      try {
        if (destFile.existsSync()) {
          skippedFiles++;
          continue;
        }
        destFile.parent.createSync(recursive: true);
        await _moveFileSafely(task.file, destFile);
        movedFiles++;
        movedBytes += task.bytes;
      } catch (error) {
        failedFiles++;
        firstError ??= error.toString();
      }
    }
    onProgress?.call(tasks.length, tasks.length, '');

    for (final root in touchedRoots) {
      _pruneEmptySubdirectories(Directory(root), excludePrefix: canonicalTarget);
    }

    final updated = resetDefault ||
            normalizedTarget ==
                RoundtableMediaStorage.normalizePath(current.defaultPath)
        ? await resetToDefault()
        : await setCustomPath(normalizedTarget);

    return (
      storage: updated,
      migration: RoundtableMediaMigrationResult(
        movedFiles: movedFiles,
        skippedFiles: skippedFiles,
        failedFiles: failedFiles,
        movedBytes: movedBytes,
        firstError: firstError,
      ),
    );
  }

  static const _managedSubdirs = <String>['media', 'seat-portraits'];
  static final _managedRootAssetPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\.(pdf|html|md|txt|json|png|jpg|jpeg|webp|mp4|mov|m4a)$',
  );

  List<({File file, String relativePath, int bytes})> _collectMigratableFiles(
    Directory root, {
    required String excludePrefix,
  }) {
    if (!root.existsSync()) return const [];
    final canonicalRoot = _canonicalPath(root.path);
    final results = <({File file, String relativePath, int bytes})>[];

    void addIfEligible(File file) {
      final canonicalPath = _canonicalPath(file.path);
      if (canonicalPath == excludePrefix ||
          canonicalPath.startsWith('$excludePrefix/')) {
        return;
      }
      final baseName =
          file.uri.pathSegments.isEmpty ? '' : file.uri.pathSegments.last;
      if (baseName == '.DS_Store' ||
          baseName.startsWith('.zhiban_storage_probe_')) {
        return;
      }
      if (!canonicalPath.startsWith('$canonicalRoot/')) return;
      final relative = canonicalPath.substring(canonicalRoot.length + 1);
      if (relative.isEmpty) return;
      try {
        final stat = file.statSync();
        results.add((file: file, relativePath: relative, bytes: stat.size));
      } on FileSystemException {
        // Ignore transient or unreadable files during scan.
      }
    }

    // 1. Only inspect top-level entries for UUID-named generated assets.
    try {
      for (final entity in root.listSync(recursive: false, followLinks: false)) {
        if (entity is! File) continue;
        final baseName =
            entity.uri.pathSegments.isEmpty ? '' : entity.uri.pathSegments.last;
        if (_managedRootAssetPattern.hasMatch(baseName)) {
          addIfEligible(entity);
        }
      }
    } on FileSystemException {
      // Ignore unreadable root directory.
    }

    // 2. Inspect managed subdirectories (`media/`, `seat-portraits/`).
    for (final subdirName in _managedSubdirs) {
      final subdir = Directory('${root.path}${Platform.pathSeparator}$subdirName');
      if (!subdir.existsSync()) continue;
      final canonicalSubdir = _canonicalPath(subdir.path);
      if (canonicalSubdir == excludePrefix ||
          canonicalSubdir.startsWith('$excludePrefix/')) {
        continue;
      }
      try {
        for (final entity
            in subdir.listSync(recursive: true, followLinks: false)) {
          if (entity is File) {
            addIfEligible(entity);
          }
        }
      } on FileSystemException {
        // Ignore unreadable subdirectory.
      }
    }

    return results;
  }

  Future<void> _moveFileSafely(File source, File destination) async {
    try {
      source.renameSync(destination.path);
      return;
    } on FileSystemException {
      // Cross-volume move (EXDEV): stream copy to a temporary file, verify
      // size, atomically rename into place, then remove the source file.
    }
    final tempPath =
        '${destination.path}.migrating_${DateTime.now().microsecondsSinceEpoch}';
    final tempFile = File(tempPath);
    try {
      final expectedBytes = await source.length();
      await source.copy(tempFile.path);
      final copiedBytes = await tempFile.length();
      if (copiedBytes != expectedBytes) {
        throw FileSystemException(
          '迁移文件大小校验不一致（期望 $expectedBytes 字节，实际 $copiedBytes 字节）',
          destination.path,
        );
      }
      await tempFile.rename(destination.path);
      if (await source.exists()) {
        await source.delete();
      }
    } catch (_) {
      if (await tempFile.exists()) {
        try {
          await tempFile.delete();
        } on FileSystemException {
          // Best-effort cleanup of incomplete temp file.
        }
      }
      rethrow;
    }
  }

  void _pruneEmptySubdirectories(
    Directory root, {
    required String excludePrefix,
  }) {
    if (!root.existsSync()) return;
    for (final subdirName in _managedSubdirs) {
      final subdir = Directory('${root.path}${Platform.pathSeparator}$subdirName');
      if (!subdir.existsSync()) continue;
      final canonicalSubdir = _canonicalPath(subdir.path);
      if (canonicalSubdir == excludePrefix ||
          canonicalSubdir.startsWith('$excludePrefix/')) {
        continue;
      }
      final dirs = <Directory>[subdir];
      try {
        for (final entity
            in subdir.listSync(recursive: true, followLinks: false)) {
          if (entity is Directory) {
            final canonical = _canonicalPath(entity.path);
            if (canonical == excludePrefix ||
                canonical.startsWith('$excludePrefix/')) {
              continue;
            }
            dirs.add(entity);
          }
        }
      } on FileSystemException {
        continue;
      }
      // Delete deepest directories first.
      dirs.sort((a, b) => b.path.length.compareTo(a.path.length));
      for (final dir in dirs) {
        try {
          if (dir.listSync(followLinks: false).isEmpty) {
            dir.deleteSync();
          }
        } on FileSystemException {
          // Ignore non-empty or protected directories.
        }
      }
    }
  }

  String _canonicalPath(String raw) {
    final normalized = RoundtableMediaStorage.normalizePath(raw);
    if (normalized.isEmpty) return '';
    try {
      final entity = FileSystemEntity.isDirectorySync(normalized)
          ? Directory(normalized)
          : File(normalized);
      if (entity.existsSync()) {
        return RoundtableMediaStorage.normalizePath(
          entity.resolveSymbolicLinksSync().replaceAll('\\', '/'),
        );
      }
    } on FileSystemException {
      // Fall back to lexical normalization when path does not exist yet.
    }
    return normalized.replaceAll('\\', '/');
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
