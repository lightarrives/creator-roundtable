import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:zhiban_ui/zhiban_ui.dart';

import 'services/creator_asset_workflow.dart';

/// Unified visual tokens aligned with the finalized Blogger Distillation UI.
abstract final class RoundtablePalette {
  static const canvas = Color(0xFFF5F8FB);
  static const surface = Color(0xFFFFFFFF);
  static const ink = Color(0xFF182332);
  static const inkHover = Color(0xFF27384E);
  static const secondary = Color(0xFF54687D);
  static const muted = Color(0xFF74879A);
  static const line = Color(0xFFE2EAF0);
  static const softLine = Color(0xFFB2E2E9);
  static const soft = Color(0xFFEAF8FA);
  static const selected = Color(0xFFD7F3F7);
  static const selectedInk = Color(0xFF0B3C46);
  static const accent = Color(0xFF007287);
  static const inputFill = Color(0xFFF4F8FB);
  static const inputHoverFill = Color(0xFFF8FBFD);
  static const inputBorder = Color(0xFFD6E2EC);
  static const inputFocus = Color(0xFF26A9BE);
  static const userBubble = Color(0xFFDAF3F8);
  static const userBubbleInk = Color(0xFF0E3540);
  static const aiCardFill = Color(0xFFF6FAFB);
  static const aiCardBorder = Color(0xFFE6EFF3);
  static const historyBg = Color(0xFFF8FBFD);
  static const warningSurface = Color(0xFFFFFBF2);
  static const warningDot = Color(0xFFD97706);
  static const warningInk = Color(0xFF9A5B04);

  static const cardRadius = 14.0;
  static const controlRadius = 10.0;
  static const outerGap = 16.0;
}

BoxDecoration roundtableCardDecoration({
  double radius = RoundtablePalette.cardRadius,
  Color color = RoundtablePalette.surface,
  Color borderColor = RoundtablePalette.line,
  bool elevated = true,
}) =>
    BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor),
      boxShadow: elevated
          ? const [
              BoxShadow(
                color: Color(0x0A182332),
                blurRadius: 12,
                offset: Offset(0, 2),
              ),
            ]
          : null,
    );

ButtonStyle roundtablePrimaryButtonStyle({
  double minHeight = 34,
  double radius = 8,
  EdgeInsetsGeometry padding = const EdgeInsets.symmetric(horizontal: 12),
}) =>
    ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(0, minHeight)),
      padding: WidgetStatePropertyAll(padding),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return const Color(0xFFEDF1F4);
        }
        if (states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.pressed)) {
          return RoundtablePalette.inkHover;
        }
        return RoundtablePalette.ink;
      }),
      foregroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.disabled)
              ? const Color(0xFF8593A3)
              : Colors.white),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );

ButtonStyle roundtableSecondaryButtonStyle({
  double minHeight = 34,
  double radius = 8,
  EdgeInsetsGeometry padding = const EdgeInsets.symmetric(horizontal: 12),
}) =>
    ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(0, minHeight)),
      padding: WidgetStatePropertyAll(padding),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return const Color(0xFFEDF1F4);
        }
        if (states.contains(WidgetState.hovered)) {
          return const Color(0xFFF5F9FB);
        }
        return RoundtablePalette.surface;
      }),
      foregroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.disabled)
              ? const Color(0xFF8593A3)
              : RoundtablePalette.ink),
      side: WidgetStateProperty.resolveWith((states) => BorderSide(
            color: states.contains(WidgetState.hovered)
                ? const Color(0xFFC8D6E2)
                : RoundtablePalette.line,
          )),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      ),
    );

/// Unified theme for all dialogs in the Creator Roundtable workspace so modals
/// match the calm slate/cyan visual language without bright Material blue.
ThemeData roundtableDialogTheme(BuildContext context) =>
    applyRoundtableTheme(Theme.of(context));

/// Applies the calm slate/teal Roundtable palette to an existing [ThemeData]
/// (used both for dialogs and as the root theme of the standalone roundtable app).
ThemeData applyRoundtableTheme(ThemeData base) {
  final scheme = base.colorScheme.copyWith(
    primary: RoundtablePalette.accent,
    onPrimary: Colors.white,
    primaryContainer: RoundtablePalette.soft,
    onPrimaryContainer: RoundtablePalette.selectedInk,
    secondary: RoundtablePalette.secondary,
    secondaryContainer: RoundtablePalette.selected,
    onSecondaryContainer: RoundtablePalette.selectedInk,
    surface: RoundtablePalette.surface,
    surfaceContainerLowest: RoundtablePalette.surface,
    surfaceContainerLow: RoundtablePalette.inputFill,
    surfaceContainer: RoundtablePalette.inputFill,
    surfaceContainerHigh: RoundtablePalette.line,
    surfaceContainerHighest: RoundtablePalette.inputFill,
    onSurface: RoundtablePalette.ink,
    onSurfaceVariant: RoundtablePalette.secondary,
    outline: RoundtablePalette.inputBorder,
    outlineVariant: RoundtablePalette.line,
  );
  return base.copyWith(
    colorScheme: scheme,
    dialogTheme: DialogThemeData(
      backgroundColor: RoundtablePalette.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 18,
      shadowColor: const Color(0x28182332),
      // Keep side as BorderSide.none: on macOS, a non-none shape border adds a
      // Material foregroundPainter above child PlatformViews (InAppWebView),
      // creating a FlutterOverlayView that swallows all clicks and scroll events.
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      titleTextStyle: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        color: RoundtablePalette.ink,
        height: 1.3,
      ),
      contentTextStyle: const TextStyle(
        fontSize: 13.5,
        color: RoundtablePalette.secondary,
        height: 1.55,
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: RoundtablePalette.line,
      thickness: 1,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: roundtablePrimaryButtonStyle(
        minHeight: 34,
        radius: 9,
        padding: const EdgeInsets.symmetric(horizontal: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: roundtableSecondaryButtonStyle(
        minHeight: 34,
        radius: 9,
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: roundtableSecondaryButtonStyle(
        minHeight: 34,
        radius: 9,
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: RoundtablePalette.accent,
      linearTrackColor: RoundtablePalette.selected,
      linearMinHeight: 5,
      borderRadius: BorderRadius.all(Radius.circular(999)),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected)
              ? RoundtablePalette.accent
              : RoundtablePalette.muted),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected)
              ? RoundtablePalette.accent
              : Colors.transparent),
      checkColor: const WidgetStatePropertyAll(Colors.white),
      side: const BorderSide(color: RoundtablePalette.inputBorder, width: 1.4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: RoundtablePalette.ink,
      contentTextStyle: const TextStyle(
        fontSize: 13,
        color: Colors.white,
        height: 1.4,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      behavior: SnackBarBehavior.floating,
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      filled: true,
      fillColor: RoundtablePalette.inputFill,
      labelStyle: const TextStyle(
        fontSize: 13,
        color: RoundtablePalette.secondary,
      ),
      hintStyle: const TextStyle(
        fontSize: 13,
        color: RoundtablePalette.muted,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: RoundtablePalette.inputBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: RoundtablePalette.inputBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide:
            const BorderSide(color: RoundtablePalette.inputFocus, width: 1.4),
      ),
    ),
  );
}

Future<T?> showRoundtableDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  bool useRootNavigator = true,
}) =>
    showDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierColor: barrierColor ?? const Color(0x52182332),
      useRootNavigator: useRootNavigator,
      builder: (dialogContext) => Theme(
        data: roundtableDialogTheme(dialogContext),
        child: builder(dialogContext),
      ),
    );

class RoundtableTabItem {
  const RoundtableTabItem({
    required this.label,
    required this.icon,
    this.key,
  });

  final String label;
  final IconData icon;
  final Key? key;
}

/// Borderless capsule tab strip used consistently across top-level and creator
/// detail pages.
class RoundtableCapsuleTabs extends StatelessWidget {
  const RoundtableCapsuleTabs({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<RoundtableTabItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (index, item) in items.indexed) ...[
            if (index > 0) const SizedBox(width: 8),
            _CapsuleTabPill(
              key: item.key ?? ValueKey('roundtable-tab-$index-${item.label}'),
              label: item.label,
              icon: item.icon,
              selected: index == selectedIndex,
              onTap: () => onSelected(index),
            ),
          ],
        ],
      ),
    );
  }
}

class _CapsuleTabPill extends StatefulWidget {
  const _CapsuleTabPill({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_CapsuleTabPill> createState() => _CapsuleTabPillState();
}

class _CapsuleTabPillState extends State<_CapsuleTabPill> {
  bool _hovered = false;

  @override
  void didUpdateWidget(covariant _CapsuleTabPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected && _hovered) {
      _hovered = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bg = widget.selected
        ? RoundtablePalette.selected
        : _hovered
            ? RoundtablePalette.accent.withValues(alpha: .06)
            : RoundtablePalette.selected.withValues(alpha: 0);
    final borderColor = widget.selected
        ? RoundtablePalette.accent.withValues(alpha: .16)
        : RoundtablePalette.accent.withValues(alpha: 0);
    final fg = widget.selected
        ? RoundtablePalette.selectedInk
        : _hovered
            ? RoundtablePalette.ink
            : RoundtablePalette.secondary;
    final iconColor = widget.selected ? RoundtablePalette.accent : fg;
    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (_hovered) setState(() => _hovered = false);
            widget.onTap();
          },
          child: Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 15),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(widget.icon, size: 16, color: iconColor),
                const SizedBox(width: 7),
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: fg,
                    height: 1.2,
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

/// Clean iOS/macOS-style segmented control with transparent unselected tabs
/// and a crisp elevated white selected pill.
class RoundtableSegmentOption<T> {
  const RoundtableSegmentOption({required this.value, required this.label});

  final T value;
  final String label;
}

class RoundtableSegmentedControl<T> extends StatelessWidget {
  const RoundtableSegmentedControl({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<RoundtableSegmentOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final selectedIndex =
        options.indexWhere((option) => option.value == value);
    final alignmentX = options.length <= 1 || selectedIndex < 0
        ? 0.0
        : -1.0 + (2.0 * selectedIndex / (options.length - 1));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFEEF4F7),
        borderRadius: BorderRadius.circular(9),
      ),
      child: IntrinsicWidth(
        child: Stack(
          children: [
            if (selectedIndex >= 0 && options.isNotEmpty)
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedAlign(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment(alignmentX, 0),
                    child: FractionallySizedBox(
                      widthFactor: 1 / options.length,
                      heightFactor: 1,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 1),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.all(Radius.circular(7)),
                            boxShadow: [
                              BoxShadow(
                                color: Color(0x14182332),
                                blurRadius: 4,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final option in options)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1),
                      child: RoundtableSegmentItem(
                        label: option.label,
                        selected: option.value == value,
                        onTap: () => onChanged(option.value),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class RoundtableSegmentItem extends StatefulWidget {
  const RoundtableSegmentItem({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<RoundtableSegmentItem> createState() => _RoundtableSegmentItemState();
}

class _RoundtableSegmentItemState extends State<RoundtableSegmentItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 13),
            alignment: Alignment.center,
            decoration: !widget.selected && _hovered
                ? BoxDecoration(
                    color: RoundtablePalette.ink.withValues(alpha: .04),
                    borderRadius: BorderRadius.circular(7),
                  )
                : null,
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOut,
              style: TextStyle(
                fontSize: 13,
                fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500,
                color: widget.selected
                    ? RoundtablePalette.ink
                    : RoundtablePalette.secondary,
                height: 1.2,
              ),
              child: Text(widget.label),
            ),
          ),
        ),
      ),
    );
  }
}

/// High-DPI, vector-sharp asset card covers (176px tall) replacing the legacy
/// 3.58 cropped raster banners.
class CreatorAssetCover extends StatelessWidget {
  const CreatorAssetCover({super.key, required this.kind});

  final CreatorAssetKind kind;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 176,
        width: double.infinity,
        child: ExcludeSemantics(
          child: switch (kind) {
            CreatorAssetKind.ebook => const _BookAssetCover(),
            CreatorAssetKind.web => const _WebAssetCover(),
            CreatorAssetKind.skill => const _SkillAssetCover(),
          },
        ),
      );
}

class _BookAssetCover extends StatelessWidget {
  const _BookAssetCover();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0D323B), Color(0xFF154D59), Color(0xFF0D343E)],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0.05, -0.65),
                radius: 0.9,
                colors: [Color(0x385CE1F0), Color(0x005CE1F0)],
              ),
            ),
          ),
          Center(
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0014)
                ..rotateY(-0.18)
                ..rotateX(0.06),
              child: Container(
                width: 214,
                height: 138,
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(3),
                    bottomLeft: Radius.circular(3),
                    topRight: Radius.circular(10),
                    bottomRight: Radius.circular(10),
                  ),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF24616E),
                      Color(0xFF154550),
                      Color(0xFF0F323B),
                    ],
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: .22),
                    width: 1,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x84041016),
                      blurRadius: 24,
                      offset: Offset(-10, 14),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const Positioned.fill(
                      child: CustomPaint(painter: _BookHillsPainter()),
                    ),
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: 16,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.white.withValues(alpha: .32),
                              Colors.white.withValues(alpha: .1),
                              Colors.black.withValues(alpha: .28),
                              Colors.white.withValues(alpha: .08),
                              Colors.transparent,
                            ],
                            stops: const [0, 0.25, 0.56, 0.78, 1],
                          ),
                        ),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(26, 18, 14, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '实战手册',
                            style: TextStyle(
                              fontSize: 10,
                              letterSpacing: 1.2,
                              color: Color(0xE09DE2EC),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'AI 创业机会验证',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              height: 1.25,
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              shadows: [
                                Shadow(
                                  color: Color(0x5906181E),
                                  blurRadius: 8,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BookHillsPainter extends CustomPainter {
  const _BookHillsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final sunRect = Rect.fromLTWH(0, size.height * 0.35, size.width, size.height * 0.65);
    final sunPaint = Paint()
      ..shader = const RadialGradient(
        center: Alignment(0.45, 0.28),
        radius: 0.72,
        colors: [Color(0xE0FFD28A), Color(0x6BE89A56), Color(0x00174C57)],
        stops: [0, 0.45, 1],
      ).createShader(sunRect);
    canvas.drawRect(sunRect, sunPaint);

    final w = size.width;
    final h = size.height;

    final ridge1 = Path()
      ..moveTo(0, h * 0.74)
      ..quadraticBezierTo(w * 0.24, h * 0.52, w * 0.46, h * 0.66)
      ..quadraticBezierTo(w * 0.72, h * 0.78, w * 0.88, h * 0.58)
      ..lineTo(w, h * 0.66)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(ridge1, Paint()..color = const Color(0xB8184955));

    final ridge2 = Path()
      ..moveTo(0, h * 0.82)
      ..quadraticBezierTo(w * 0.28, h * 0.62, w * 0.56, h * 0.74)
      ..quadraticBezierTo(w * 0.82, h * 0.82, w, h * 0.66)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(ridge2, Paint()..color = const Color(0xFF103640));

    final ridge3 = Path()
      ..moveTo(0, h * 0.9)
      ..quadraticBezierTo(w * 0.34, h * 0.76, w * 0.68, h * 0.85)
      ..quadraticBezierTo(w * 0.86, h * 0.89, w, h * 0.81)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(ridge3, Paint()..color = const Color(0xFF0A232B));

    // Crisp pine silhouette on the right ridge.
    final pine = Path()
      ..moveTo(w * 0.81, h * 0.63)
      ..lineTo(w * 0.78, h * 0.82)
      ..lineTo(w * 0.84, h * 0.82)
      ..close();
    canvas.drawPath(pine, Paint()..color = const Color(0xFF07181F));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _WebAssetCover extends StatelessWidget {
  const _WebAssetCover();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0D1F42), Color(0xFF17366C), Color(0xFF0E234A)],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0.36, -0.64),
                radius: 0.9,
                colors: [Color(0x3D60A5FA), Color(0x0060A5FA)],
              ),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 288),
                child: Container(
                  height: 140,
                  decoration: BoxDecoration(
                    color: const Color(0xB80E1F40),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: const Color(0xFFBFDBFE).withValues(alpha: .24)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x6B040C1E),
                        blurRadius: 28,
                        offset: Offset(0, 14),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      Container(
                        height: 26,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .07),
                          border: Border(
                            bottom: BorderSide(
                                color: Colors.white.withValues(alpha: .08)),
                          ),
                        ),
                        child: Row(
                          children: [
                            for (var i = 0; i < 3; i++) ...[
                              if (i > 0) const SizedBox(width: 5),
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.white.withValues(alpha: .42),
                                ),
                              ),
                            ],
                            const SizedBox(width: 8),
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: .08),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Text(
                                  'ai-validation.app',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: Color(0xB8DBEAFE),
                                    fontFamily: 'monospace',
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 12,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0x3860A5FA),
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: const Text(
                                        '路线图',
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: Color(0xFF93C5FD),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    const Text(
                                      'AI 创业机会验证',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    _skeletonBar(0.92, .24),
                                    const SizedBox(height: 5),
                                    _skeletonBar(0.76, .17),
                                    const SizedBox(height: 5),
                                    _skeletonBar(0.54, .13),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                flex: 8,
                                child: Container(
                                  height: 82,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(8),
                                    gradient: const LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        Color(0x3360A5FA),
                                        Color(0x1493C5FD),
                                      ],
                                    ),
                                    border: Border.all(
                                      color: const Color(0xFFBFDBFE)
                                          .withValues(alpha: .18),
                                    ),
                                  ),
                                  child: const Center(
                                    child: Icon(
                                      CupertinoIcons.photo,
                                      size: 26,
                                      color: Color(0xD1BFDBFE),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _skeletonBar(double factor, double alpha) => FractionallySizedBox(
        widthFactor: factor,
        child: Container(
          height: 5,
          decoration: BoxDecoration(
            color: const Color(0xFFDBEAFE).withValues(alpha: alpha),
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      );
}

class _SkillAssetCover extends StatelessWidget {
  const _SkillAssetCover();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF241447), Color(0xFF3D2273), Color(0xFF291650)],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0, -0.52),
                radius: 0.9,
                colors: [Color(0x52A855F7), Color(0x00A855F7)],
              ),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _skillNode(CupertinoIcons.play_rectangle, '客户访谈'),
                    _skillArrow(),
                    _skillNode(CupertinoIcons.lab_flask, '付费验证', active: true),
                    _skillArrow(),
                    _skillNode(CupertinoIcons.checkmark_alt, '最小试点'),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _skillNode(IconData icon, String label, {bool active = false}) =>
      Container(
        width: 84,
        height: 90,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: active
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0x57A855F7), Color(0x3D7E22CE)],
                )
              : null,
          color: active ? null : Colors.white.withValues(alpha: .09),
          border: Border.all(
            color: active
                ? const Color(0x80D8B4FE)
                : const Color(0x38E9D5FF),
          ),
          boxShadow: [
            BoxShadow(
              color: active
                  ? const Color(0x5C6D28D9)
                  : const Color(0x470E0622),
              blurRadius: 20,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: const Color(0xFFF5EEFF)),
            const SizedBox(height: 8),
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFFF5EEFF),
              ),
            ),
          ],
        ),
      );

  Widget _skillArrow() => const Padding(
        padding: EdgeInsets.symmetric(horizontal: 6),
        child: Icon(
          CupertinoIcons.arrow_right,
          size: 15,
          color: Color(0xB8D8B4FE),
        ),
      );
}

enum CreatorSyncLogState { done, active, warning, error }

class CreatorSyncLogEntry {
  const CreatorSyncLogEntry({
    required this.time,
    required this.tag,
    required this.text,
    this.state = CreatorSyncLogState.done,
  });

  final String time;
  final String tag;
  final String text;
  final CreatorSyncLogState state;

  String get label => switch (tag) {
    '转写恢复' => '恢复',
    '蒸馏进度' => '进度',
    '转写组件' => '组件',
    '防风控' => '限速',
    _ => tag,
  };

  CreatorSyncLogEntry copyWith({CreatorSyncLogState? state, String? text}) =>
      CreatorSyncLogEntry(
        time: time,
        tag: tag,
        text: text ?? this.text,
        state: state ?? this.state,
      );

  Map<String, Object?> toJson() => {
        'time': time,
        'tag': tag,
        'text': text,
        'state': state.name,
      };

  static CreatorSyncLogEntry? fromJson(
    Object? raw, {
    bool settleActive = false,
  }) {
    if (raw is! Map) return null;
    final text = '${raw['text'] ?? ''}'.trim();
    if (text.isEmpty) return null;
    final time = '${raw['time'] ?? ''}';
    final tag = '${raw['tag'] ?? ''}';
    final stateName = '${raw['state'] ?? ''}';
    var state = switch (stateName) {
      'active' => CreatorSyncLogState.active,
      'warning' => CreatorSyncLogState.warning,
      'error' => CreatorSyncLogState.error,
      _ => CreatorSyncLogState.done,
    };
    if (settleActive && state == CreatorSyncLogState.active) {
      state = CreatorSyncLogState.done;
    }
    if (state == CreatorSyncLogState.done &&
        tag == '形象' &&
        (text.contains('暂未检测到') || text.contains('未启用图片模型'))) {
      state = CreatorSyncLogState.warning;
    }
    return CreatorSyncLogEntry(
      time: time,
      tag: tag,
      text: text,
      state: state,
    );
  }
}

void appendCreatorSyncLogEntry(
  List<CreatorSyncLogEntry> logs, {
  required String time,
  required String tag,
  required String text,
  required CreatorSyncLogState state,
  int maxEntries = 200,
}) {
  final isPortraitLane = tag == '形象';
  int? sameLaneLastIndex;
  for (var i = logs.length - 1; i >= 0; i--) {
    final entry = logs[i];
    if ((entry.tag == '形象') != isPortraitLane) continue;
    sameLaneLastIndex ??= i;
    if (entry.state == CreatorSyncLogState.active) {
      logs[i] = entry.copyWith(state: CreatorSyncLogState.done);
    }
  }
  if (sameLaneLastIndex != null &&
      sameLaneLastIndex == logs.length - 1 &&
      logs[sameLaneLastIndex].text == text) {
    logs[sameLaneLastIndex] = logs[sameLaneLastIndex].copyWith(state: state);
    return;
  }
  logs.add(CreatorSyncLogEntry(
    time: time,
    tag: tag,
    text: text,
    state: state,
  ));
  if (logs.length > maxEntries) {
    logs.removeRange(0, logs.length - maxEntries);
  }
}

enum CreatorSyncVisualStatus { idle, running, success, paused, failed }

/// Dedicated horizontal sync status bar with progress bar and collapsible
/// real-time logs for the Creator Works page.
class CreatorSyncStatusBar extends StatelessWidget {
  const CreatorSyncStatusBar({
    super.key,
    required this.status,
    required this.statusLabel,
    required this.subtitle,
    required this.actionLabel,
    required this.onAction,
    this.actionKey,
    this.progress,
    this.logs = const [],
    this.logsOpen = false,
    this.onToggleLogs,
    this.footer,
  });

  final CreatorSyncVisualStatus status;
  final String statusLabel;
  final String subtitle;
  final String actionLabel;
  final VoidCallback? onAction;
  final Key? actionKey;
  final double? progress;
  final List<CreatorSyncLogEntry> logs;
  final bool logsOpen;
  final VoidCallback? onToggleLogs;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final (dotColor, pillBg, pillFg) = switch (status) {
      CreatorSyncVisualStatus.running => (
          const Color(0xFF0099B3),
          const Color(0xFFE2F6FA),
          RoundtablePalette.accent,
        ),
      CreatorSyncVisualStatus.success => (
          const Color(0xFF1C9C5E),
          const Color(0xFFE6F7EE),
          const Color(0xFF18794B),
        ),
      CreatorSyncVisualStatus.paused => (
          RoundtablePalette.warningDot,
          RoundtablePalette.warningSurface,
          RoundtablePalette.warningInk,
        ),
      CreatorSyncVisualStatus.failed => (
          const Color(0xFFCF3348),
          const Color(0xFFFDECEF),
          const Color(0xFFB4233B),
        ),
      CreatorSyncVisualStatus.idle => (
          const Color(0xFF9FB0C0),
          const Color(0xFFF1F5F9),
          const Color(0xFF4F6478),
        ),
    };

    return Container(
      decoration: roundtableCardDecoration(),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(
              children: [
                Expanded(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    runSpacing: 6,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: dotColor,
                          boxShadow: status == CreatorSyncVisualStatus.idle
                              ? null
                              : [
                                  BoxShadow(
                                    color: dotColor.withValues(alpha: .26),
                                    spreadRadius: 3,
                                  ),
                                ],
                        ),
                      ),
                      const Text(
                        '作品同步',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: RoundtablePalette.ink,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 2),
                        decoration: BoxDecoration(
                          color: pillBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          statusLabel,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: pillFg,
                          ),
                        ),
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF6C8094),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (logs.isNotEmpty && onToggleLogs != null) ...[
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 30),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          backgroundColor: RoundtablePalette.inputFill,
                          foregroundColor: const Color(0xFF4A6277),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                          textStyle: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w500),
                        ),
                        onPressed: onToggleLogs,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(logsOpen ? '收起日志' : '查看日志'),
                            const SizedBox(width: 4),
                            UiCollapsibleChevron(
                              expanded: logsOpen,
                              size: 11.5,
                              color: const Color(0xFF4A6277),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    OutlinedButton(
                      key: actionKey,
                      style: roundtableSecondaryButtonStyle(minHeight: 30),
                      onPressed: onAction,
                      child: Text(actionLabel),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (status == CreatorSyncVisualStatus.running)
            SizedBox(
              height: 3,
              child: LinearProgressIndicator(
                value: progress == null ? null : math.min(1, math.max(0.08, progress!)),
                backgroundColor: const Color(0xFFEAF2F6),
                color: RoundtablePalette.accent,
              ),
            ),
          UiAnimatedCollapse(
            expanded: logsOpen && logs.isNotEmpty,
            child: logs.isEmpty
                ? const SizedBox.shrink()
                : Container(
                    decoration: const BoxDecoration(
                      color: Color(0xFFF7FAFC),
                      border: Border(top: BorderSide(color: Color(0xFFEDF2F6))),
                    ),
                    constraints: const BoxConstraints(maxHeight: 148),
                    child: ListView.separated(
                      reverse: true,
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      itemCount: logs.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (_, index) {
                        final entry = logs[logs.length - 1 - index];
                        final (tagBg, tagFg, textColor, mark, markColor) =
                            switch (entry.state) {
                          CreatorSyncLogState.active => (
                              const Color(0xFFDCF4F8),
                              RoundtablePalette.accent,
                              const Color(0xFF123C47),
                              '…',
                              const Color(0xFF00859C),
                            ),
                          CreatorSyncLogState.warning => (
                              const Color(0xFFFEF3C7),
                              const Color(0xFFB45309),
                              const Color(0xFF92400E),
                              '⚠',
                              const Color(0xFFD97706),
                            ),
                          CreatorSyncLogState.error => (
                              const Color(0xFFFDECEF),
                              const Color(0xFFB4233B),
                              const Color(0xFF9E2438),
                              '!',
                              const Color(0xFFCF3348),
                            ),
                          CreatorSyncLogState.done => (
                              const Color(0xFFE9F1F6),
                              const Color(0xFF4C657A),
                              const Color(0xFF425669),
                              '✓',
                              const Color(0xFF1C9C5E),
                            ),
                        };
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            SizedBox(
                              width: 56,
                              child: Text(
                                entry.time,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontFamily: 'monospace',
                                  color: Color(0xFF8295A7),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              width: 42,
                              alignment: Alignment.center,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 1),
                              decoration: BoxDecoration(
                                color: tagBg,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                entry.label,
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: tagFg,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: entry.state == CreatorSyncLogState.warning
                                  ? Text.rich(
                                      TextSpan(
                                        children: [
                                          const WidgetSpan(
                                            alignment:
                                                PlaceholderAlignment.middle,
                                            child: Padding(
                                              padding: EdgeInsets.only(right: 5),
                                              child: Icon(
                                                CupertinoIcons
                                                    .exclamationmark_triangle_fill,
                                                size: 13.5,
                                                color: Color(0xFFD97706),
                                              ),
                                            ),
                                          ),
                                          TextSpan(text: entry.text),
                                        ],
                                      ),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: textColor,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    )
                                  : Text(
                                      entry.text,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: textColor,
                                        fontWeight: entry.state ==
                                                CreatorSyncLogState.active
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                      ),
                                    ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 16,
                              child: entry.state == CreatorSyncLogState.warning
                                  ? Center(
                                      child: Icon(
                                        CupertinoIcons
                                            .exclamationmark_triangle_fill,
                                        size: 13.5,
                                        color: markColor,
                                      ),
                                    )
                                  : Text(
                                      mark,
                                      semanticsLabel: entry.state ==
                                              CreatorSyncLogState.active
                                          ? '进行中'
                                          : null,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: markColor,
                                      ),
                                    ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
          ),
          if (footer != null) footer!,
        ],
      ),
    );
  }
}
