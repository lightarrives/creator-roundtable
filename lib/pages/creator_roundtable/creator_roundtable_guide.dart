import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:zhiban_ui/zhiban_ui.dart' show UiIconButton;

import 'creator_roundtable_controls.dart';
import 'creator_roundtable_style.dart';

enum CreatorRoundtableGuideStep {
  model(
    title: '基础配置',
    description: '可在这里配置模型 API Key、默认模型，以及博主媒体的本机存储位置。',
  ),
  channel(
    title: '连接自媒体渠道',
    description: '连接抖音账号后，即可同步博主的作品列表与逐字稿内容。',
  ),
  creator(
    title: '添加第一位博主',
    description: '粘贴一条作品链接或分享文案，将博主加入列表并邀请入座圆桌。',
  );

  const CreatorRoundtableGuideStep({
    required this.title,
    required this.description,
  });

  final String title;
  final String description;

  bool get isFirst => index == 0;
  bool get isLast => index == values.length - 1;
}

class CreatorRoundtableGuide extends StatefulWidget {
  const CreatorRoundtableGuide({
    super.key,
    required this.step,
    this.onPrevious,
    required this.onNext,
    required this.onDismiss,
    required this.child,
  });

  final CreatorRoundtableGuideStep step;
  final VoidCallback? onPrevious;
  final VoidCallback onNext;
  final VoidCallback onDismiss;
  final Widget child;

  @override
  State<CreatorRoundtableGuide> createState() => _CreatorRoundtableGuideState();
}

class _CreatorRoundtableGuideState extends State<CreatorRoundtableGuide> {
  final _portal = OverlayPortalController()..show();

  @override
  Widget build(BuildContext context) => OverlayPortal.overlayChildLayoutBuilder(
        controller: _portal,
        child: widget.child,
        overlayChildBuilder: (context, layout) {
          final size = layout.overlaySize;
          final target = MatrixUtils.transformRect(
            layout.childPaintTransform,
            Offset.zero & layout.childSize,
          ).inflate(4);
          final step = widget.step;
          final total = CreatorRoundtableGuideStep.values.length;
          const margin = 12.0;
          final width =
              math.min(312.0, math.max(0.0, size.width - 2 * margin));
          final placeLeftOfTarget = target.right > size.width * 0.68 &&
              target.top < 120 &&
              target.left >= width + 2 * margin;
          final left = placeLeftOfTarget
              ? target.left - width - margin
              : (target.center.dx - width / 2)
                  .clamp(margin, math.max(margin, size.width - width - margin))
                  .toDouble();
          final roomBelow = size.height - target.bottom;
          final showBelow = placeLeftOfTarget ||
              roomBelow >= 196 ||
              roomBelow >= target.top;
          final offset = placeLeftOfTarget
              ? target.top
                  .clamp(margin, math.max(margin, size.height - 200))
                  .toDouble()
              : (showBelow ? target.bottom : size.height - target.top) + margin;
          final maxHeight = math.max(0.0, size.height - offset - margin);
          return Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(
                child: CustomPaint(
                  painter: _GuideSpotlight(
                    target: target,
                    overlayColor: const Color(0x52182332),
                    highlightColor: RoundtablePalette.accent,
                  ),
                ),
              ),
              Positioned(
                left: left,
                top: showBelow ? offset : null,
                bottom: showBelow ? null : offset,
                width: width,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxHeight),
                  child: Material(
                    color: RoundtablePalette.surface,
                    shadowColor: const Color(0x2E182332),
                    elevation: 14,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: const BorderSide(color: RoundtablePalette.line),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 14, 14, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: RoundtablePalette.soft,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: RoundtablePalette.softLine,
                                  ),
                                ),
                                child: Text(
                                  '快速开始 · ${step.index + 1} / $total',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: RoundtablePalette.accent,
                                    height: 1.2,
                                  ),
                                ),
                              ),
                              const Spacer(),
                              UiIconButton(
                                tooltip: '关闭引导',
                                showTooltip: false,
                                onTap: widget.onDismiss,
                                icon: CupertinoIcons.xmark,
                                color: RoundtablePalette.muted,
                                hoverColor: RoundtablePalette.inputFill,
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            step.title,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: RoundtablePalette.ink,
                              height: 1.3,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            step.description,
                            style: const TextStyle(
                              fontSize: 13,
                              color: RoundtablePalette.secondary,
                              height: 1.55,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (var i = 0; i < total; i++) ...[
                                    if (i > 0) const SizedBox(width: 5),
                                    AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 180),
                                      width: i == step.index ? 16 : 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: i == step.index
                                            ? RoundtablePalette.accent
                                            : RoundtablePalette.line,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const Spacer(),
                              if (!step.isFirst && widget.onPrevious != null) ...[
                                TextButton(
                                  key: const ValueKey('roundtable-guide-prev'),
                                  style: roundtableSecondaryButtonStyle(
                                    minHeight: 32,
                                    radius: 8,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 11,
                                    ),
                                  ),
                                  onPressed: widget.onPrevious,
                                  child: const Text('上一步'),
                                ),
                                const SizedBox(width: 8),
                              ],
                              FilledButton(
                                key: const ValueKey('roundtable-guide-next'),
                                style: roundtablePrimaryButtonStyle(
                                  minHeight: 32,
                                  radius: 8,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 13,
                                  ),
                                ),
                                onPressed: widget.onNext,
                                child: Text(step.isLast ? '开始使用' : '下一步'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
}

class _GuideSpotlight extends CustomPainter {
  const _GuideSpotlight({
    required this.target,
    required this.overlayColor,
    required this.highlightColor,
  });

  final Rect target;
  final Color overlayColor;
  final Color highlightColor;

  @override
  void paint(Canvas canvas, Size size) {
    final highlight = RRect.fromRectAndRadius(target,
        roundtableCreatorActionRadius.topLeft + const Radius.circular(4));
    final shadow = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(highlight);
    canvas.drawPath(shadow, Paint()..color = overlayColor);
    canvas.drawRRect(
      highlight.inflate(1.5),
      Paint()
        ..color = highlightColor.withValues(alpha: .28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
    canvas.drawRRect(
      highlight,
      Paint()
        ..color = highlightColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_GuideSpotlight oldDelegate) =>
      target != oldDelegate.target ||
      overlayColor != oldDelegate.overlayColor ||
      highlightColor != oldDelegate.highlightColor;
}
