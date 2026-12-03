import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../providers/innertube_music_provider.dart';
import '../../providers/soundcloud_music_provider.dart';
import '../../providers/spotify_music_provider.dart';
import '../../shared/models/track.dart';
import '../audio/audio_playback_service.dart';
import '../config/app_config.dart';
import '../database/database_service.dart';
import '../storage/preferences_service.dart';

enum TrackDownloadStatus { idle, downloading, completed, failed }

class TrackDownloadItem {
  final String trackId;
  final String title;
  final TrackDownloadStatus status;
  final double? progress;
  final String? localPath;
  final String? error;

  const TrackDownloadItem({
    required this.trackId,
    required this.title,
    required this.status,
    this.progress,
    this.localPath,
    this.error,
  });
}

class TrackDownloadState {
  final Map<String, TrackDownloadItem> items;
  final Map<String, String> downloadedPaths;
  final String? downloadsDirPath;
  final String? customDirPath;
  final String? statusNotice;
  final bool noticeIsError;
  final int noticeVersion;

  const TrackDownloadState({
    this.items = const {},
    this.downloadedPaths = const {},
    this.downloadsDirPath,
    this.customDirPath,
    this.statusNotice,
    this.noticeIsError = false,
    this.noticeVersion = 0,
  });

  bool get hasCustomDirectory =>
      customDirPath != null && customDirPath!.trim().isNotEmpty;

  TrackDownloadState copyWith({
    Map<String, TrackDownloadItem>? items,
    Map<String, String>? downloadedPaths,
    String? downloadsDirPath,
    String? customDirPath,
    bool clearCustomDir = false,
    String? statusNotice,
    bool? noticeIsError,
    int? noticeVersion,
  }) {
    return TrackDownloadState(
      items: items ?? this.items,
      downloadedPaths: downloadedPaths ?? this.downloadedPaths,
      downloadsDirPath: downloadsDirPath ?? this.downloadsDirPath,
      customDirPath: clearCustomDir
          ? null
          : (customDirPath ?? this.customDirPath),
      statusNotice: statusNotice ?? this.statusNotice,
      noticeIsError: noticeIsError ?? this.noticeIsError,
      noticeVersion: noticeVersion ?? this.noticeVersion,
    );
  }

  bool isDownloading(String trackId) =>
      items[trackId]?.status == TrackDownloadStatus.downloading;

  double? progressFor(String trackId) => items[trackId]?.progress;

  bool isDownloaded(Track track) {
    final activeItem = items[track.id];
    if (activeItem?.status == TrackDownloadStatus.completed &&
        (activeItem?.localPath?.isNotEmpty ?? false)) {
      return true;
    }
    if (downloadedPaths.containsKey(track.id)) return true;
    return track.localFilePath != null && track.localFilePath!.isNotEmpty;
  }

  String? resolvedLocalPath(Track track) {
    final activePath = items[track.id]?.localPath;
    if (activePath != null && activePath.isNotEmpty) return activePath;
    final indexed = downloadedPaths[track.id];
    if (indexed != null && indexed.isNotEmpty) return indexed;
    return track.localFilePath;
  }
}

final trackDownloadProvider =
    StateNotifierProvider<TrackDownloadService, TrackDownloadState>((ref) {
      final db = ref.watch(databaseServiceProvider);
      final prefs = ref.watch(preferencesServiceProvider);
      return TrackDownloadService(ref: ref, db: db, prefs: prefs);
    });

/// Downloads tracks from connected streaming platforms (YouTube Music, Spotify,
/// SoundCloud, Audius/Public Domain) directly to local device storage.
/// Audio files stay strictly on the user's device and are never uploaded to
/// remote databases.
class TrackDownloadService extends StateNotifier<TrackDownloadState> {
  static const MethodChannel _androidStorageChannel = MethodChannel(
    'app.muxis/storage_permissions',
  );

  final Ref _ref;
  final DatabaseService _db;
  final PreferencesService _prefs;
  final Dio _dio;
  final InnerTubeMusicProvider _innerTubeProvider;
  final SpotifyMusicProvider _spotifyProvider;
  final SoundCloudMusicProvider _soundCloudProvider;

  final Map<String, Future<String?>> _inFlight = {};

  TrackDownloadService({
    required Ref ref,
    required DatabaseService db,
    required PreferencesService prefs,
    Dio? dio,
    InnerTubeMusicProvider? innerTubeProvider,
    SpotifyMusicProvider? spotifyProvider,
    SoundCloudMusicProvider? soundCloudProvider,
  }) : _ref = ref,
       _db = db,
       _prefs = prefs,
       _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 25),
               receiveTimeout: const Duration(minutes: 6),
               followRedirects: true,
               maxRedirects: 6,
             ),
           ),
       _innerTubeProvider = innerTubeProvider ?? InnerTubeMusicProvider(),
       _spotifyProvider = spotifyProvider ?? SpotifyMusicProvider(),
       _soundCloudProvider = soundCloudProvider ?? SoundCloudMusicProvider(),
       super(const TrackDownloadState()) {
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    final customDir = await _prefs.getCustomDownloadDirectory();
    if (mounted && customDir != null) {
      state = state.copyWith(customDirPath: customDir);
    }
    await refreshDownloadsIndex();
    await getDownloadsDirectoryPath();
  }

  Future<void> refreshDownloadsIndex() async {
    if (kIsWeb) return;
    final nextPaths = <String, String>{};
    for (final t in _db.getAllTracks()) {
      final path = t.localFilePath;
      if (path == null || path.isEmpty) continue;
      try {
        if (await File(path).exists()) {
          nextPaths[t.id] = path;
        }
      } catch (_) {}
    }
    if (!mounted) return;
    state = state.copyWith(downloadedPaths: nextPaths);
  }

  /// Sets a user-chosen offline download directory and validates writability.
  Future<bool> setCustomDownloadsDirectory(String dirPath) async {
    if (kIsWeb) return false;
    final cleaned = dirPath.trim();
    if (cleaned.isEmpty) return false;

    final isDirectWritable = await _isWritableDirectory(cleaned);
    // On Android 10–15 Scoped Storage, users may select a public `/storage/emulated/0/...`
    // Music or Download folder that isn't POSIX-writable but IS supported via MediaStore
    // RELATIVE_PATH alongside in-app offline storage.
    final isAndroidPublicScopedDir =
        Platform.isAndroid &&
        _androidRelativePathFromDir(cleaned) != null;

    if (!isDirectWritable && !isAndroidPublicScopedDir) {
      _emitNotice(
        'Selected folder is read-only. Please choose another folder.',
        isError: true,
      );
      return false;
    }

    await _prefs.saveCustomDownloadDirectory(cleaned);
    if (mounted) {
      state = state.copyWith(
        customDirPath: cleaned,
        downloadsDirPath: cleaned,
      );
    }
    await getDownloadsDirectoryPath(forceRefresh: true);
    _emitNotice('Download location set to: $cleaned');
    return true;
  }

  /// Restores the OS default local downloads directory.
  Future<void> resetDownloadsDirectory() async {
    await _prefs.saveCustomDownloadDirectory(null);
    if (mounted) {
      state = state.copyWith(clearCustomDir: true, downloadsDirPath: '');
    }
    final resolved = await getDownloadsDirectoryPath(forceRefresh: true);
    _emitNotice('Download location reset to default: $resolved');
  }

  String? _androidRelativePathFromDir(String? rawDir) {
    if (rawDir == null || rawDir.isEmpty) return null;
    final normalized = rawDir.replaceAll('\\', '/');
    final match = RegExp(
      r'^/storage/(?:emulated/\d+|[^/]+)/((?:Music|Download|Downloads)(?:/.*)?)$',
      caseSensitive: false,
    ).firstMatch(normalized);
    if (match == null) return null;
    var rel = match.group(1)!.replaceAll(RegExp(r'/+$'), '');
    if (rel.toLowerCase() == 'downloads' ||
        rel.toLowerCase().startsWith('downloads/')) {
      rel = 'Download${rel.substring(9)}';
    }
    return rel;
  }

  /// Resolves the physical directory where downloaded audio files are written.
  /// Returns the user's custom directory when writable, or the OS default folder.
  Future<String> getDownloadsDirectoryPath({bool forceRefresh = false}) async {
    if (kIsWeb) return 'Browser IndexedDB & Downloads';
    final customDir = state.customDirPath ?? await _prefs.getCustomDownloadDirectory();

    if (!forceRefresh) {
      final cached = state.downloadsDirPath;
      if (cached != null && cached.isNotEmpty) {
        try {
          if (await Directory(cached).exists()) return cached;
        } catch (_) {}
      }
    }

    final candidates = <String>[];
    if (customDir != null && customDir.isNotEmpty) {
      candidates.add(customDir);
    }

    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      final home = Platform.isWindows
          ? Platform.environment['USERPROFILE']
          : Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        candidates.add(p.join(home, 'Music', 'MUXIS'));
      }
      try {
        final dlDir = await getDownloadsDirectory();
        if (dlDir != null) {
          candidates.add(p.join(dlDir.path, 'MUXIS'));
        }
      } catch (_) {}
      final docsDir = await getApplicationDocumentsDirectory();
      candidates.add(p.join(docsDir.path, 'MUXIS_Music'));
    } else if (Platform.isAndroid) {
      try {
        final extDirs = await getExternalStorageDirectories(
          type: StorageDirectory.music,
        );
        if (extDirs != null && extDirs.isNotEmpty) {
          candidates.add(p.join(extDirs.first.path, 'MUXIS_Music'));
        }
      } catch (_) {}
      try {
        final extDir = await getExternalStorageDirectory();
        if (extDir != null) {
          candidates.add(p.join(extDir.path, 'MUXIS_Music'));
        }
      } catch (_) {}
      final docsDir = await getApplicationDocumentsDirectory();
      candidates.add(p.join(docsDir.path, 'MUXIS_Music'));
    } else {
      // iOS: <Documents>/MUXIS_Music is exposed in the Files app via UIFileSharingEnabled.
      final docsDir = await getApplicationDocumentsDirectory();
      candidates.add(p.join(docsDir.path, 'MUXIS_Music'));
    }

    String resolvedPath = candidates.last;
    for (final candidate in candidates) {
      if (await _isWritableDirectory(candidate)) {
        resolvedPath = candidate;
        break;
      }
    }

    if (mounted) {
      state = state.copyWith(
        downloadsDirPath: resolvedPath,
        customDirPath: customDir,
      );
    }
    return resolvedPath;
  }

  /// Display string for Settings UI (honoring Android public MediaStore destination).
  String getDisplayDestinationLabel() {
    final custom = state.customDirPath;
    if (custom != null && custom.isNotEmpty) return custom;
    if (Platform.isAndroid) return 'Music/MUXIS (Public Music & Offline Vault)';
    if (Platform.isIOS) return 'Files -> On My iPhone -> MUXIS -> MUXIS_Music';
    return state.downloadsDirPath ?? 'Device Music/MUXIS';
  }

  Future<bool> _isWritableDirectory(String dirPath) async {
    try {
      final dir = Directory(dirPath);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final probe = File(
        p.join(
          dirPath,
          '.muxis_probe_${DateTime.now().microsecondsSinceEpoch}',
        ),
      );
      await probe.writeAsString('ok', flush: true);
      if (await probe.exists()) {
        await probe.delete();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Opens the local MUXIS downloads folder in the desktop file explorer.
  Future<bool> openDownloadsFolder() async {
    if (kIsWeb) return false;
    try {
      final dirPath = await getDownloadsDirectoryPath();
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [dirPath]);
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start('open', [dirPath]);
        return true;
      }
      if (Platform.isLinux) {
        await Process.start('xdg-open', [dirPath]);
        return true;
      }
      final res = await OpenFilex.open(dirPath);
      return res.type == ResultType.done;
    } catch (_) {
      return false;
    }
  }

  /// Downloads a single track onto local device storage and attaches the
  /// resulting file path to the library & active playback queue.
  Future<String?> downloadTrack(Track track) {
    final existingFuture = _inFlight[track.id];
    if (existingFuture != null) return existingFuture;

    final future = _performDownloadTrack(track);
    _inFlight[track.id] = future;
    return future.whenComplete(() {
      _inFlight.remove(track.id);
    });
  }

  /// Downloads multiple tracks sequentially, reporting how many succeeded.
  Future<int> downloadPlaylist(
    List<Track> tracks, {
    String? collectionName,
  }) async {
    final downloadable = tracks
        .where((t) => t.source != MusicSource.radio)
        .toList();
    if (downloadable.isEmpty) {
      _emitNotice('No downloadable tracks in this list.', isError: true);
      return 0;
    }

    _emitNotice(
      'Downloading ${downloadable.length} tracks'
      '${collectionName != null && collectionName.isNotEmpty ? ' from $collectionName' : ''} to device...',
    );

    var savedCount = 0;
    for (final t in downloadable) {
      final path = await downloadTrack(t);
      if (path != null && path.isNotEmpty) {
        savedCount++;
      }
    }

    if (savedCount > 0) {
      _emitNotice(
        'Saved $savedCount/${downloadable.length} tracks locally on this device.',
      );
    } else {
      _emitNotice(
        'Could not download tracks right now. Check connection or permissions.',
        isError: true,
      );
    }
    return savedCount;
  }

  Future<String?> _performDownloadTrack(Track track) async {
    if (track.source == MusicSource.radio) {
      _emitNotice(
        'Live radio stations cannot be downloaded as local audio files.',
        isError: true,
      );
      return null;
    }

    final existingPath = state.resolvedLocalPath(track);
    if (existingPath != null && existingPath.isNotEmpty) {
      try {
        final f = File(existingPath);
        if (await f.exists() && await f.length() > 16384) {
          _updateItem(
            TrackDownloadItem(
              trackId: track.id,
              title: track.title,
              status: TrackDownloadStatus.completed,
              progress: 1.0,
              localPath: existingPath,
            ),
          );
          if (Platform.isAndroid) {
            await _exportToAndroidPublicMusic(
              sourcePath: existingPath,
              fileName: p.basename(existingPath),
              mimeType: _mimeTypeForExt(p.extension(existingPath).toLowerCase()),
              track: track,
            );
          }
          _emitNotice('Already saved offline: ${track.title}');
          return existingPath;
        }
      } catch (_) {}
    }

    _updateItem(
      TrackDownloadItem(
        trackId: track.id,
        title: track.title,
        status: TrackDownloadStatus.downloading,
        progress: null,
      ),
    );
    _emitNotice('Downloading "${track.title}" in highest quality...');

    final saveDir = await getDownloadsDirectoryPath();
    final safeBase = _sanitizeFileBase(
      '${track.artist.isNotEmpty && track.artist != 'Unknown Artist' ? '${track.artist} - ' : ''}${track.title}',
      fallbackId: track.id,
    );
    final tempPath = p.join(
      saveDir,
      '.${safeBase}_${DateTime.now().millisecondsSinceEpoch}.part',
    );

    try {
      final candidates = await _buildDownloadCandidates(track);
      if (candidates.isEmpty) {
        throw Exception('No downloadable audio stream could be resolved.');
      }

      String? detectedExt;
      String? lastError;

      for (final candidate in candidates) {
        await _safeDeleteFile(tempPath);
        try {
          final ext = await _fetchCandidateToTempFile(
            trackId: track.id,
            title: track.title,
            candidate: candidate,
            tempPath: tempPath,
          );
          if (ext != null) {
            detectedExt = ext;
            break;
          }
        } catch (e) {
          lastError = e.toString();
        }
      }

      if (detectedExt == null) {
        throw Exception(
          lastError ?? 'Download stream rejected or returned incomplete audio.',
        );
      }

      final finalPath = await _uniqueFilePath(saveDir, safeBase, detectedExt);
      final tempFile = File(tempPath);
      final File savedFile;
      try {
        savedFile = await tempFile.rename(finalPath);
      } on FileSystemException {
        savedFile = await tempFile.copy(finalPath);
        await _safeDeleteFile(tempPath);
      }

      String? androidPublicRef;
      if (Platform.isAndroid) {
        androidPublicRef = await _exportToAndroidPublicMusic(
          sourcePath: savedFile.path,
          fileName: p.basename(savedFile.path),
          mimeType: _mimeTypeForExt(detectedExt),
          track: track,
        );
      }

      final formatLabel = _audioFormatLabelForExt(detectedExt);
      final updatedTrack = track.copyWith(
        localFilePath: savedFile.path,
        audioFormat: formatLabel,
        isFavorite: track.isFavorite || _db.isFavorite(track.id),
      );
      await _db.saveTracks([updatedTrack]);
      _ref
          .read(playbackServiceProvider.notifier)
          .attachLocalFilePath(
            track.id,
            savedFile.path,
            audioFormat: formatLabel,
          );

      final nextDownloaded = Map<String, String>.from(state.downloadedPaths);
      nextDownloaded[track.id] = savedFile.path;
      state = state.copyWith(downloadedPaths: nextDownloaded);

      _updateItem(
        TrackDownloadItem(
          trackId: track.id,
          title: track.title,
          status: TrackDownloadStatus.completed,
          progress: 1.0,
          localPath: savedFile.path,
        ),
      );

      final customRel = _androidRelativePathFromDir(state.customDirPath);
      final locationLabel = Platform.isAndroid
          ? (androidPublicRef != null
                ? (customRel ?? 'Music/MUXIS')
                : 'Offline Library')
          : (Platform.isIOS ? 'Files -> MUXIS -> MUXIS_Music' : saveDir);
      _emitNotice('Saved "${track.title}" to $locationLabel');
      return savedFile.path;
    } catch (e) {
      await _safeDeleteFile(tempPath);
      _updateItem(
        TrackDownloadItem(
          trackId: track.id,
          title: track.title,
          status: TrackDownloadStatus.failed,
          error: e.toString(),
        ),
      );
      _emitNotice('Failed to download "${track.title}".', isError: true);
      return null;
    }
  }

  Future<List<_DownloadCandidate>> _buildDownloadCandidates(Track track) async {
    final candidates = <_DownloadCandidate>[];
    final seenUrls = <String>{};

    void addCandidate(String? rawUrl, String label) {
      if (rawUrl == null || rawUrl.trim().isEmpty) return;
      final url = rawUrl.trim();
      final lower = url.toLowerCase();
      if (!url.startsWith('http://') && !url.startsWith('https://')) return;
      if (lower.contains('manifest.googlevideo.com')) return;
      if (lower.contains('.m3u8') && track.source != MusicSource.soundcloud) {
        return;
      }
      if (seenUrls.add(url)) {
        candidates.add(
          _DownloadCandidate(
            url: url,
            label: label,
            headers: _headersForDownloadUrl(url),
            isHls: lower.contains('.m3u8'),
          ),
        );
      }
    }

    try {
      if (track.source == MusicSource.youtube) {
        addCandidate(
          await _innerTubeProvider.resolveAudioStreamUrl(
            track,
            forDownload: true,
          ),
          'innertube-hq',
        );
      } else if (track.source == MusicSource.spotify) {
        addCandidate(
          await _spotifyProvider.resolveAudioStreamUrl(
            track,
            forDownload: true,
          ),
          'spotify-hq',
        );
      } else if (track.source == MusicSource.soundcloud) {
        addCandidate(
          await _soundCloudProvider.resolveAudioStreamUrl(
            track,
            forDownload: true,
          ),
          'soundcloud-hq',
        );
      }
    } catch (_) {}

    if (track.streamUrl != null && track.streamUrl!.isNotEmpty) {
      addCandidate(track.streamUrl, 'track-stream');
    }

    final workerUrl = _buildWorkerDownloadUrl(track);
    if (seenUrls.add(workerUrl)) {
      candidates.add(
        _DownloadCandidate(
          url: workerUrl,
          label: 'worker-hq-relay',
          headers: const {'Accept': '*/*'},
          isHls: false,
        ),
      );
    }

    return candidates;
  }

  String _buildWorkerDownloadUrl(Track track) {
    final base = '${AppConfig.cloudflareWorkerUrl}/api/stream/download';
    final params = <String, String>{
      'id': track.id,
      'source': track.source.name,
      'title': track.title,
      'artist': track.artist,
    };
    final rawStream = track.streamUrl?.trim();
    if (rawStream != null &&
        (rawStream.startsWith('https://') || rawStream.startsWith('http://')) &&
        !rawStream.toLowerCase().contains('googlevideo.com') &&
        !rawStream.toLowerCase().contains('.m3u8')) {
      params['url'] = rawStream;
    }
    return Uri.parse(base).replace(queryParameters: params).toString();
  }

  Map<String, String> _headersForDownloadUrl(String url) {
    final lower = url.toLowerCase();
    if (lower.contains('googlevideo.com')) {
      if (lower.contains('c=ios')) {
        return const {
          'User-Agent':
              'com.google.ios.youtube/20.11.6 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X; en_US)',
          'Accept': '*/*',
        };
      }
      if (lower.contains('c=android_vr')) {
        return const {
          'User-Agent':
              'com.google.android.apps.youtube.vr.oculus/1.57.29 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
          'Accept': '*/*',
        };
      }
      return const {
        'User-Agent':
            'com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip',
        'Accept': '*/*',
      };
    }
    if (lower.contains('sndcdn.com') || lower.contains('soundcloud')) {
      return const {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
        'Accept': '*/*',
      };
    }
    return const {'Accept': '*/*'};
  }

  Future<String?> _fetchCandidateToTempFile({
    required String trackId,
    required String title,
    required _DownloadCandidate candidate,
    required String tempPath,
  }) async {
    if (candidate.isHls) {
      return await _fetchHlsToTempFile(
        trackId: trackId,
        title: title,
        candidate: candidate,
        tempPath: tempPath,
      );
    }

    final response = await _dio.download(
      candidate.url,
      tempPath,
      options: Options(
        headers: candidate.headers,
        validateStatus: (status) =>
            status != null && status >= 200 && status < 300,
      ),
      onReceiveProgress: (received, total) {
        if (!mounted) return;
        final pct = (total > 0) ? (received / total).clamp(0.0, 1.0) : null;
        _updateItem(
          TrackDownloadItem(
            trackId: trackId,
            title: title,
            status: TrackDownloadStatus.downloading,
            progress: pct,
          ),
        );
      },
    );

    return await _validateAndInferTempFile(
      tempPath,
      disposition: response.headers.value('content-disposition'),
      contentType: response.headers.value('content-type'),
    );
  }

  Future<String?> _fetchHlsToTempFile({
    required String trackId,
    required String title,
    required _DownloadCandidate candidate,
    required String tempPath,
  }) async {
    final manifestRes = await _dio.get<String>(
      candidate.url,
      options: Options(
        headers: candidate.headers,
        responseType: ResponseType.plain,
        receiveTimeout: const Duration(seconds: 15),
        validateStatus: (s) => s != null && s >= 200 && s < 300,
      ),
    );
    final manifest = manifestRes.data ?? '';
    if (!manifest.contains('#EXTM3U')) return null;

    final baseUri = Uri.parse(candidate.url);
    final segments = <String>[];
    final mapMatch = RegExp(
      r'#EXT-X-MAP:URI="([^"]+)"',
      caseSensitive: false,
    ).firstMatch(manifest);
    if (mapMatch != null && mapMatch.group(1) != null) {
      segments.add(baseUri.resolve(mapMatch.group(1)!).toString());
    }
    for (final rawLine in manifest.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      segments.add(baseUri.resolve(line).toString());
    }
    if (segments.isEmpty) return null;

    final outFile = File(tempPath);
    final sink = outFile.openWrite();
    try {
      for (int i = 0; i < segments.length; i++) {
        final segRes = await _dio.get<List<int>>(
          segments[i],
          options: Options(
            headers: candidate.headers,
            responseType: ResponseType.bytes,
            receiveTimeout: const Duration(seconds: 25),
            validateStatus: (s) => s != null && s >= 200 && s < 300,
          ),
        );
        final bytes = segRes.data;
        if (bytes == null || bytes.isEmpty) {
          throw Exception('Empty HLS segment $i');
        }
        sink.add(bytes);
        if (mounted) {
          _updateItem(
            TrackDownloadItem(
              trackId: trackId,
              title: title,
              status: TrackDownloadStatus.downloading,
              progress: ((i + 1) / segments.length).clamp(0.0, 1.0),
            ),
          );
        }
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    return await _validateAndInferTempFile(
      tempPath,
      contentType: mapMatch != null ? 'audio/mp4' : 'audio/mpeg',
    );
  }

  Future<String?> _validateAndInferTempFile(
    String tempPath, {
    String? disposition,
    String? contentType,
  }) async {
    final file = File(tempPath);
    if (!await file.exists()) return null;
    final length = await file.length();
    if (length < 16384) return null;

    final headerBytes = await _readHeaderBytes(file, 64);
    if (_looksLikeTextOrPlaylist(headerBytes)) return null;

    final extFromMagic = _detectExtensionFromMagic(headerBytes);
    if (extFromMagic != null) return extFromMagic;

    final extFromDisp = _extFromContentDisposition(disposition);
    if (extFromDisp != null) return extFromDisp;

    return _extFromContentType(contentType);
  }

  Future<List<int>> _readHeaderBytes(File file, int count) async {
    final raf = await file.open();
    try {
      return await raf.read(count);
    } finally {
      await raf.close();
    }
  }

  bool _looksLikeTextOrPlaylist(List<int> bytes) {
    if (bytes.isEmpty) return true;
    final head = String.fromCharCodes(bytes).trimLeft().toLowerCase();
    return head.startsWith('<!doc') ||
        head.startsWith('<html') ||
        head.startsWith('<?xml') ||
        head.startsWith('#extm3u') ||
        head.startsWith('{');
  }

  String? _detectExtensionFromMagic(List<int> b) {
    if (b.length >= 3 && b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33) {
      return '.mp3';
    }
    if (b.length >= 2 && b[0] == 0xFF && (b[1] & 0xE0) == 0xE0) {
      return (b[1] & 0x06) == 0 ? '.aac' : '.mp3';
    }
    if (b.length >= 4 &&
        b[0] == 0x66 &&
        b[1] == 0x4C &&
        b[2] == 0x61 &&
        b[3] == 0x43) {
      return '.flac';
    }
    if (b.length >= 4 &&
        b[0] == 0x4F &&
        b[1] == 0x67 &&
        b[2] == 0x67 &&
        b[3] == 0x53) {
      final headerStr = String.fromCharCodes(b);
      return headerStr.contains('OpusHead') ? '.opus' : '.ogg';
    }
    if (b.length >= 12 &&
        b[0] == 0x52 &&
        b[1] == 0x49 &&
        b[2] == 0x46 &&
        b[3] == 0x46 &&
        b[8] == 0x57 &&
        b[9] == 0x41 &&
        b[10] == 0x56 &&
        b[11] == 0x45) {
      return '.wav';
    }
    if (b.length >= 8 &&
        b[4] == 0x66 &&
        b[5] == 0x74 &&
        b[6] == 0x79 &&
        b[7] == 0x70) {
      return '.m4a';
    }
    return null;
  }

  String? _extFromContentDisposition(String? header) {
    if (header == null || header.isEmpty) return null;
    final match = RegExp(
      r'filename\*?=(?:UTF-8' "''" r')?"?([^";\r\n]+)"?',
      caseSensitive: false,
    ).firstMatch(header);
    if (match == null) return null;
    final rawExt = p.extension(match.group(1)!.trim()).toLowerCase();
    switch (rawExt) {
      case '.mp3':
      case '.m4a':
      case '.flac':
      case '.wav':
      case '.ogg':
      case '.opus':
      case '.aac':
        return rawExt;
      case '.mp4':
        return '.m4a';
      default:
        return null;
    }
  }

  String _extFromContentType(String? contentType) {
    final ct = (contentType ?? '').toLowerCase();
    if (ct.contains('audio/mpeg') || ct.contains('audio/mp3')) return '.mp3';
    if (ct.contains('audio/flac') || ct.contains('audio/x-flac')) return '.flac';
    if (ct.contains('audio/opus')) return '.opus';
    if (ct.contains('audio/ogg') || ct.contains('application/ogg')) {
      return '.ogg';
    }
    if (ct.contains('audio/wav') || ct.contains('audio/x-wav')) return '.wav';
    if (ct.contains('audio/aac')) return '.aac';
    return '.m4a';
  }

  String _mimeTypeForExt(String ext) {
    switch (ext) {
      case '.mp3':
        return 'audio/mpeg';
      case '.flac':
        return 'audio/flac';
      case '.wav':
        return 'audio/wav';
      case '.ogg':
        return 'audio/ogg';
      case '.opus':
        return 'audio/opus';
      case '.aac':
        return 'audio/aac';
      default:
        return 'audio/mp4';
    }
  }

  String _audioFormatLabelForExt(String ext) {
    switch (ext) {
      case '.flac':
        return 'Offline FLAC';
      case '.mp3':
        return 'Offline MP3';
      case '.opus':
        return 'Offline Opus';
      case '.ogg':
        return 'Offline OGG';
      case '.wav':
        return 'Offline WAV';
      default:
        return 'Offline HQ M4A';
    }
  }

  String _sanitizeFileBase(String raw, {required String fallbackId}) {
    var clean = raw
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    clean = clean.replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
    if (clean.length > 100) {
      clean = clean.substring(0, 100).trim();
    }
    if (clean.isEmpty) {
      final safeId = fallbackId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
      clean = safeId.isNotEmpty ? 'Muxis_$safeId' : 'Muxis_Track';
    }
    return clean;
  }

  Future<String> _uniqueFilePath(String dir, String base, String ext) async {
    var candidate = p.join(dir, '$base$ext');
    var idx = 1;
    while (await File(candidate).exists()) {
      candidate = p.join(dir, '$base ($idx)$ext');
      idx++;
    }
    return candidate;
  }

  Future<String?> _exportToAndroidPublicMusic({
    required String sourcePath,
    required String fileName,
    required String mimeType,
    required Track track,
  }) async {
    try {
      final customRel = _androidRelativePathFromDir(state.customDirPath);
      final res = await _androidStorageChannel.invokeMethod<String>(
        'saveAudioFileToPublicMusic',
        {
          'srcPath': sourcePath,
          'sourcePath': sourcePath,
          'fileName': fileName,
          'mimeType': mimeType,
          'title': track.title,
          'artist': track.artist,
          'album': track.album,
          if (customRel != null && customRel.isNotEmpty)
            'relativeSubdir': customRel,
        },
      );
      return res;
    } catch (_) {
      return null;
    }
  }

  Future<void> _safeDeleteFile(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }

  void _updateItem(TrackDownloadItem item) {
    if (!mounted) return;
    final nextItems = Map<String, TrackDownloadItem>.from(state.items);
    nextItems[item.trackId] = item;
    state = state.copyWith(items: nextItems);
  }

  void _emitNotice(String message, {bool isError = false}) {
    if (!mounted) return;
    state = state.copyWith(
      statusNotice: message,
      noticeIsError: isError,
      noticeVersion: state.noticeVersion + 1,
    );
  }
}

class _DownloadCandidate {
  final String url;
  final String label;
  final Map<String, String> headers;
  final bool isHls;

  const _DownloadCandidate({
    required this.url,
    required this.label,
    required this.headers,
    this.isHls = false,
  });
}
