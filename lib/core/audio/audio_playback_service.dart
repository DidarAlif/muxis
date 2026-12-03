import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../../providers/innertube_music_provider.dart';
import '../../providers/soundcloud_music_provider.dart';
import '../../providers/spotify_music_provider.dart';
import '../../shared/models/track.dart';
import '../../shared/utils/storage_scanner_utils.dart';
import '../database/database_service.dart';
import '../storage/preferences_service.dart';
import 'dsp/equalizer_node.dart';
import 'dsp/vocal_remover.dart';
import 'muxis_audio_handler.dart';
import 'playback_state.dart';

final playbackServiceProvider =
    StateNotifierProvider<AudioPlaybackService, PlaybackState>((ref) {
      final db = ref.watch(databaseServiceProvider);
      final service = AudioPlaybackService(databaseService: db);

      // Dynamically wire equalizer and studio listeners to the audio engine
      ref.listen<EqualizerState>(equalizerProvider, (previous, next) {
        service.updateEqualizer(next);
      });
      ref.listen<AudioStudioState>(audioStudioProvider, (previous, next) {
        service.updateAudioStudio(next);
      });

      // Apply initial DSP states
      service.updateEqualizer(ref.read(equalizerProvider));
      service.updateAudioStudio(ref.read(audioStudioProvider));

      return service;
    });

class AudioPlaybackService extends StateNotifier<PlaybackState> {
  final AudioPlayer _player;
  final InnerTubeMusicProvider _innerTubeProvider;
  final SpotifyMusicProvider _spotifyProvider;
  final SoundCloudMusicProvider _soundCloudProvider;
  final DatabaseService? _databaseService;
  final MuxisAudioHandler? _audioHandler;

  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<Duration>? _bufferedPositionSub;

  double _lastUnmutedVolume = 1.0;
  bool _isDisposed = false;
  int _playRequestId = 0;
  bool _hasLoadedSource = false;
  DateTime _lastPositionEmit = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastHandlerPositionSync = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastBufferEmit = DateTime.fromMillisecondsSinceEpoch(0);
  String? _lastPrefetchedTrackId;

  EqualizerState _currentEq = EqualizerState.initial();
  AudioStudioState _currentStudio = const AudioStudioState();
  bool _isBoostedLossless = false;
  DateTime? _loadingStartedAt;
  bool _pausedDuringLoad = false;

  AudioPlaybackService({
    AudioPlayer? player,
    InnerTubeMusicProvider? innerTubeProvider,
    SpotifyMusicProvider? spotifyProvider,
    SoundCloudMusicProvider? soundCloudProvider,
    DatabaseService? databaseService,
    MuxisAudioHandler? audioHandler,
  }) : _player = player ?? AudioPlayer(),
       _innerTubeProvider = innerTubeProvider ?? InnerTubeMusicProvider(),
       _spotifyProvider = spotifyProvider ?? SpotifyMusicProvider(),
       _soundCloudProvider = soundCloudProvider ?? SoundCloudMusicProvider(),
       _databaseService = databaseService,
       _audioHandler = audioHandler ?? MuxisAudioHandler.instance,
       super(const PlaybackState()) {
    _bindAudioHandler();
    _initAudioListeners();
    unawaited(refreshAudioQualityPreference());
    if (_databaseService != null) {
      final saved = _databaseService!.getQueueSeedTracks();
      if (saved.isNotEmpty) {
        loadInitialTracks(saved);
      }
    }
  }

  void _bindAudioHandler() {
    final handler = _audioHandler;
    if (handler == null) return;
    handler.onPlayCallback = play;
    handler.onPauseCallback = pause;
    handler.onStopCallback = stop;
    handler.onNextCallback = playNext;
    handler.onPreviousCallback = playPrevious;
    handler.onSeekCallback = seek;
  }

  void _syncHandlerState({bool forceActive = false}) {
    final handler = _audioHandler;
    if (handler == null) return;
    handler.syncPlaybackState(
      playing: _player.playing,
      processingState: _player.processingState,
      position: state.position,
      bufferedPosition: state.bufferedPosition,
      speed: _currentStudio.playbackSpeed,
      forceActive: forceActive,
    );
  }

  void updateEqualizer(EqualizerState eq) {
    _currentEq = eq;
    _applyAcousticVolumeAndDsp();
  }

  void updateAudioStudio(AudioStudioState studio) {
    _currentStudio = studio;
    try {
      _player.setSpeed(studio.playbackSpeed);
      final pitchFactor = pow(
        2.0,
        studio.pitchShiftSemitones / 12.0,
      ).toDouble();
      _player.setPitch(pitchFactor);
    } catch (_) {}
  }

  Future<void> refreshAudioQualityPreference() async {
    try {
      final quality = await PreferencesService().getAudioQuality();
      final boosted = quality.contains('Boosted Lossless');
      if (boosted != _isBoostedLossless) {
        _isBoostedLossless = boosted;
        _applyAcousticVolumeAndDsp();
      }
    } catch (_) {}
  }

  void _applyAcousticVolumeAndDsp() {
    try {
      final baseVolume = state.isMuted ? 0.0 : state.volume;
      final acousticMultiplier = _currentEq.computeAcousticGainMultiplier();
      final losslessBoost = _isBoostedLossless ? 1.18 : 1.0;
      final effectiveVolume = (baseVolume * acousticMultiplier * losslessBoost)
          .clamp(0.0, 1.0);
      _player.setVolume(effectiveVolume);
    } catch (_) {}
  }

  void _initAudioListeners() {
    _playerStateSub = _player.playerStateStream.listen(
      (playerState) {
        if (_isDisposed) return;

        final isPlaying = playerState.playing;
        final procState = playerState.processingState;

        // Ignore late stop/teardown/loading events once a failed load has transitioned
        // into error, so the Play button doesn't revert back to spinning forever.
        if (!_hasLoadedSource &&
            state.status == PlaybackStatus.error &&
            !isPlaying &&
            procState != ProcessingState.ready) {
          return;
        }

        PlaybackStatus status;
        switch (procState) {
          case ProcessingState.idle:
            status = PlaybackStatus.idle;
            break;
          case ProcessingState.loading:
          case ProcessingState.buffering:
            status = PlaybackStatus.loading;
            break;
          case ProcessingState.ready:
            status = isPlaying ? PlaybackStatus.playing : PlaybackStatus.paused;
            break;
          case ProcessingState.completed:
            status = PlaybackStatus.completed;
            _handleTrackCompleted();
            return;
        }

        state = state.copyWith(status: status);
        _syncHandlerState(forceActive: status == PlaybackStatus.loading);
      },
      onError: (Object err) {
        if (!_isDisposed) {
          _hasLoadedSource = false;
          final failingTrack = state.currentTrack;
          if (failingTrack != null) {
            InnerTubeMusicProvider.invalidateCachedTrack(failingTrack.id);
            SoundCloudMusicProvider.invalidateCachedTrack(failingTrack.id);
          }
          state = state.copyWith(
            status: PlaybackStatus.error,
            errorMessage: 'Audio Engine Error: $err',
          );
          _audioHandler?.syncPlaybackState(
            playing: false,
            processingState: ProcessingState.idle,
            position: Duration.zero,
            bufferedPosition: Duration.zero,
          );
        }
      },
    );

    _positionSub = _player.positionStream.listen((pos) {
      if (_isDisposed) return;
      final now = DateTime.now();
      final jumped = (pos - state.position).abs() > const Duration(seconds: 2);
      if (jumped ||
          pos == Duration.zero ||
          now.difference(_lastPositionEmit).inMilliseconds >= 220) {
        _lastPositionEmit = now;
        state = state.copyWith(position: pos);
        if (jumped ||
            pos == Duration.zero ||
            now.difference(_lastHandlerPositionSync).inMilliseconds >= 2000) {
          _lastHandlerPositionSync = now;
          _syncHandlerState();
        }
      }
    });

    _durationSub = _player.durationStream.listen((dur) {
      if (!_isDisposed && dur != null) {
        state = state.copyWith(duration: dur);
        _audioHandler?.updateDuration(dur);
      }
    });

    _bufferedPositionSub = _player.bufferedPositionStream.listen((buf) {
      if (_isDisposed) return;
      final now = DateTime.now();
      if (now.difference(_lastBufferEmit).inMilliseconds >= 350) {
        _lastBufferEmit = now;
        state = state.copyWith(bufferedPosition: buf);
      }
    });
  }

  void _handleTrackCompleted() {
    if (state.repeatMode == RepeatMode.one) {
      seek(Duration.zero);
      play();
    } else {
      playNext();
    }
  }

  void loadInitialTracks(List<Track> tracks) {
    if (tracks.isEmpty) return;
    _hasLoadedSource = false;
    state = state.copyWith(
      queue: tracks,
      currentIndex: 0,
      currentTrack: tracks[0],
      duration: tracks[0].duration,
      status: PlaybackStatus.idle,
    );
    _audioHandler?.syncQueue(tracks);
    _audioHandler?.updateNowPlaying(tracks[0]);
    _syncHandlerState();
  }

  void seedIdleQueueIfEmpty(List<Track> tracks) {
    if (tracks.isEmpty) return;
    if (state.currentTrack != null || state.queue.isNotEmpty) return;
    loadInitialTracks(tracks);
  }

  /// Plays the item at [index] in the current playback queue without ambiguity.
  Future<void> playQueueIndex(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    await playTrack(
      state.queue[index],
      newQueue: state.queue,
      queueIndex: index,
    );
  }

  Future<void> playTrack(
    Track track, {
    List<Track>? newQueue,
    int? queueIndex,
  }) async {
    final requestId = ++_playRequestId;
    final queue =
        newQueue ??
        (state.queue.contains(track) ? state.queue : [...state.queue, track]);
    final index =
        (queueIndex != null && queueIndex >= 0 && queueIndex < queue.length)
        ? queueIndex
        : queue.indexOf(track);

    _hasLoadedSource = false;
    _pausedDuringLoad = false;
    _loadingStartedAt = DateTime.now();
    state = state.copyWith(
      currentTrack: track,
      queue: queue,
      currentIndex: index >= 0 ? index : 0,
      status: PlaybackStatus.loading,
      position: Duration.zero,
      duration: track.duration,
      bufferedPosition: Duration.zero,
      clearError: true,
    );
    _audioHandler?.activateAudioFocus();
    _audioHandler?.syncQueue(queue);
    _audioHandler?.updateNowPlaying(track);
    _audioHandler?.syncPlaybackState(
      playing: true,
      processingState: ProcessingState.loading,
      position: Duration.zero,
      bufferedPosition: Duration.zero,
      speed: _currentStudio.playbackSpeed,
      forceActive: true,
    );

    try {
      // 1. Resolve Audio Source
      String? playUri;

      if (track.localFilePath != null && track.localFilePath!.isNotEmpty) {
        // Local music playback (rebind iOS container Documents UUID after app update)
        var resolvedPath = track.localFilePath!;
        var localFile = File(resolvedPath);
        if (!await localFile.exists() && !kIsWeb && Platform.isIOS) {
          try {
            final docsDir = await getApplicationDocumentsDirectory();
            resolvedPath = StorageScannerHelper.resolveSandboxRelativeMusicPath(
              resolvedPath,
              currentDocumentsDir: docsDir.path,
            );
            localFile = File(resolvedPath);
          } catch (_) {}
        }
        if (await localFile.exists()) {
          if (!kIsWeb && Platform.isWindows && resolvedPath.contains('+')) {
            final safeUri = Uri.file(
              resolvedPath,
            ).toString().replaceAll('+', '%2B');
            await _player.setAudioSource(AudioSource.uri(Uri.parse(safeUri)));
          } else {
            await _player.setFilePath(resolvedPath);
          }
          if (_isDisposed || requestId != _playRequestId) return;
          _hasLoadedSource = true;
          await _player.play();
          _databaseService?.recordPlayedTrack(track);
          return;
        }
        if (track.source == MusicSource.local) {
          throw FileSystemException('Local audio file not found', resolvedPath);
        }
      }

      final useDirectStreamUrl =
          track.streamUrl != null &&
          track.streamUrl!.isNotEmpty &&
          (track.source == MusicSource.radio ||
              track.source == MusicSource.publicDomain ||
              (!track.streamUrl!.contains('googlevideo.com') &&
                  !track.streamUrl!.contains('sndcdn.com')));
      if (useDirectStreamUrl) {
        playUri = track.streamUrl;
      } else if (track.source == MusicSource.youtube) {
        playUri = await _innerTubeProvider.resolveAudioStreamUrl(track);
      } else if (track.source == MusicSource.spotify) {
        playUri = await _spotifyProvider.resolveAudioStreamUrl(track);
      } else if (track.source == MusicSource.soundcloud) {
        playUri = await _soundCloudProvider.resolveAudioStreamUrl(track);
      } else if (track.source == MusicSource.radio) {
        playUri = track.streamUrl;
      } else {
        playUri = await _innerTubeProvider.resolveAudioStreamUrl(track);
      }

      if (playUri != null && playUri.isNotEmpty) {
        _prefetchNextInQueue();
      }

      if (_isDisposed || requestId != _playRequestId) return;

      if ((playUri == null || playUri.isEmpty) &&
          track.source != MusicSource.spotify &&
          track.source != MusicSource.radio) {
        // Clean noisy parenthetical tags and retry with scored InnerTube songs search
        final cleanedTitle = track.title
            .replaceAll(
              RegExp(
                r'\s*[\(\[].*?(feat\.|ft\.|remaster|deluxe|version|live|edit|mix|radio).*?[\)\]]',
                caseSensitive: false,
              ),
              '',
            )
            .trim();
        final effectiveTitle = cleanedTitle.isNotEmpty
            ? cleanedTitle
            : track.title;
        final cleanQuery = '${track.artist} $effectiveTitle'.trim();
        var fallbackTracks = await _innerTubeProvider.search(
          cleanQuery,
          songsOnly: true,
        );
        if (fallbackTracks.isEmpty) {
          fallbackTracks = await _innerTubeProvider.search(cleanQuery);
        }
        if (_isDisposed || requestId != _playRequestId) return;

        final ranked = List<Track>.from(fallbackTracks)
          ..sort(
            (a, b) =>
                SpotifyMusicProvider.scoreMatch(
                  b,
                  effectiveTitle,
                  track.artist,
                ).compareTo(
                  SpotifyMusicProvider.scoreMatch(
                    a,
                    effectiveTitle,
                    track.artist,
                  ),
                ),
          );
        for (final candidate in ranked.take(2)) {
          if (SpotifyMusicProvider.scoreMatch(
                candidate,
                effectiveTitle,
                track.artist,
              ) <
              15) {
            continue;
          }
          playUri = await _innerTubeProvider.resolveAudioStreamUrl(candidate);
          if (_isDisposed || requestId != _playRequestId) return;
          if (playUri != null && playUri.isNotEmpty) break;
        }
      }

      if (_isDisposed || requestId != _playRequestId) return;

      final isRadio = track.source == MusicSource.radio;
      if (playUri != null && playUri.isNotEmpty) {
        try {
          await _openAndPlayUri(playUri, requestId, isLiveRadio: isRadio);
        } catch (firstErr) {
          if (_isDisposed || requestId != _playRequestId) return;
          if (!track.isLocal &&
              track.source != MusicSource.radio &&
              track.source != MusicSource.publicDomain) {
            InnerTubeMusicProvider.invalidateCachedTrack(track.id);
            SoundCloudMusicProvider.invalidateCachedTrack(track.id);
            String? fallbackUri;
            if (track.source == MusicSource.youtube) {
              fallbackUri = await _innerTubeProvider.resolveAudioStreamUrl(
                track,
                forceProgressive: true,
              );
            } else {
              final cleanQ = '${track.artist} ${track.title}'.trim();
              final matches = await _innerTubeProvider.search(
                cleanQ,
                songsOnly: true,
              );
              if (matches.isNotEmpty) {
                fallbackUri = await _innerTubeProvider.resolveAudioStreamUrl(
                  matches.first,
                  forceProgressive: true,
                );
              }
            }
            if (_isDisposed || requestId != _playRequestId) return;
            if (fallbackUri != null &&
                fallbackUri.isNotEmpty &&
                fallbackUri != playUri) {
              await _openAndPlayUri(
                fallbackUri,
                requestId,
                isLiveRadio: isRadio,
              );
            } else {
              rethrow;
            }
          } else {
            rethrow;
          }
        }
        if (_isDisposed || requestId != _playRequestId) return;
        _databaseService?.recordPlayedTrack(track);
        unawaited(refreshAudioQualityPreference());
      } else {
        state = state.copyWith(
          status: PlaybackStatus.error,
          errorMessage: 'Unable to resolve ad-free stream for: ${track.title}',
        );
        _audioHandler?.syncPlaybackState(
          playing: false,
          processingState: ProcessingState.idle,
          position: Duration.zero,
          bufferedPosition: Duration.zero,
        );
      }
    } catch (e) {
      if (!_isDisposed && requestId == _playRequestId) {
        _hasLoadedSource = false;
        state = state.copyWith(
          status: PlaybackStatus.error,
          errorMessage: 'Playback error: $e',
        );
        unawaited(_player.stop().catchError((_) {}));
        _audioHandler?.syncPlaybackState(
          playing: false,
          processingState: ProcessingState.idle,
          position: Duration.zero,
          bufferedPosition: Duration.zero,
        );
      }
    }
  }

  Future<void> _openAndPlayUri(
    String uri,
    int requestId, {
    bool isLiveRadio = false,
  }) async {
    try {
      await _player.stop();
    } catch (_) {}
    if (_isDisposed || requestId != _playRequestId) return;
    // just_audio_windows's UrlDecode turns raw '+' into ' '; preserve literal '+'
    // on Windows desktop by escaping it to '%2B' before passing to MediaSource.
    final effectiveUri =
        (!kIsWeb && Platform.isWindows && uri.contains('+'))
        ? uri.replaceAll('+', '%2B')
        : uri;
    await _player
        .setAudioSource(AudioSource.uri(Uri.parse(effectiveUri)))
        .timeout(const Duration(seconds: 10));
    if (_isDisposed || requestId != _playRequestId) return;
    _hasLoadedSource = true;
    await _player.play();
    await _awaitPlaybackStart(
      requestId,
      initialTimeout: Duration(seconds: isLiveRadio ? 9 : 6),
      extendedTimeout: Duration(seconds: isLiveRadio ? 15 : 12),
    );
  }

  Future<void> _awaitPlaybackStart(
    int requestId, {
    required Duration initialTimeout,
    required Duration extendedTimeout,
  }) async {
    if (_isDisposed || requestId != _playRequestId || _pausedDuringLoad) {
      return;
    }
    if ((_player.playing && _player.processingState == ProcessingState.ready) ||
        _player.position > Duration.zero) {
      return;
    }

    final completer = Completer<void>();
    late final StreamSubscription<PlayerState> stateSub;
    late final StreamSubscription<Duration> posSub;
    Timer? timer;

    void finishSuccess() {
      if (!completer.isCompleted) completer.complete();
    }

    void finishError(Object err) {
      if (!completer.isCompleted) completer.completeError(err);
    }

    void checkState(PlayerState ps) {
      if (_isDisposed || requestId != _playRequestId || _pausedDuringLoad) {
        finishSuccess();
        return;
      }
      if (ps.playing && ps.processingState == ProcessingState.ready) {
        finishSuccess();
      }
    }

    timer = Timer(initialTimeout, () {
      if (completer.isCompleted) return;
      if (_isDisposed || requestId != _playRequestId || _pausedDuringLoad) {
        finishSuccess();
        return;
      }
      final hasOpenedMetadata =
          (_player.duration != null && _player.duration! > Duration.zero) ||
          _player.bufferedPosition > Duration.zero;
      if (hasOpenedMetadata && extendedTimeout > initialTimeout) {
        timer = Timer(extendedTimeout - initialTimeout, () {
          finishError(
            TimeoutException(
              'Stream buffering timed out after ${extendedTimeout.inSeconds}s',
            ),
          );
        });
      } else {
        finishError(
          TimeoutException(
            'Stream failed to open within ${initialTimeout.inSeconds}s',
          ),
        );
      }
    });

    stateSub = _player.playerStateStream.listen(
      checkState,
      onError: (Object err) => finishError(err),
    );
    posSub = _player.positionStream.listen((pos) {
      if (_isDisposed || requestId != _playRequestId || _pausedDuringLoad) {
        finishSuccess();
        return;
      }
      if (pos > Duration.zero) {
        finishSuccess();
      }
    });

    try {
      await completer.future;
    } finally {
      timer?.cancel();
      await stateSub.cancel();
      await posSub.cancel();
    }
  }

  void togglePlay() {
    if (state.isPlaying) {
      pause();
    } else {
      play();
    }
  }

  void play() {
    _pausedDuringLoad = false;
    if (state.status == PlaybackStatus.loading &&
        state.currentTrack != null &&
        !_hasLoadedSource &&
        _loadingStartedAt != null &&
        DateTime.now().difference(_loadingStartedAt!).inSeconds < 12) {
      return;
    }
    if (!_hasLoadedSource && state.currentTrack != null) {
      if (state.status == PlaybackStatus.error) {
        InnerTubeMusicProvider.invalidateCachedTrack(state.currentTrack!.id);
        SoundCloudMusicProvider.invalidateCachedTrack(state.currentTrack!.id);
      }
      playTrack(
        state.currentTrack!,
        newQueue: state.queue.isNotEmpty ? state.queue : null,
        queueIndex: state.currentIndex >= 0 ? state.currentIndex : null,
      );
      return;
    }
    if (!state.hasTrack && state.queue.isNotEmpty) {
      playTrack(state.queue[0], newQueue: state.queue, queueIndex: 0);
      return;
    }
    if (!state.hasTrack && state.queue.isEmpty) {
      unawaited(_autoSeedAndPlay());
      return;
    }
    _audioHandler?.activateAudioFocus();
    _player.play();
    _audioHandler?.syncPlaybackState(
      playing: true,
      processingState: _player.processingState == ProcessingState.idle
          ? ProcessingState.loading
          : _player.processingState,
      position: state.position,
      bufferedPosition: state.bufferedPosition,
      speed: _currentStudio.playbackSpeed,
      forceActive: true,
    );
  }

  Future<void> _autoSeedAndPlay() async {
    _loadingStartedAt = DateTime.now();
    state = state.copyWith(status: PlaybackStatus.loading, clearError: true);
    try {
      List<Track> seeds = _databaseService?.getAllTracks() ?? const <Track>[];
      if (seeds.isEmpty) {
        seeds = await _innerTubeProvider.getFeaturedTracks();
      }
      if (_isDisposed) return;
      if (seeds.isNotEmpty) {
        await playTrack(seeds.first, newQueue: seeds, queueIndex: 0);
        return;
      }
      state = state.copyWith(
        status: PlaybackStatus.idle,
        errorMessage: 'Select a track from Search or Home to start listening.',
      );
    } catch (e) {
      if (_isDisposed) return;
      state = state.copyWith(
        status: PlaybackStatus.error,
        errorMessage: 'Unable to load stream queue: $e',
      );
    }
  }

  void pause() {
    _pausedDuringLoad = true;
    _player.pause();
    _audioHandler?.syncPlaybackState(
      playing: false,
      processingState: _player.processingState,
      position: state.position,
      bufferedPosition: state.bufferedPosition,
      speed: _currentStudio.playbackSpeed,
    );
  }

  void stop() {
    _playRequestId++;
    _hasLoadedSource = false;
    _player.stop();
    state = state.copyWith(
      status: PlaybackStatus.idle,
      position: Duration.zero,
    );
    _audioHandler?.syncPlaybackState(
      playing: false,
      processingState: ProcessingState.idle,
      position: Duration.zero,
      bufferedPosition: Duration.zero,
    );
  }

  void seek(Duration position) {
    final clamped = position < Duration.zero
        ? Duration.zero
        : (position > state.duration ? state.duration : position);
    _player.seek(clamped);
    state = state.copyWith(position: clamped);
    _syncHandlerState();
  }

  void setVolume(double volume) {
    final clamped = volume.clamp(0.0, 1.0);
    state = state.copyWith(volume: clamped, isMuted: clamped == 0.0);
    if (clamped > 0.0) {
      _lastUnmutedVolume = clamped;
    }
    _applyAcousticVolumeAndDsp();
  }

  void toggleMute() {
    if (state.isMuted) {
      setVolume(_lastUnmutedVolume > 0 ? _lastUnmutedVolume : 0.5);
    } else {
      _lastUnmutedVolume = state.volume;
      setVolume(0.0);
    }
  }

  void toggleShuffle() {
    state = state.copyWith(isShuffle: !state.isShuffle);
  }

  void cycleRepeatMode() {
    switch (state.repeatMode) {
      case RepeatMode.off:
        state = state.copyWith(repeatMode: RepeatMode.all);
        break;
      case RepeatMode.all:
        state = state.copyWith(repeatMode: RepeatMode.one);
        break;
      case RepeatMode.one:
        state = state.copyWith(repeatMode: RepeatMode.off);
        break;
    }
  }

  void playNext() {
    if (state.queue.isEmpty) return;

    if (state.repeatMode == RepeatMode.one) {
      seek(Duration.zero);
      play();
      return;
    }

    int nextIndex = state.currentIndex + 1;
    if (nextIndex >= state.queue.length) {
      if (state.repeatMode == RepeatMode.all) {
        nextIndex = 0;
      } else {
        stop();
        return;
      }
    }

    playTrack(state.queue[nextIndex], queueIndex: nextIndex);
  }

  void playPrevious() {
    if (state.queue.isEmpty) return;

    if (state.position.inSeconds > 3) {
      seek(Duration.zero);
      return;
    }

    int prevIndex = state.currentIndex - 1;
    if (prevIndex < 0) {
      prevIndex = state.queue.length - 1;
    }
    playTrack(state.queue[prevIndex], queueIndex: prevIndex);
  }

  void addToQueue(Track track, {bool playNext = false}) {
    final newQueue = List<Track>.from(state.queue);
    if (playNext &&
        state.currentIndex >= 0 &&
        state.currentIndex < newQueue.length) {
      newQueue.insert(state.currentIndex + 1, track);
    } else {
      newQueue.add(track);
    }
    state = state.copyWith(queue: newQueue);
  }

  /// Appends multiple imported/discovered tracks to the queue in a single state update,
  /// skipping tracks already queued by ID.
  void addTracksToQueue(List<Track> tracks) {
    if (tracks.isEmpty) return;
    final existingIds = state.queue.map((t) => t.id).toSet();
    final toAppend = <Track>[];
    for (final t in tracks) {
      if (existingIds.add(t.id)) {
        toAppend.add(t);
      }
    }
    if (toAppend.isEmpty) return;
    state = state.copyWith(queue: [...state.queue, ...toAppend]);
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= state.queue.length) return;
    if (newIndex < 0 || newIndex > state.queue.length) return;

    final newQueue = List<Track>.from(state.queue);
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }
    final item = newQueue.removeAt(oldIndex);
    newQueue.insert(newIndex, item);

    int newCurrentIndex = state.currentIndex;
    if (state.currentIndex == oldIndex) {
      newCurrentIndex = newIndex;
    } else if (state.currentIndex > oldIndex &&
        state.currentIndex <= newIndex) {
      newCurrentIndex -= 1;
    } else if (state.currentIndex < oldIndex &&
        state.currentIndex >= newIndex) {
      newCurrentIndex += 1;
    }

    state = state.copyWith(queue: newQueue, currentIndex: newCurrentIndex);
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= state.queue.length) return;
    final newQueue = List<Track>.from(state.queue);
    newQueue.removeAt(index);

    int newCurrentIndex = state.currentIndex;
    if (index < state.currentIndex) {
      newCurrentIndex -= 1;
    } else if (index == state.currentIndex) {
      if (newQueue.isEmpty) {
        stop();
        state = state.copyWith(queue: [], currentTrack: null, currentIndex: -1);
        return;
      }
      newCurrentIndex = newCurrentIndex >= newQueue.length
          ? 0
          : newCurrentIndex;
      playTrack(newQueue[newCurrentIndex], newQueue: newQueue);
      return;
    }

    state = state.copyWith(queue: newQueue, currentIndex: newCurrentIndex);
  }

  void clearQueue() {
    stop();
    state = state.copyWith(queue: [], currentTrack: null, currentIndex: -1);
  }

  void _prefetchNextInQueue() {
    final queue = state.queue;
    if (queue.isEmpty) return;
    final nextIdx = state.currentIndex + 1;
    if (nextIdx < 0 || nextIdx >= queue.length) return;
    final nextTrack = queue[nextIdx];
    if (nextTrack.id == _lastPrefetchedTrackId ||
        (nextTrack.streamUrl != null && nextTrack.streamUrl!.isNotEmpty) ||
        nextTrack.source == MusicSource.local ||
        nextTrack.source == MusicSource.radio) {
      return;
    }
    _lastPrefetchedTrackId = nextTrack.id;
    Future<void>.delayed(const Duration(milliseconds: 900), () async {
      if (_isDisposed) return;
      try {
        if (nextTrack.source == MusicSource.youtube) {
          await _innerTubeProvider.resolveAudioStreamUrl(nextTrack);
        } else if (nextTrack.source == MusicSource.spotify) {
          await _spotifyProvider.resolveAudioStreamUrl(nextTrack);
        } else if (nextTrack.source == MusicSource.soundcloud) {
          await _soundCloudProvider.resolveAudioStreamUrl(nextTrack);
        }
      } catch (_) {}
    });
  }

  void toggleFavoriteCurrentTrack() {
    final track = state.currentTrack;
    if (track == null) return;
    toggleFavoriteTrack(track);
  }

  /// Toggles favorite status for any track while keeping player & queue state in sync.
  void toggleFavoriteTrack(Track target) {
    final isFavNow =
        !(_databaseService?.isFavorite(target.id) ?? target.isFavorite);
    final updated = target.copyWith(isFavorite: isFavNow);
    if (isFavNow) {
      _databaseService?.importSyncedTrackMetadata(updated);
    }
    _databaseService?.toggleFavorite(target.id);
    final updatedQueue = state.queue
        .map((t) => t.id == target.id ? updated : t)
        .toList();
    final updatedCurrent = state.currentTrack?.id == target.id
        ? updated
        : state.currentTrack;
    state = state.copyWith(currentTrack: updatedCurrent, queue: updatedQueue);
  }

  /// Attaches a downloaded local audio file path to a track across active
  /// playback state, queue, and local database so future plays read offline.
  void attachLocalFilePath(
    String trackId,
    String localPath, {
    String? audioFormat,
  }) {
    if (localPath.trim().isEmpty) return;
    final updatedQueue = state.queue.map((t) {
      if (t.id != trackId) return t;
      return t.copyWith(
        localFilePath: localPath,
        audioFormat: audioFormat ?? t.audioFormat,
      );
    }).toList();
    final current = state.currentTrack;
    final updatedCurrent = (current != null && current.id == trackId)
        ? current.copyWith(
            localFilePath: localPath,
            audioFormat: audioFormat ?? current.audioFormat,
          )
        : current;
    state = state.copyWith(currentTrack: updatedCurrent, queue: updatedQueue);
  }

  @override
  void dispose() {
    _isDisposed = true;
    _audioHandler?.clearCallbacks();
    _playerStateSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _bufferedPositionSub?.cancel();
    _player.dispose();
    super.dispose();
  }
}
