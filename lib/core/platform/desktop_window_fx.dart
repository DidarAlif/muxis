import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart' as acrylic;
import 'package:window_manager/window_manager.dart';

/// Configures native Windows / macOS / Linux window transparency and
/// frameless floating Mini Player transitions cleanly without impacting mobile.
class DesktopWindowFx {
  DesktopWindowFx._();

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
    try {
      await windowManager.setHasShadow(false);
    } catch (_) {}
    try {
      await windowManager.setBackgroundColor(Colors.transparent);
      await windowManager.setTitleBarStyle(
        TitleBarStyle.hidden,
        windowButtonVisibility: false,
      );
      await windowManager.setAsFrameless();
    } catch (_) {}
    try {
      await acrylic.Window.setEffect(
        effect: acrylic.WindowEffect.transparent,
        color: Colors.transparent,
      );
    } catch (_) {}
    try {
      await windowManager.setMinimumSize(const Size(376, 138));
      await windowManager.setSize(const Size(432, 162));
      await windowManager.setResizable(false);
      await windowManager.setAlwaysOnTop(true);
      await windowManager.setAlignment(Alignment.bottomRight);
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
      await windowManager.setAlwaysOnTop(false);
      await windowManager.setResizable(true);
      await windowManager.setBackgroundColor(restoreBackground);
      await windowManager.setHasShadow(true);
      await windowManager.setMinimumSize(const Size(420, 600));
      await windowManager.setTitleBarStyle(
        TitleBarStyle.normal,
        windowButtonVisibility: true,
      );
      await windowManager.setSize(savedSize);
      if (savedPos != null) {
        await windowManager.setPosition(savedPos);
      } else {
        await windowManager.center();
      }
      await windowManager.focus();
    } catch (_) {}
  }
}
