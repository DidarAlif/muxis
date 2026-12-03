import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/app.dart';
import 'core/audio/muxis_audio_handler.dart';
import 'core/config/app_config.dart';
import 'core/database/database_service.dart';
import 'core/platform/default_player_service.dart';
import 'core/platform/desktop_window_fx.dart';

void main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  // Handle sub-window title-bar process if invoked by desktop_webview_window
  if (!kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
    if (runWebViewTitleBarWidget(args)) {
      return;
    }
    // Single-instance check: if an audio file was clicked while MUXIS is already
    // open, hand the path to the running window and exit immediately without flashing.
    if (await DefaultPlayerService.handleStartupArgs(args)) {
      exit(0);
    }
  }

  if (!kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
    try {
      await windowManager.ensureInitialized();
      await DesktopWindowFx.init();
      const windowOptions = WindowOptions(
        size: DesktopWindowFx.desktopDefaultSize,
        minimumSize: DesktopWindowFx.desktopMinSize,
        center: true,
        backgroundColor: Colors.transparent,
        title: 'MUXIS',
      );
      await windowManager.waitUntilReadyToShow(windowOptions, () async {
        await windowManager.show();
        await windowManager.focus();
      });
    } catch (_) {}
  }

  // 1. Safely attempt to load .env if present
  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {
    // Falls back gracefully to compile-time --dart-define or defaults
  }

  // 2. Initialize Supabase Client if configured
  if (AppConfig.isSupabaseConfigured) {
    try {
      await Supabase.initialize(
        url: AppConfig.supabaseUrl,
        anonKey: AppConfig.supabaseAnonKey,
      );
    } catch (_) {
      // Offline fallback: app continues in 100% offline local mode
    }
  }

  // 3. Initialize Local Offline Database
  final databaseService = DatabaseService();
  await databaseService.init();

  // 4. Initialize Android / iOS Background Media Notification Service
  await MuxisAudioHandler.initGlobal();

  runApp(
    ProviderScope(
      overrides: [databaseServiceProvider.overrideWithValue(databaseService)],
      child: const MuxisApp(),
    ),
  );
}
