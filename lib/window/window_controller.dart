import 'package:flutter/material.dart';
import 'package:zhiban_ui/utils/platform_utils.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

const double _macOsInitialVerticalFreeSpaceFactor = 1 / 3;

/// Calculates the default top-left position inside a screen's visible area.
///
/// macOS uses an upper-biased vertical position so the window keeps more room
/// above the Dock. Other desktop platforms retain geometric centering.
Offset calculateInitialWindowPosition({
  required Offset visiblePosition,
  required Size visibleSize,
  required Size windowSize,
  required bool biasVerticallyUp,
}) {
  final remainingWidth =
      (visibleSize.width - windowSize.width).clamp(0.0, double.infinity);
  final remainingHeight =
      (visibleSize.height - windowSize.height).clamp(0.0, double.infinity);
  final verticalFactor =
      biasVerticallyUp ? _macOsInitialVerticalFreeSpaceFactor : 0.5;

  return Offset(
    visiblePosition.dx + remainingWidth / 2,
    visiblePosition.dy + remainingHeight * verticalFactor,
  );
}

class WindowController {
  WindowController._();

  static final WindowController instance = WindowController._();

  static const Size _homeInitialSize = Size(1080, 820);
  static const Size _homeMinSize = Size(900, 620);
  static const double _screenMargin = 32;

  bool _initialized = false;

  Future<void> init() async {
    if (!PlatformUtils.isDesktop || _initialized) {
      return;
    }

    await windowManager.ensureInitialized();

    final options = WindowOptions(
      center: true,
      skipTaskbar: false,
      titleBarStyle: TitleBarStyle.hidden,
      windowButtonVisibility: !PlatformUtils.isWindows,
    );

    await windowManager.waitUntilReadyToShow(options, () async {
      await _showHomeWindow();
      await windowManager.show();
      await windowManager.focus();
    });

    _initialized = true;
  }

  Future<void> _showHomeWindow() async {
    final windowSize = await _fitSizeToPrimaryScreen(_homeInitialSize);
    final minSize = await _fitSizeToPrimaryScreen(_homeMinSize);
    await windowManager.setResizable(true);
    await windowManager.setMinimumSize(minSize);
    await windowManager.setSize(windowSize);
    await _moveToPrimaryScreen(windowSize);
  }

  Future<Size> _fitSizeToPrimaryScreen(Size size) async {
    try {
      final display = await screenRetriever.getPrimaryDisplay();
      final visibleSize = display.visibleSize ?? display.size;
      final maxWidth =
          (visibleSize.width - _screenMargin * 2).clamp(1.0, double.infinity);
      final maxHeight =
          (visibleSize.height - _screenMargin * 2).clamp(1.0, double.infinity);
      return Size(
        size.width.clamp(1.0, maxWidth),
        size.height.clamp(1.0, maxHeight),
      );
    } catch (_) {
      return size;
    }
  }

  Future<void> _moveToPrimaryScreen(Size windowSize) async {
    try {
      final display = await screenRetriever.getPrimaryDisplay();
      final visiblePosition = display.visiblePosition ?? Offset.zero;
      final visibleSize = display.visibleSize ?? display.size;
      final position = calculateInitialWindowPosition(
        visiblePosition: visiblePosition,
        visibleSize: visibleSize,
        windowSize: windowSize,
        biasVerticallyUp: PlatformUtils.isMacOS,
      );
      await windowManager.setPosition(position);
    } catch (_) {
      // fallback: if screen info unavailable, keep existing center behavior
      await windowManager.center();
    }
  }
}
