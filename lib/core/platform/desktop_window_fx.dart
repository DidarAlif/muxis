import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart' as acrylic;
import 'package:window_manager/window_manager.dart';

/// Configures native Windows / macOS / Linux window transparency and
/// frameless floating Mini Player transitions cleanly without impacting mobile.
class DesktopWindowFx {
  DesktopWindowFx._();

  static const Size desktopDefaultSize = Size(1180, 750);
  static const Size desktopMinSize = Size(920, 650);

  static bool _acrylicReady = false;

  static bool get isDesktopOS =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  static Future<void> init() async {
    if (!isDesktopOS) return;
    try {
      await acrylic.Window.initialize();
      _acrylicReady = true;
    } catch (_) {}
  }

  static Future<void> enterMiniPlayer() async {
    if (!isDesktopOS) return;
    if (!_acrylicReady) {
      await init();
    }
    // Apply native per-pixel transparent DWM / NSWindow backing BEFORE
    // stripping frame chrome so Windows does not latch a black backing rectangle.
    try {
      await windowManager.setBackgroundColor(Colors.transparent);
      await acrylic.Window.setEffect(
        effect: acrylic.WindowEffect.transparent,
        color: Colors.transparent,
      );
    } catch (_) {}
    try {
      await windowManager.setHasShadow(false);
      await windowManager.setTitleBarStyle(
        TitleBarStyle.hidden,
        windowButtonVisibility: false,
      );
      await windowManager.setAsFrameless();
    } catch (_) {}
    // Brief delay + resize after WindowEffect.transparent ensures Windows DWM
    // processes WM_SIZE with extended transparent client margins cleanly.
    await Future<void>.delayed(const Duration(milliseconds: 24));
    try {
      await windowManager.setMinimumSize(const Size(392, 146));
      await windowManager.setSize(const Size(446, 168));
      await windowManager.setResizable(false);
      await windowManager.setAlwaysOnTop(true);
      await windowManager.setAlignment(Alignment.bottomRight);
      await windowManager.setBackgroundColor(Colors.transparent);
    } catch (_) {}
  }

  static Future<void> exitMiniPlayer({
    required Size savedSize,
    required Offset? savedPos,
    required Color restoreBackground,
    required bool isDark,
  }) async {
    if (!isDesktopOS) return;
    try {
      await acrylic.Window.setEffect(
        effect: Platform.isMacOS
            ? acrylic.WindowEffect.solid
            : acrylic.WindowEffect.disabled,
        color: restoreBackground,
        dark: isDark,
      );
    } catch (_) {}
    try {
      await windowManager.setOpacity(1.0);
      await windowManager.setAlwaysOnTop(false);
      await windowManager.setResizable(true);
      await windowManager.setBackgroundColor(restoreBackground);
      await windowManager.setHasShadow(true);
      await windowManager.setMinimumSize(desktopMinSize);
      await windowManager.setTitleBarStyle(
        TitleBarStyle.normal,
        windowButtonVisibility: true,
      );
      final restoredSize = Size(
        savedSize.width < desktopMinSize.width
            ? desktopMinSize.width
            : savedSize.width,
        savedSize.height < desktopMinSize.height
            ? desktopMinSize.height
            : savedSize.height,
      );
      await windowManager.setSize(restoredSize);
      if (savedPos != null) {
        await windowManager.setPosition(savedPos);
      } else {
        await windowManager.center();
      }
      await windowManager.focus();
    } catch (_) {}
  }
}
