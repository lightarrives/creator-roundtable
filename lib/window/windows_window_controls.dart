import 'dart:async';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

/// Custom Windows caption controls (minimize, maximize/restore, close)
/// matching native Windows 11 appearance and hover feedback.
class WindowsWindowCaptionButtons extends StatefulWidget {
  const WindowsWindowCaptionButtons({
    super.key,
    this.height = 32,
    this.brightness = Brightness.light,
  });

  final double height;
  final Brightness brightness;

  @override
  State<WindowsWindowCaptionButtons> createState() =>
      _WindowsWindowCaptionButtonsState();
}

class _WindowsWindowCaptionButtonsState
    extends State<WindowsWindowCaptionButtons> with WindowListener {
  bool _isMaximized = false;

  @override
  void initState() {
    super.initState();
    try {
      windowManager.addListener(this);
      unawaited(_syncMaximizedState());
    } catch (_) {
      // Ignore when running in widget tests without a platform channel.
    }
  }

  @override
  void dispose() {
    try {
      windowManager.removeListener(this);
    } catch (_) {
      // Ignore when running in widget tests without a platform channel.
    }
    super.dispose();
  }

  Future<void> _syncMaximizedState() async {
    try {
      final maximized = await windowManager.isMaximized();
      if (mounted && maximized != _isMaximized) {
        setState(() => _isMaximized = maximized);
      }
    } catch (_) {
      // Ignore when running in widget tests without a platform channel.
    }
  }

  @override
  void onWindowMaximize() {
    if (mounted) {
      setState(() => _isMaximized = true);
    }
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) {
      setState(() => _isMaximized = false);
    }
  }

  @override
  void onWindowRestore() {
    if (mounted) {
      setState(() => _isMaximized = false);
    }
  }

  Future<void> _handleMinimize() async {
    try {
      final minimized = await windowManager.isMinimized();
      if (minimized) {
        await windowManager.restore();
      } else {
        await windowManager.minimize();
      }
    } catch (_) {}
  }

  Future<void> _handleMaximizeOrRestore() async {
    try {
      if (_isMaximized) {
        await windowManager.unmaximize();
      } else {
        await windowManager.maximize();
      }
    } catch (_) {}
  }

  Future<void> _handleClose() async {
    try {
      await windowManager.close();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: widget.height,
          child: Tooltip(
            message: '最小化',
            child: WindowCaptionButton.minimize(
              brightness: widget.brightness,
              onPressed: _handleMinimize,
            ),
          ),
        ),
        SizedBox(
          height: widget.height,
          child: Tooltip(
            message: _isMaximized ? '还原' : '最大化',
            child: _isMaximized
                ? WindowCaptionButton.unmaximize(
                    brightness: widget.brightness,
                    onPressed: _handleMaximizeOrRestore,
                  )
                : WindowCaptionButton.maximize(
                    brightness: widget.brightness,
                    onPressed: _handleMaximizeOrRestore,
                  ),
          ),
        ),
        SizedBox(
          height: widget.height,
          child: Tooltip(
            message: '关闭',
            child: WindowCaptionButton.close(
              brightness: widget.brightness,
              onPressed: _handleClose,
            ),
          ),
        ),
      ],
    );
  }
}

/// Borderless Windows title strip with no title text or icon: full-width
/// drag-to-move area plus flush top-right window caption buttons.
class WindowsTitleBar extends StatelessWidget {
  const WindowsTitleBar({
    super.key,
    this.height = 32,
    this.backgroundColor = Colors.transparent,
    this.brightness = Brightness.light,
  });

  final double height;
  final Color backgroundColor;
  final Brightness brightness;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: backgroundColor,
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            const Expanded(
              child: DragToMoveArea(
                child: SizedBox.expand(),
              ),
            ),
            WindowsWindowCaptionButtons(
              height: height,
              brightness: brightness,
            ),
          ],
        ),
      ),
    );
  }
}
