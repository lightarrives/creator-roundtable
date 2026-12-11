import 'package:flutter/material.dart';
import 'package:zhiban_ui/zhiban_ui.dart';
import 'creator_roundtable_controls.dart';
import 'creator_roundtable_style.dart';
import 'creator_task_timeline.dart';

enum CreatorImportStage {
  saving,
  downloading,
  transcribing,
  analyzing,
  pausing,
  paused,
  saved,
  published,
  failed;

  bool get inProgress => switch (this) {
        saving || downloading || transcribing || analyzing || pausing => true,
        _ => false,
      };

  bool get isStep => index <= analyzing.index;

  String get stepLabel => switch (this) {
        saving => '同步作品',
        downloading => '归档媒体',
        transcribing => '准备逐字稿',
        analyzing => '蒸馏专家',
        _ => '添加博主',
      };

  String get resumeLabel => switch (this) {
        saving => '继续同步',
        analyzing => '继续蒸馏',
        _ => '继续处理',
      };
}

typedef CreatorImportPortraitStatus = ({
  CreatorTaskState state,
  String message,
});

typedef CreatorImportStatus = ({
  CreatorImportStage stage,
  CreatorImportStage activeStage,
  Set<CreatorImportStage> started,
  String message,
  String? creatorId,
  int? workCount,
  String? mediaSummary,
  CreatorImportPortraitStatus? portrait,
  bool canResume,
  bool needsModel,
});

class CreatorImportFeedback extends StatelessWidget {
  const CreatorImportFeedback({
    super.key,
    required this.status,
    required this.mediaActivity,
    required this.onOpenWorks,
    required this.onPause,
    required this.onResume,
    required this.onConfigure,
    required this.logs,
  });

  final ValueNotifier<CreatorImportStatus> status;
  final ({
    String? archive,
    String? transcription,
    bool archiveDone,
    String? restored
  })
      Function(String) mediaActivity;
  final ValueChanged<String> onOpenWorks;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onConfigure;
  final List<CreatorSyncLogEntry> Function(String) logs;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: status,
        builder: (context, value, _) {
          final running = value.stage.inProgress;
          final pausing = value.stage == CreatorImportStage.pausing;
          final media =
              value.creatorId == null ? null : mediaActivity(value.creatorId!);
          final history = value.creatorId == null
              ? const <CreatorSyncLogEntry>[]
              : logs(value.creatorId!);
          final recoveryStart =
              history.lastIndexWhere((entry) => entry.label == '恢复');
          final recoveryLogs = [
            if (recoveryStart >= 0)
              for (final tag in ['恢复', '模型', '进度'])
                if (history
                        .skip(recoveryStart)
                        .where((entry) => entry.label == tag)
                        .lastOrNull
                    case final entry?)
                  entry,
          ];
          final title = switch (value.stage) {
            CreatorImportStage.saving => '正在保存作品资料',
            CreatorImportStage.downloading => '正在下载作品媒体',
            CreatorImportStage.transcribing => '正在准备逐字稿',
            CreatorImportStage.analyzing => '正在分析作品',
            CreatorImportStage.pausing => '正在暂停…',
            CreatorImportStage.paused => '已暂停 · ${value.activeStage.stepLabel}',
            CreatorImportStage.saved => '作品资料已保存',
            CreatorImportStage.published => '已发布博主专家',
            CreatorImportStage.failed => '处理未完成',
          };
          void close() => Navigator.pop(context, running);
          return Theme(
            data: roundtableDialogTheme(context),
            child: UiContentDialog(
              size: UiDialogSize.compact,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    UiSheetHeader(
                        showCloseTooltip: false, title: title, onClose: close),
                    const Divider(height: 20),
                    if (value.workCount case final count?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text('已保存 $count 条作品资料。'),
                      ),
                    if (running && media?.restored != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(media!.restored!,
                            style: Theme.of(context).textTheme.bodySmall),
                      ),
                    CreatorTaskTimeline(
                      steps: [
                        if (value.portrait case final portrait?)
                          CreatorTaskStep(
                            '生成形象',
                            portrait.state,
                            message: portrait.message,
                          ),
                        for (final (stage, label) in const [
                          (CreatorImportStage.saving, '保存作品'),
                          (CreatorImportStage.downloading, '归档媒体'),
                          (CreatorImportStage.transcribing, '准备逐字稿'),
                          (CreatorImportStage.analyzing, '生成专家'),
                        ])
                          if (running || value.started.contains(stage))
                            CreatorTaskStep(
                              label,
                              media?.archive != null &&
                                      stage == CreatorImportStage.downloading &&
                                      running
                                  ? (media!.archiveDone
                                      ? CreatorTaskState.done
                                      : CreatorTaskState.running)
                                  : _stateFor(value, stage),
                              message: (switch (stage) {
                                    CreatorImportStage.downloading
                                        when running =>
                                      media?.archive,
                                    CreatorImportStage.transcribing
                                        when running =>
                                      media?.transcription,
                                    _ => null,
                                  }) ??
                                  (stage == value.activeStage &&
                                          (running ||
                                              value.stage ==
                                                  CreatorImportStage.failed)
                                      ? value.message
                                      : null),
                            ),
                      ],
                    ),
                    if (value.stage == CreatorImportStage.saved ||
                        value.stage == CreatorImportStage.published ||
                        value.stage == CreatorImportStage.paused)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(value.message),
                      ),
                    if (value.mediaSummary case final summary?)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(summary),
                      ),
                    if (recoveryLogs.isNotEmpty &&
                        value.activeStage == CreatorImportStage.analyzing)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final entry in recoveryLogs)
                              Text('[${entry.label}] ${entry.text}',
                                  style: Theme.of(context).textTheme.bodySmall),
                          ],
                        ),
                      ),
                    const Divider(height: 20),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      children: [
                        if (!running && value.creatorId != null)
                          TextButton(
                            style: roundtableCreatorActionStyle,
                            onPressed: () {
                              close();
                              onOpenWorks(value.creatorId!);
                            },
                            child: const Text('查看作品'),
                          ),
                        if (value.needsModel)
                          FilledButton(
                            style: roundtableCreatorActionStyle,
                            onPressed: () {
                              close();
                              onConfigure();
                            },
                            child: const Text('去配置'),
                          )
                        else if (value.canResume)
                          FilledButton(
                            style: roundtableCreatorActionStyle,
                            onPressed: onResume,
                            child: Text(value.activeStage.resumeLabel),
                          )
                        else ...[
                          if (running)
                            TextButton(
                              style: roundtableCreatorActionStyle,
                              onPressed: pausing ? null : onPause,
                              child: const Text('暂停'),
                            ),
                          FilledButton(
                            style: roundtableCreatorActionStyle,
                            onPressed: close,
                            child: Text(running ? '后台处理' : '完成'),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
  CreatorTaskState _stateFor(
      CreatorImportStatus value, CreatorImportStage stage) {
    if (!value.started.contains(stage)) return CreatorTaskState.waiting;
    if (stage == value.activeStage) {
      if (value.stage == CreatorImportStage.failed) {
        return CreatorTaskState.failed;
      }
      if (value.stage == CreatorImportStage.paused) {
        return CreatorTaskState.paused;
      }
      if (value.stage.inProgress) return CreatorTaskState.running;
    }
    return CreatorTaskState.done;
  }
}
