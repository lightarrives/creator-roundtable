import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/roundtable_media_storage.dart';

/// 博主圆桌「媒体存储位置」配置面板：展示默认存储位置，支持自定义本地文件夹、
/// 打开目录与一键恢复默认。
class RoundtableMediaStoragePanel extends ConsumerStatefulWidget {
  const RoundtableMediaStoragePanel({super.key});

  @override
  ConsumerState<RoundtableMediaStoragePanel> createState() =>
      _RoundtableMediaStoragePanelState();
}

enum _MediaMigrationChoice { migrate, switchOnly, cancel }

class _RoundtableMediaStoragePanelState
    extends ConsumerState<RoundtableMediaStoragePanel> {
  bool _busy = false;
  String? _error;
  ({int completed, int total, String currentName})? _migrationProgress;

  Future<_MediaMigrationChoice> _confirmMigration({
    required RoundtableMediaInventory inventory,
    required String targetPath,
    required bool resetDefault,
  }) async {
    final scheme = Theme.of(context).colorScheme;
    final choice = await showDialog<_MediaMigrationChoice>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const ValueKey('roundtable-media-migration-dialog'),
        title: const Text('是否迁移旧媒体数据？'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '检测到旧存储位置共有 ${inventory.fileCount} 个文件'
                '（共 ${formatMediaStorageBytes(inventory.totalBytes)}）。',
                style: TextStyle(fontSize: 13.5, color: scheme.onSurface),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.6),
                  ),
                ),
                child: Text(
                  '新位置：$targetPath',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                resetDefault
                    ? '选择「全部迁移」会将旧目录中的作品原片、形象与资产全部移回默认目录；选择「仅切换位置」则保留原文件不动（旧作品仍可正常读取）。'
                    : '选择「全部迁移」会将旧目录中的作品原片、形象与资产全部移动到新目录；选择「仅切换位置」则保留原文件不动（旧作品仍可正常读取）。',
                style: TextStyle(
                  fontSize: 12.5,
                  color: scheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('roundtable-media-migration-cancel'),
            onPressed: () => Navigator.of(dialogContext)
                .pop(_MediaMigrationChoice.cancel),
            child: const Text('取消'),
          ),
          OutlinedButton(
            key: const ValueKey('roundtable-media-migration-switch-only'),
            onPressed: () => Navigator.of(dialogContext)
                .pop(_MediaMigrationChoice.switchOnly),
            child: const Text('仅切换位置'),
          ),
          FilledButton(
            key: const ValueKey('roundtable-media-migration-confirm'),
            onPressed: () => Navigator.of(dialogContext)
                .pop(_MediaMigrationChoice.migrate),
            child: const Text('全部迁移'),
          ),
        ],
      ),
    );
    return choice ?? _MediaMigrationChoice.cancel;
  }

  Future<void> _switchStoragePath(
    RoundtableMediaStorage storage, {
    required String targetPath,
    required bool resetDefault,
  }) async {
    final normalizedTarget = resetDefault
        ? RoundtableMediaStorage.normalizePath(storage.defaultPath)
        : RoundtableMediaStorage.resolveCustomStoragePath(
            targetPath,
            storage.defaultPath,
          );
    if (normalizedTarget.isEmpty) return;
    if (normalizedTarget == storage.effectivePath) {
      BotToast.showText(text: '当前已是该媒体存储位置');
      return;
    }

    final notifier = ref.read(roundtableMediaStorageProvider.notifier);
    final inventory = await notifier.inspectMigratableData(
      normalizedTarget,
      resetDefault: resetDefault,
    );
    if (!mounted) return;

    var migrate = false;
    if (inventory.hasFiles) {
      final choice = await _confirmMigration(
        inventory: inventory,
        targetPath: normalizedTarget,
        resetDefault: resetDefault,
      );
      if (!mounted || choice == _MediaMigrationChoice.cancel) return;
      migrate = choice == _MediaMigrationChoice.migrate;
    }

    if (migrate) {
      setState(() {
        _migrationProgress = (
          completed: 0,
          total: inventory.fileCount,
          currentName: '',
        );
      });
      final outcome = await notifier.migrateAndSwitchPath(
        normalizedTarget,
        resetDefault: resetDefault,
        onProgress: (completed, total, currentName) {
          if (!mounted) return;
          setState(() {
            _migrationProgress = (
              completed: completed,
              total: total,
              currentName: currentName,
            );
          });
        },
      );
      if (!mounted) return;
      final m = outcome.migration;
      if (m.failedFiles > 0) {
        setState(() {
          _error =
              '已迁移 ${m.movedFiles} 个文件，有 ${m.failedFiles} 个文件迁移失败（已保留在旧目录中仍可读取）。';
        });
        BotToast.showText(text: '部分文件迁移失败，旧文件已保留');
      } else {
        final summary = m.skippedFiles > 0
            ? '已迁移 ${m.movedFiles} 个文件（跳过 ${m.skippedFiles} 个同名文件）'
            : '已迁移 ${m.movedFiles} 个文件（${formatMediaStorageBytes(m.movedBytes)}）';
        BotToast.showText(text: summary);
      }
      return;
    }

    final updated = resetDefault
        ? await notifier.resetToDefault()
        : await notifier.setCustomPath(normalizedTarget);
    if (!mounted) return;
    BotToast.showText(
      text: resetDefault
          ? '已恢复默认媒体存储位置'
          : (updated.isCustom ? '已更新媒体存储位置' : '已设为默认媒体存储位置'),
    );
  }

  Future<void> _pickDirectory(RoundtableMediaStorage storage) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _migrationProgress = null;
    });
    try {
      final pick = ref.read(roundtableDirectoryPickerProvider);
      final picked = await pick(initialDirectory: storage.effectivePath);
      if (!mounted || picked == null || picked.trim().isEmpty) return;
      await _switchStoragePath(
        storage,
        targetPath: picked,
        resetDefault: false,
      );
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = '无法切换存储目录，请检查文件夹权限后重试。');
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _migrationProgress = null;
        });
      }
    }
  }

  Future<void> _resetToDefault(RoundtableMediaStorage storage) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _migrationProgress = null;
    });
    try {
      await _switchStoragePath(
        storage,
        targetPath: storage.defaultPath,
        resetDefault: true,
      );
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = '恢复默认位置失败，请重试。');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _migrationProgress = null;
        });
      }
    }
  }

  Future<void> _openDirectory(String path) async {
    try {
      final dir = Directory(path);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      if (Platform.isMacOS) {
        await Process.run('/usr/bin/open', [dir.path]);
      } else if (Platform.isWindows) {
        await Process.run('explorer', [dir.path]);
      } else if (Platform.isLinux) {
        await Process.run('xdg-open', [dir.path]);
      }
    } catch (_) {
      if (mounted) {
        BotToast.showText(text: '无法打开本地目录');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final asyncStorage = ref.watch(roundtableMediaStorageProvider);
    final scheme = Theme.of(context).colorScheme;
    final linkColor = Theme.of(context).primaryColor;
    final borderColor = scheme.outlineVariant.withValues(alpha: 0.55);

    return asyncStorage.when(
      loading: () => const Center(child: CupertinoActivityIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('读取媒体存储配置失败：$error'),
        ),
      ),
      data: (storage) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '媒体存储位置',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  key: const ValueKey('roundtable-media-storage-card'),
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest
                                  .withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(color: borderColor),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              CupertinoIcons.folder,
                              size: 16,
                              color: linkColor,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        '博主媒体存储目录',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: scheme.onSurface,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: storage.isCustom
                                            ? linkColor.withValues(alpha: 0.12)
                                            : scheme.surfaceContainerHighest
                                                .withValues(alpha: 0.6),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: storage.isCustom
                                              ? linkColor.withValues(
                                                  alpha: 0.28)
                                              : borderColor,
                                        ),
                                      ),
                                      child: Text(
                                        storage.isCustom ? '已自定义' : '默认位置',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: storage.isCustom
                                              ? linkColor
                                              : scheme.onSurfaceVariant,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '存放博主作品音视频与图片，修改后旧文件仍可正常读取。',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Container(
                        key: const ValueKey('roundtable-media-storage-path'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest
                              .withValues(alpha: 0.42),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: borderColor),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              CupertinoIcons.folder_open,
                              size: 15,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: SelectableText(
                                storage.effectivePath,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: scheme.onSurface,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_migrationProgress case final progress?) ...[
                        const SizedBox(height: 12),
                        LinearProgressIndicator(
                          value: progress.total > 0
                              ? (progress.completed / progress.total)
                                  .clamp(0.0, 1.0)
                              : null,
                          minHeight: 5,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          progress.currentName.isEmpty
                              ? '正在迁移媒体数据（${progress.completed} / ${progress.total}）…'
                              : '正在迁移（${progress.completed} / ${progress.total}）：${progress.currentName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (_error case final error?) ...[
                        const SizedBox(height: 10),
                        Text(
                          error,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.error,
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            key: const ValueKey(
                              'roundtable-media-storage-pick',
                            ),
                            onPressed:
                                _busy ? null : () => _pickDirectory(storage),
                            icon: const Icon(
                              CupertinoIcons.folder_badge_plus,
                              size: 15,
                            ),
                            label: const Text('修改位置'),
                          ),
                          OutlinedButton.icon(
                            key: const ValueKey(
                              'roundtable-media-storage-open',
                            ),
                            onPressed: _busy
                                ? null
                                : () => _openDirectory(storage.effectivePath),
                            icon: const Icon(
                              CupertinoIcons.arrow_up_right_square,
                              size: 14,
                            ),
                            label: const Text('打开目录'),
                          ),
                          if (storage.isCustom)
                            TextButton(
                              key: const ValueKey(
                                'roundtable-media-storage-reset',
                              ),
                              onPressed: _busy
                                  ? null
                                  : () => _resetToDefault(storage),
                              child: const Text('恢复默认'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
