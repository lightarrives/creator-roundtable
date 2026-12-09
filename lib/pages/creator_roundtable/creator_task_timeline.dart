import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:zhiban_ui/zhiban_ui.dart';

enum CreatorTaskState { waiting, running, done, failed, paused, warning }

class CreatorTaskStep {
  const CreatorTaskStep(
    this.title,
    this.state, {
    this.message,
    this.details,
    this.detailsExpanded = true,
    this.toggleDetails,
  });

  final String title;
  final CreatorTaskState state;
  final String? message;
  final Widget? details;
  final bool detailsExpanded;
  final VoidCallback? toggleDetails;
}

class CreatorTaskTimeline extends StatelessWidget {
  const CreatorTaskTimeline({super.key, required this.steps});

  final List<CreatorTaskStep> steps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, step) in steps.indexed)
          Stack(
            children: [
              if (index < steps.length - 1)
                PositionedDirectional(
                  start: 7.5,
                  top: 22,
                  bottom: 0,
                  child: ColoredBox(
                    color: colors.outlineVariant,
                    child: const SizedBox(width: 1),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 5, bottom: 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox.square(
                      dimension: 16,
                      child: Center(
                        child: switch (step.state) {
                          CreatorTaskState.running =>
                            const CupertinoActivityIndicator(radius: 7),
                          CreatorTaskState.done => Icon(
                              CupertinoIcons.check_mark,
                              size: 15,
                              color: colors.primary,
                            ),
                          CreatorTaskState.failed => Icon(
                              CupertinoIcons.exclamationmark_circle,
                              size: 15,
                              color: colors.error,
                            ),
                          CreatorTaskState.paused => Icon(
                              CupertinoIcons.pause_circle,
                              size: 15,
                              color: colors.onSurfaceVariant,
                            ),
                          CreatorTaskState.warning => const Icon(
                              CupertinoIcons.exclamationmark_triangle_fill,
                              size: 15,
                              color: Color(0xFFD97706),
                            ),
                          CreatorTaskState.waiting => Icon(
                              CupertinoIcons.circle,
                              size: 11,
                              color: colors.outline,
                            ),
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  step.title,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color:
                                        step.state == CreatorTaskState.waiting
                                            ? colors.onSurfaceVariant
                                            : colors.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (step.toggleDetails != null)
                                Tooltip(
                                  message:
                                      (step.details != null &&
                                              step.detailsExpanded)
                                          ? '收起${step.title}'
                                          : '展开${step.title}',
                                  child: Material(
                                    color: Colors.transparent,
                                    borderRadius: BorderRadius.circular(6),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      onTap: step.toggleDetails,
                                      splashFactory: NoSplash.splashFactory,
                                      splashColor: Colors.transparent,
                                      highlightColor: Colors.transparent,
                                      hoverColor:
                                          colors.surfaceContainerHighest,
                                      child: SizedBox.square(
                                        dimension: 24,
                                        child: Center(
                                          child: UiCollapsibleChevron(
                                            expanded: step.details != null &&
                                                step.detailsExpanded,
                                            size: 12,
                                            color: colors.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          if (step.message case final message?)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: step.state == CreatorTaskState.warning
                                  ? DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFFBEB),
                                        borderRadius: BorderRadius.circular(7),
                                        border: Border.all(
                                          color: const Color(0xFFFCD34D),
                                        ),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 5,
                                        ),
                                        child: Text(
                                          message,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                            color: const Color(0xFF92400E),
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                    )
                                  : Text(
                                      message,
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color: step.state ==
                                                CreatorTaskState.failed
                                            ? colors.error
                                            : colors.onSurfaceVariant,
                                      ),
                                    ),
                            ),
                          if (step.details case final details?)
                            UiAnimatedCollapse(
                              expanded: step.detailsExpanded,
                              child: Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: details,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
      ],
    );
  }
}
