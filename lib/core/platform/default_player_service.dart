import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../shared/models/track.dart';
import '../../shared/utils/storage_scanner_utils.dart';
import '../audio/audio_playback_service.dart';
import '../database/database_service.dart';
import '../local_scanner/local_library_scanner.dart';

class DefaultPlayerResult {
  final bool ok;
  final bool openedSystemSettings;
  final String message;

  const DefaultPlayerResult({
    required this.ok,
    this.openedSystemSettings = false,
    required this.message,
  });
}

/// Cross-platform handler for:
/// 1. Accepting audio files clicked or opened from OS file managers ("Open with MUXIS"
///    and OS Default Audio Player associations across Windows, macOS, Linux, Android, iOS).
/// 2. Forwarding external file launches to an already-running desktop window so clicking
///    a song plays immediately in the active MUXIS window instead of opening duplicates.
/// 3. Registering MUXIS as a supported / default audio player per OS.
class DefaultPlayerService {
  DefaultPlayerService._();

  static const MethodChannel _externalAudioChannel = MethodChannel(
    'app.muxis/external_audio',
  );

  static const Set<String> _extraAudioExtensions = {
    '.wma',
    '.aiff',
    '.aif',
    '.alac',
    '.webm',
  };

  static const List<String> _windowsAudioExtensions = [
    '.mp3',
    '.flac',
    '.m4a',
    '.aac',
    '.wav',
    '.ogg',
    '.opus',
    '.wma',
    '.aiff',
    '.aif',
  ];

  static final List<String> _startupPendingFiles = [];
  static ServerSocket? _ipcServer;
  static bool _channelHandlerRegistered = false;
  static void Function(List<String> paths)? _onFilesCallback;

  static bool isSupportedAudioPath(String rawPath) {
    if (StorageScannerHelper.isSupportedAudioFile(rawPath)) return true;
    final lower = rawPath.toLowerCase();
    final dotIdx = lower.lastIndexOf('.');
    if (dotIdx == -1 || dotIdx >= lower.length - 1) return false;
    return _extraAudioExtensions.contains(lower.substring(dotIdx));
  }

  /// Resolves a CLI arg or URI (`file://...` or raw OS path) into an existing
  /// local audio file path, or returns `null` if it is not a playable audio file.
  static String? normalizeAudioArg(String rawArg) {
    var trimmed = rawArg.trim();
    if (trimmed.isEmpty) return null;
    if ((trimmed.startsWith('"') && trimmed.endsWith('"')) ||
        (trimmed.startsWith("'") && trimmed.endsWith("'"))) {
      trimmed = trimmed.substring(1, trimmed.length - 1).trim();
    }
    if (trimmed.isEmpty || trimmed.startsWith('-')) return null;

    if (trimmed.toLowerCase().startsWith('file://')) {
      try {
        final parsed = Uri.tryParse(trimmed);
        if (parsed != null && parsed.scheme.toLowerCase() == 'file') {
          trimmed = parsed.toFilePath(windows: !kIsWeb && Platform.isWindows);
        }
      } catch (_) {}
    }

    if (!isSupportedAudioPath(trimmed)) return null;
    try {
      final f = File(trimmed);
      if (f.existsSync()) return f.absolute.path;
    } catch (_) {}
    return null;
  }

  static List<String> extractAudioPathsFromArgs(List<String> args) {
    if (kIsWeb || args.isEmpty) return const [];
    final seen = <String>{};
    final out = <String>[];
    for (final arg in args) {
      final resolved = normalizeAudioArg(arg);
      if (resolved != null && seen.add(resolved.toLowerCase())) {
        out.add(resolved);
      }
    }
    return out;
  }

  static File _ipcPortFile() =>
      File(p.join(Directory.systemTemp.path, 'muxis_single_instance.port'));

  /// Called early in `main(args)` on desktop OSes.
  /// If audio files were clicked and another MUXIS window is already running,
  /// forwards those paths to the running instance and returns `true` (caller exits).
  static Future<bool> handleStartupArgs(List<String> args) async {
    if (kIsWeb ||
        !(Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
      return false;
    }
    final audioPaths = extractAudioPathsFromArgs(args);
    if (audioPaths.isEmpty) return false;

    final forwarded = await _tryForwardArgsToRunningInstance(audioPaths);
    if (forwarded) return true;

    for (final path in audioPaths) {
      if (!_startupPendingFiles.contains(path)) {
        _startupPendingFiles.add(path);
      }
    }
    return false;
  }

  static Future<bool> _tryForwardArgsToRunningInstance(
    List<String> audioPaths,
  ) async {
    final portFile = _ipcPortFile();
    try {
      if (!await portFile.exists()) return false;
      final raw = (await portFile.readAsString()).trim();
      final port = int.tryParse(raw);
      if (port == null || port <= 0 || port > 65535) return false;

      Socket? socket;
      try {
        socket = await Socket.connect(
          InternetAddress.loopbackIPv4,
          port,
          timeout: const Duration(milliseconds: 350),
        );
        final payload = jsonEncode({
          'action': 'open_audio',
          'paths': audioPaths,
        });
        socket.write('$payload\n');
        await socket.flush();
        await socket.close();
        return true;
      } catch (_) {
        return false;
      } finally {
        socket?.destroy();
      }
    } catch (_) {
      return false;
    }
  }

  /// Initializes both desktop single-instance IPC and mobile/macOS platform channel listeners,
  /// then drains any pending startup files immediately.
  static Future<void> initializeListener(
    void Function(List<String> paths) onFilesOpened,
  ) async {
    if (kIsWeb) return;
    _onFilesCallback = onFilesOpened;

    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      await _startDesktopIpcServer();
    }

    if ((Platform.isAndroid || Platform.isIOS || Platform.isMacOS) &&
        !_channelHandlerRegistered) {
      _channelHandlerRegistered = true;
      _externalAudioChannel.setMethodCallHandler((call) async {
        if (call.method == 'onOpenAudioFile') {
          final collected = _coercePathsFromPlatformArg(call.arguments);
          if (collected.isNotEmpty) {
            _onFilesCallback?.call(collected);
          }
        }
        return null;
      });
    }

    if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
      try {
        final initial = await _externalAudioChannel.invokeMethod<List<dynamic>>(
          'getInitialAudioFiles',
        );
        if (initial != null && initial.isNotEmpty) {
          final collected = _coercePathsFromPlatformArg(initial);
          for (final path in collected) {
            if (!_startupPendingFiles.contains(path)) {
              _startupPendingFiles.add(path);
            }
          }
        }
      } catch (_) {}
    }

    if (_startupPendingFiles.isNotEmpty) {
      final pending = List<String>.from(_startupPendingFiles);
      _startupPendingFiles.clear();
      _onFilesCallback?.call(pending);
    }
  }

  static List<String> _coercePathsFromPlatformArg(dynamic arg) {
    final out = <String>[];
    final seen = <String>{};
    void tryAdd(String raw) {
      final resolved = normalizeAudioArg(raw);
      if (resolved != null && seen.add(resolved.toLowerCase())) {
        out.add(resolved);
      }
    }

    if (arg is String) {
      tryAdd(arg);
    } else if (arg is List) {
      for (final item in arg) {
        if (item != null) tryAdd(item.toString());
      }
    }
    return out;
  }

  static Future<void> _startDesktopIpcServer() async {
    if (_ipcServer != null) return;
    try {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      _ipcServer = server;
      await _ipcPortFile().writeAsString('${server.port}', flush: true);

      server.listen(
        (socket) {
          final buffer = StringBuffer();
          socket.listen(
            (data) {
              buffer.write(utf8.decode(data, allowMalformed: true));
              final content = buffer.toString();
              if (!content.contains('\n')) return;
              final lines = content.split('\n');
              buffer
                ..clear()
                ..write(lines.last);
              for (int i = 0; i < lines.length - 1; i++) {
                _handleIpcLine(lines[i]);
              }
            },
            onDone: () {
              final remaining = buffer.toString().trim();
              if (remaining.isNotEmpty) {
                _handleIpcLine(remaining);
              }
              try {
                socket.destroy();
              } catch (_) {}
            },
            onError: (_) {
              try {
                socket.destroy();
              } catch (_) {}
            },
          );
        },
        onError: (_) {},
      );
    } catch (_) {}
  }

  static void _handleIpcLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic> &&
          decoded['action'] == 'open_audio') {
        final paths = _coercePathsFromPlatformArg(decoded['paths']);
        if (paths.isNotEmpty) {
          _onFilesCallback?.call(paths);
        }
      }
    } catch (_) {}
  }

  static Future<void> dispose() async {
    try {
      await _ipcServer?.close();
    } catch (_) {}
    _ipcServer = null;
  }

  /// Parses external local audio files into playable [Track] items, saves them
  /// to the offline library, and starts immediate playback without user prompts.
  static Future<Track?> playExternalFiles(
    List<String> rawPaths,
    AudioPlaybackService audioService,
    DatabaseService db,
  ) async {
    if (kIsWeb || rawPaths.isEmpty) return null;
    final tracks = <Track>[];
    final seen = <String>{};

    for (final raw in rawPaths) {
      final normalized = normalizeAudioArg(raw);
      if (normalized == null || !seen.add(normalized.toLowerCase())) continue;
      final track = LocalLibraryScanner.buildTrackFromFile(File(normalized));
      tracks.add(track);
    }
    if (tracks.isEmpty) return null;

    try {
      await db.saveTracks(tracks);
    } catch (_) {}

    await audioService.playTrack(tracks.first, newQueue: tracks);
    return tracks.first;
  }

  /// Registers MUXIS as an OS audio file handler and, where OS policy allows or
  /// requires interactive confirmation, triggers default assignment or opens OS Default Apps.
  static Future<DefaultPlayerResult> setAsDefaultAudioPlayer() async {
    if (kIsWeb) {
      return const DefaultPlayerResult(
        ok: false,
        message: 'Install the MUXIS native app to set it as your OS audio player.',
      );
    }

    if (Platform.isWindows) {
      return _setWindowsDefaultAudioPlayer();
    }
    if (Platform.isMacOS) {
      return _setMacOsDefaultAudioPlayer();
    }
    if (Platform.isLinux) {
      return _setLinuxDefaultAudioPlayer();
    }
    if (Platform.isAndroid) {
      return _setAndroidDefaultAudioPlayer();
    }
    if (Platform.isIOS) {
      return const DefaultPlayerResult(
        ok: true,
        message:
            'MUXIS supports "Open in MUXIS" & Share Sheet from the Apple Files app for MP3, FLAC, M4A, AAC, WAV, and AIFF.',
      );
    }

    return const DefaultPlayerResult(
      ok: false,
      message: 'Unsupported platform for default audio player registration.',
    );
  }

  static Future<DefaultPlayerResult> _setWindowsDefaultAudioPlayer() async {
    try {
      final exePath = Platform.resolvedExecutable;
      final iconVal = '"$exePath",0';
      final cmdVal = '"$exePath" "%1"';
      final appNameKey = p.basename(exePath);

      Future<void> regAdd(List<String> args) async {
        await Process.run('reg', ['add', ...args, '/f'], runInShell: false);
      }

      await regAdd([
        r'HKCU\Software\Classes\Muxis.AudioFile',
        '/ve',
        '/t',
        'REG_SZ',
        '/d',
        'MUXIS Audio File',
      ]);
      await regAdd([
        r'HKCU\Software\Classes\Muxis.AudioFile',
        '/v',
        'FriendlyTypeName',
        '/t',
        'REG_SZ',
        '/d',
        'MUXIS Audio File',
      ]);
      await regAdd([
        r'HKCU\Software\Classes\Muxis.AudioFile\DefaultIcon',
        '/ve',
        '/t',
        'REG_SZ',
        '/d',
        iconVal,
      ]);
      await regAdd([
        r'HKCU\Software\Classes\Muxis.AudioFile\shell\open',
        '/ve',
        '/t',
        'REG_SZ',
        '/d',
        'Play in MUXIS',
      ]);
      await regAdd([
        r'HKCU\Software\Classes\Muxis.AudioFile\shell\open\command',
        '/ve',
        '/t',
        'REG_SZ',
        '/d',
        cmdVal,
      ]);

      final appClassKey = 'HKCU\\Software\\Classes\\Applications\\$appNameKey';
      await regAdd([
        appClassKey,
        '/v',
        'FriendlyAppName',
        '/t',
        'REG_SZ',
        '/d',
        'MUXIS',
      ]);
      await regAdd([
        '$appClassKey\\shell\\open\\command',
        '/ve',
        '/t',
        'REG_SZ',
        '/d',
        cmdVal,
      ]);

      await regAdd([
        r'HKCU\Software\Clients\Media\MUXIS\Capabilities',
        '/v',
        'ApplicationName',
        '/t',
        'REG_SZ',
        '/d',
        'MUXIS',
      ]);
      await regAdd([
        r'HKCU\Software\Clients\Media\MUXIS\Capabilities',
        '/v',
        'ApplicationDescription',
        '/t',
        'REG_SZ',
        '/d',
        'MUXIS High-Fidelity Music Streaming & Local Audio Player',
      ]);
      await regAdd([
        r'HKCU\Software\RegisteredApplications',
        '/v',
        'MUXIS',
        '/t',
        'REG_SZ',
        '/d',
        r'Software\Clients\Media\MUXIS\Capabilities',
      ]);

      for (final ext in _windowsAudioExtensions) {
        await regAdd([
          'HKCU\\Software\\Classes\\$ext\\OpenWithProgids',
          '/v',
          'Muxis.AudioFile',
          '/t',
          'REG_NONE',
        ]);
        await regAdd([
          '$appClassKey\\SupportedTypes',
          '/v',
          ext,
          '/t',
          'REG_SZ',
          '/d',
          '',
        ]);
        await regAdd([
          r'HKCU\Software\Clients\Media\MUXIS\Capabilities\FileAssociations',
          '/v',
          ext,
          '/t',
          'REG_SZ',
          '/d',
          'Muxis.AudioFile',
        ]);
      }

      var openedSettings = false;
      try {
        await Process.start(
          'cmd',
          ['/c', 'start', '', 'ms-settings:defaultapps'],
          mode: ProcessStartMode.detached,
        );
        openedSettings = true;
      } catch (_) {}

      return DefaultPlayerResult(
        ok: true,
        openedSystemSettings: openedSettings,
        message: openedSettings
            ? 'MUXIS is registered for MP3, FLAC, M4A, AAC, WAV, OGG, Opus, WMA & AIFF. Pick MUXIS in the Windows Default Apps window to make it primary.'
            : 'MUXIS is registered for audio files. Right-click any track -> Open with -> Choose another app -> MUXIS (Always).',
      );
    } catch (e) {
      return DefaultPlayerResult(
        ok: false,
        message: 'Could not register Windows file associations: $e',
      );
    }
  }

  static Future<DefaultPlayerResult> _setMacOsDefaultAudioPlayer() async {
    try {
      final applied =
          await _externalAudioChannel.invokeMethod<bool>(
            'setDefaultAudioPlayer',
          ) ??
          false;
      if (applied) {
        return const DefaultPlayerResult(
          ok: true,
          message:
              'MUXIS is now set as your macOS default handler for MP3, FLAC, M4A, AAC, WAV, OGG & AIFF files.',
        );
      }
      return const DefaultPlayerResult(
        ok: false,
        message:
            'Finder -> right-click any audio file -> Get Info -> Open with: MUXIS -> Change All.',
      );
    } catch (e) {
      return DefaultPlayerResult(
        ok: false,
        message: 'Could not update macOS LaunchServices handler: $e',
      );
    }
  }

  static Future<DefaultPlayerResult> _setLinuxDefaultAudioPlayer() async {
    try {
      final home = Platform.environment['HOME'];
      if (home == null || home.isEmpty) {
        return const DefaultPlayerResult(
          ok: false,
          message: 'HOME directory not available to write .desktop entry.',
        );
      }

      final exePath = Platform.resolvedExecutable;
      final appsDir = Directory(p.join(home, '.local', 'share', 'applications'));
      if (!await appsDir.exists()) {
        await appsDir.create(recursive: true);
      }

      // Copy bundled brand icon if available beside the executable
      var iconValue = 'audio-x-generic';
      final iconDir = Directory(
        p.join(home, '.local', 'share', 'icons', 'hicolor', '256x256', 'apps'),
      );
      final exeDir = p.dirname(exePath);
      final candidateIcons = [
        p.join(exeDir, 'data', 'flutter_assets', 'assets', 'brand', 'app_icon_256.png'),
        p.join(exeDir, 'data', 'flutter_assets', 'assets', 'brand', 'app_icon_1024.png'),
        p.join(exeDir, 'data', 'flutter_assets', 'assets', 'brand', 'muxis_mark.png'),
      ];
      for (final candidate in candidateIcons) {
        final f = File(candidate);
        if (await f.exists()) {
          await iconDir.create(recursive: true);
          await f.copy(p.join(iconDir.path, 'muxis.png'));
          iconValue = 'muxis';
          break;
        }
      }

      const mimes = [
        'audio/mpeg',
        'audio/mp3',
        'audio/flac',
        'audio/x-flac',
        'audio/mp4',
        'audio/x-m4a',
        'audio/m4a',
        'audio/aac',
        'audio/ogg',
        'audio/opus',
        'audio/x-opus+ogg',
        'audio/wav',
        'audio/x-wav',
        'audio/x-ms-wma',
        'audio/aiff',
        'audio/x-aiff',
        'audio/webm',
      ];

      final desktopEntry = [
        '[Desktop Entry]',
        'Type=Application',
        'Name=MUXIS',
        'Comment=High-Fidelity Music Streaming & Local Audio Player',
        'Exec="$exePath" %F',
        'Icon=$iconValue',
        'Terminal=false',
        'Categories=AudioVideo;Audio;Player;',
        'MimeType=${mimes.join(';')};',
        'StartupNotify=true',
      ].join('\n');

      final desktopFile = File(p.join(appsDir.path, 'muxis.desktop'));
      await desktopFile.writeAsString('$desktopEntry\n', flush: true);

      try {
        await Process.run('update-desktop-database', [appsDir.path]);
      } catch (_) {}

      for (final mime in mimes) {
        try {
          await Process.run('xdg-mime', ['default', 'muxis.desktop', mime]);
        } catch (_) {}
      }

      return const DefaultPlayerResult(
        ok: true,
        message:
            'MUXIS is now registered via xdg-mime as the default Linux audio player.',
      );
    } catch (e) {
      return DefaultPlayerResult(
        ok: false,
        message: 'Could not configure Linux xdg-mime associations: $e',
      );
    }
  }

  static Future<DefaultPlayerResult> _setAndroidDefaultAudioPlayer() async {
    var opened = false;
    try {
      opened =
          await _externalAudioChannel.invokeMethod<bool>(
            'openDefaultAppsSettings',
          ) ??
          false;
    } catch (_) {}

    return DefaultPlayerResult(
      ok: true,
      openedSystemSettings: opened,
      message: opened
          ? 'Opened Android Default Apps. Select MUXIS (or tap any song in Files -> Open with MUXIS -> Always).'
          : 'Tap any audio file in your Files app -> Open with -> MUXIS -> Always.',
    );
  }
}
