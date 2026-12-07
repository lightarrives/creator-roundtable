import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// 全系统统一的折叠展开动效时长与曲线（桌面端轻快顺滑过渡）。
const Duration uiCollapsibleDuration = Duration(milliseconds: 160);
const Curve uiCollapsibleCurve = Curves.easeOutCubic;
const Curve uiCollapsibleReverseCurve = Curves.easeInCubic;

/// 统一的折叠箭头：Cupertino 细箭头 + 160ms 平滑 180° 旋转，展开时不变蓝。
class UiCollapsibleChevron extends StatelessWidget {
  const UiCollapsibleChevron({
    super.key,
    required this.expanded,
    this.size = 13,
    this.color,
    this.duration = uiCollapsibleDuration,
  });

  final bool expanded;
  final double size;
  final Color? color;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final resolvedColor =
        color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return AnimatedRotation(
      turns: expanded ? 0.5 : 0.0,
      duration: duration,
      curve: uiCollapsibleCurve,
      child: Icon(
        CupertinoIcons.chevron_down,
        size: size,
        color: resolvedColor,
      ),
    );
  }
}

/// 统一的折叠内容区：轻快高度展开 + 淡入淡出，完全收起时卸载子树避免冗余布局。
class UiAnimatedCollapse extends StatefulWidget {
  const UiAnimatedCollapse({
    super.key,
    required this.expanded,
    required this.child,
    this.duration = uiCollapsibleDuration,
    this.alignment = Alignment.topCenter,
    this.maintainState = false,
  });

  final bool expanded;
  final Widget child;
  final Duration duration;
  final AlignmentGeometry alignment;
  final bool maintainState;

  @override
  State<UiAnimatedCollapse> createState() => _UiAnimatedCollapseState();
}

class _UiAnimatedCollapseState extends State<UiAnimatedCollapse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: widget.expanded ? 1.0 : 0.0,
    duration: widget.duration,
  )..addStatusListener(_handleStatus);

  late final Animation<double> _heightFactor = CurvedAnimation(
    parent: _controller,
    curve: uiCollapsibleCurve,
    reverseCurve: uiCollapsibleReverseCurve,
  );

  late final Animation<double> _opacity = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.12, 1.0, curve: Curves.easeOut),
    reverseCurve: const Interval(0.0, 0.85, curve: Curves.easeIn),
  );

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && mounted) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant UiAnimatedCollapse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (oldWidget.expanded != widget.expanded) {
      if (widget.expanded) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatus);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final closed = !widget.expanded && _controller.isDismissed;
    if (closed && !widget.maintainState) {
      return const SizedBox.shrink();
    }
    final content = Offstage(
      offstage: closed,
      child: TickerMode(
        enabled: !closed,
        child: FadeTransition(
          opacity: _opacity,
          child: widget.child,
        ),
      ),
    );
    return ClipRect(
      child: AnimatedBuilder(
        animation: _controller,
        child: content,
        builder: (context, child) => Align(
          alignment: widget.alignment,
          heightFactor: _heightFactor.value.clamp(0.0, 1.0),
          child: child,
        ),
      ),
    );
  }
}

/// 统一的块级折叠组件，用于替代 Material 原生 [ExpansionTile]。
///
/// 无水波纹、支持轻 hover 底色、统一 Cupertino 细箭头旋转与 160ms 轻快展开收起。
class UiCollapsible extends StatefulWidget {
  const UiCollapsible({
    super.key,
    required this.title,
    required this.child,
    this.leading,
    this.trailing,
    this.initiallyExpanded = false,
    this.expanded,
    this.onChanged,
    this.collapsible = true,
    this.headerPadding =
        const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    this.contentPadding = EdgeInsets.zero,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
    this.headerBackgroundColor,
    this.hoverColor,
    this.chevronColor,
    this.chevronSize = 13,
    this.divider,
    this.maintainState = false,
  });

  final Widget title;
  final Widget child;
  final Widget? leading;
  final Widget? trailing;
  final bool initiallyExpanded;
  final bool? expanded;
  final ValueChanged<bool>? onChanged;
  final bool collapsible;
  final EdgeInsetsGeometry headerPadding;
  final EdgeInsetsGeometry contentPadding;
  final BorderRadius borderRadius;
  final Color? headerBackgroundColor;
  final Color? hoverColor;
  final Color? chevronColor;
  final double chevronSize;
  final Widget? divider;
  final bool maintainState;

  @override
  State<UiCollapsible> createState() => _UiCollapsibleState();
}

class _UiCollapsibleState extends State<UiCollapsible> {
  late bool _localExpanded = widget.initiallyExpanded;

  bool get _isExpanded => widget.expanded ?? _localExpanded;

  void _toggle() {
    if (!widget.collapsible) return;
    final next = !_isExpanded;
    if (widget.expanded == null) {
      setState(() => _localExpanded = next);
    }
    widget.onChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final expanded = _isExpanded;
    final headerContent = Padding(
      padding: widget.headerPadding,
      child: Row(
        children: [
          if (widget.leading != null) ...[
            widget.leading!,
            const SizedBox(width: 7),
          ],
          Expanded(child: widget.title),
          if (widget.trailing != null) ...[
            const SizedBox(width: 8),
            widget.trailing!,
          ],
          if (widget.collapsible) ...[
            const SizedBox(width: 6),
            UiCollapsibleChevron(
              expanded: expanded,
              size: widget.chevronSize,
              color: widget.chevronColor ?? scheme.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );

    final header = Semantics(
      button: widget.collapsible,
      expanded: expanded,
      child: Material(
        color: widget.headerBackgroundColor ?? Colors.transparent,
        borderRadius: widget.borderRadius,
        clipBehavior: Clip.antiAlias,
        child: widget.collapsible
            ? InkWell(
                onTap: _toggle,
                borderRadius: widget.borderRadius,
                splashFactory: NoSplash.splashFactory,
                splashColor: Colors.transparent,
                highlightColor: Colors.transparent,
                hoverColor: widget.hoverColor ??
                    scheme.onSurface.withValues(alpha: 0.04),
                child: headerContent,
              )
            : headerContent,
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        UiAnimatedCollapse(
          expanded: expanded,
          maintainState: widget.maintainState,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.divider != null) widget.divider!,
              Padding(
                padding: widget.contentPadding,
                child: widget.child,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
