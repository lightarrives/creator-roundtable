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
  saved,
  published,
  failed;

  bool get inProgress => switch (this) {
        saving || downloading || transcribing || analyzing => true,
        _ => false,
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
});

class CreatorImportFeedback extends StatelessWidget {
  const CreatorImportFeedback({
    super.key,
    required this.status,
    required this.onOpenWorks,
  });

  final ValueNotifier<CreatorImportStatus> status;
  final ValueChanged<String> onOpenWorks;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: status,
        builder: (context, value, _) {
          final running = value.stage.inProgress;
          final title = switch (value.stage) {
            CreatorImportStage.saving => '正在保存作品资料',
            CreatorImportStage.downloading => '正在下载作品媒体',
            CreatorImportStage.transcribing => '正在准备逐字稿',
            CreatorImportStage.analyzing => '正在分析作品',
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
                            _stateFor(value, stage),
                            message: stage == value.activeStage &&
                                    (running ||
                                        value.stage ==
                                            CreatorImportStage.failed)
                                ? value.message
                                : null,
                          ),
                    ],
                  ),
                  if (value.stage == CreatorImportStage.saved ||
                      value.stage == CreatorImportStage.published)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(value.message),
                    ),
                  if (value.mediaSummary case final summary?)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(summary),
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
                      FilledButton(
                        style: roundtableCreatorActionStyle,
                        onPressed: close,
                        child: Text(running ? '后台处理' : '完成'),
                      ),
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
      if (value.stage.inProgress) return CreatorTaskState.running;
    }
    return CreatorTaskState.done;
  }
}
