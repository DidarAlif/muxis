import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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
import 'dsp/audio_telemetry.dart';
import 'dsp/equalizer_node.dart';
import 'dsp/vocal_remover.dart';
import 'muxis_audio_handler.dart';
import 'playback_state.dart';

final playbackServiceProvider =
    StateNotifierProvider<AudioPlaybackService, PlaybackState>((ref) {
      final db = ref.watch(databaseServiceProvider);
      final telemetry = ref.read(audioTelemetryProvider.notifier);
      final service = AudioPlaybackService(
        databaseService: db,
        telemetry: telemetry,
      );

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
  static const MethodChannel _androidDspChannel = MethodChannel(
    'app.muxis/android_dsp',
  );
  static const MethodChannel _winDspChannel = MethodChannel(
    'app.muxis/windows_dsp',
  );

  final AudioPlayer _player;
  final AndroidEqualizer? _androidEqualizer;
  final AndroidLoudnessEnhancer? _androidLoudnessEnhancer;
  final AudioTelemetryNotifier? _telemetry;
  final InnerTubeMusicProvider _innerTubeProvider;
  final SpotifyMusicProvider _spotifyProvider;
  final SoundCloudMusicProvider _soundCloudProvider;
  final DatabaseService? _databaseService;
  final MuxisAudioHandler? _audioHandler;

  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<Duration>? _bufferedPositionSub;
  StreamSubscription<int?>? _androidSessionSub;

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
  int _androidAudioSessionId = 0;
  bool _androidEqWriteInFlight = false;
  bool _studioMonitoringActive = false;
  bool _androidVisualizerActive = false;
  bool _androidVisualizerOptIn = false;
  Timer? _telemetryTimer;

  // Native Windows WASAPI + MediaFoundation PCM DSP state
  bool _windowsDspMode = false;
  bool _windowsCompletedHandled = false;
  bool _windowsDspWriteInFlight = false;
  bool _windowsDspPendingSync = false;
  bool _windowsPollInFlight = false;
  bool _windowsLastFastPoll = false;
  Timer? _windowsPollTimer;

  static AudioPlayer _buildDefaultPlayer(
    AndroidEqualizer? eq,
    AndroidLoudnessEnhancer? enhancer,
  ) {
    if (!kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        eq != null &&
        enhancer != null) {
      return AudioPlayer(
        audioPipeline: AudioPipeline(androidAudioEffects: [eq, enhancer]),
      );
    }
    return AudioPlayer();
  }

  AudioPlaybackService._internal({
    AudioPlayer? player,
    AndroidEqualizer? androidEqualizer,
    AndroidLoudnessEnhancer? androidLoudnessEnhancer,
    AudioTelemetryNotifier? telemetry,
    InnerTubeMusicProvider? innerTubeProvider,
    SpotifyMusicProvider? spotifyProvider,
    SoundCloudMusicProvider? soundCloudProvider,
    DatabaseService? databaseService,
    MuxisAudioHandler? audioHandler,
  }) : _androidEqualizer = androidEqualizer,
       _androidLoudnessEnhancer = androidLoudnessEnhancer,
       _telemetry = telemetry,
       _player =
           player ??
           _buildDefaultPlayer(androidEqualizer, androidLoudnessEnhancer),
       _innerTubeProvider = innerTubeProvider ?? InnerTubeMusicProvider(),
       _spotifyProvider = spotifyProvider ?? SpotifyMusicProvider(),
       _soundCloudProvider = soundCloudProvider ?? SoundCloudMusicProvider(),
       _databaseService = databaseService,
       _audioHandler = audioHandler ?? MuxisAudioHandler.instance,
       super(const PlaybackState()) {
    _bindAudioHandler();
    _initAudioListeners();
    _initAndroidDspSession();
    unawaited(refreshAudioQualityPreference());
    if (_databaseService != null) {
      final saved = _databaseService!.getQueueSeedTracks();
      if (saved.isNotEmpty) {
        loadInitialTracks(saved);
      }
    }
  }

  factory AudioPlaybackService({
    AudioPlayer? player,
    AudioTelemetryNotifier? telemetry,
    InnerTubeMusicProvider? innerTubeProvider,
    SpotifyMusicProvider? spotifyProvider,
    SoundCloudMusicProvider? soundCloudProvider,
    DatabaseService? databaseService,
    MuxisAudioHandler? audioHandler,
  }) {
    final isAndroid = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final eq = (player == null && isAndroid) ? AndroidEqualizer() : null;
    final enhancer = (player == null && isAndroid)
        ? AndroidLoudnessEnhancer()
        : null;
    return AudioPlaybackService._internal(
      player: player,
      androidEqualizer: eq,
      androidLoudnessEnhancer: enhancer,
      telemetry: telemetry,
      innerTubeProvider: innerTubeProvider,
      spotifyProvider: spotifyProvider,
      soundCloudProvider: soundCloudProvider,
      databaseService: databaseService,
      audioHandler: audioHandler,
    );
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
    final procState = _windowsDspMode
        ? (state.status == PlaybackStatus.loading
              ? ProcessingState.loading
              : (_hasLoadedSource ? ProcessingState.ready : ProcessingState.idle))
        : _player.processingState;
    handler.syncPlaybackState(
      playing: _windowsDspMode ? state.isPlaying : _player.playing,
      processingState: procState,
      position: state.position,
      bufferedPosition: state.bufferedPosition,
      speed: _currentStudio.playbackSpeed,
      forceActive: forceActive,
    );
  }

  void updateEqualizer(EqualizerState eq) {
    _currentEq = eq;
    _applyAcousticVolumeAndDsp();
    unawaited(_syncAndroidHardwareDsp());
    unawaited(_syncWindowsHardwareDsp());
  }

  void updateAudioStudio(AudioStudioState studio) {
    _currentStudio = studio;
    if (!_windowsDspMode) {
      try {
        _player.setSpeed(studio.playbackSpeed);
        final pitchFactor = pow(
          2.0,
          studio.pitchShiftSemitones / 12.0,
        ).toDouble();
        _player.setPitch(pitchFactor);
      } catch (_) {}
    }
    unawaited(_syncAndroidHardwareDsp());
    unawaited(_syncWindowsHardwareDsp());
  }

  void _initAndroidDspSession() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    unawaited(() async {
      _androidVisualizerOptIn = await PreferencesService()
          .getAndroidVuTapEnabled();
      if (_androidAudioSessionId > 0 && !_isDisposed) {
        await _attachAndroidSession(_androidAudioSessionId);
      }
    }());
    _androidSessionSub = _player.androidAudioSessionIdStream.listen((sid) {
      if (_isDisposed || sid == null || sid <= 0) return;
      _androidAudioSessionId = sid;
      unawaited(_attachAndroidSession(sid));
    });
  }

  Future<void> _attachAndroidSession(int sessionId) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final wantVis = _studioMonitoringActive && _androidVisualizerOptIn;
      final res = await _androidDspChannel.invokeMapMethod<String, dynamic>(
        'attachSession',
        {'sessionId': sessionId, 'enableVisualizer': wantVis},
      );
      _androidVisualizerActive = (res?['visualizer'] as bool?) ?? false;
      await _syncAndroidHardwareDsp();
      _refreshTelemetryPolling();
    } catch (_) {
      _androidVisualizerActive = false;
    }
  }

  Future<bool> enableAndroidVisualizerTap() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      final ok =
          await _androidDspChannel.invokeMethod<bool>(
            'requestVisualizerPermission',
          ) ??
          false;
      _androidVisualizerOptIn = ok;
      await PreferencesService().saveAndroidVuTapEnabled(ok);
      if (ok && _androidAudioSessionId > 0) {
        await _attachAndroidSession(_androidAudioSessionId);
      }
      return ok;
    } catch (_) {
      return false;
    }
  }

  void setStudioConsoleMonitoring(bool active) {
    _studioMonitoringActive = active;
    if (!kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        _androidAudioSessionId > 0 &&
        _androidVisualizerOptIn) {
      unawaited(_attachAndroidSession(_androidAudioSessionId));
    } else {
      _refreshTelemetryPolling();
    }
  }

  void _refreshTelemetryPolling() {
    _telemetryTimer?.cancel();
    _telemetryTimer = null;

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
      _reconfigureWindowsPolling();
      if (!_studioMonitoringActive) {
        _telemetry?.setInactiveTelemetry(
          statusLabel: 'STANDBY',
          windowsPcmActive: _windowsDspMode || !state.isPlaying,
        );
        return;
      }
      if (_windowsDspMode && state.isPlaying) {
        unawaited(_pollWindowsState());
        return;
      }
      if (!state.isPlaying) {
        _telemetry?.setInactiveTelemetry(
          statusLabel: _windowsDspMode
              ? 'PAUSED · WASAPI PCM METER READY'
              : 'READY · WASAPI PCM METER ARMED',
          visualizerEnabled: true,
          windowsPcmActive: true,
        );
        return;
      }
      _telemetry?.setInactiveTelemetry(
        statusLabel: 'MEDIAENGINE FALLBACK · TELEMETRY IDLE',
        windowsPcmActive: false,
      );
      return;
    }

    if (!_studioMonitoringActive) {
      _telemetry?.setInactiveTelemetry(
        statusLabel: 'STANDBY',
        visualizerEnabled: _androidVisualizerActive,
      );
      return;
    }

    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      _telemetry?.setInactiveTelemetry(
        statusLabel: 'ENGINE TELEMETRY UNAVAILABLE ON ${defaultTargetPlatform.name.toUpperCase()}',
      );
      return;
    }

    if (!_androidVisualizerActive) {
      _telemetry?.setInactiveTelemetry(
        statusLabel: _androidVisualizerOptIn
            ? 'WAITING FOR AUDIO SESSION'
            : 'TAP ENABLE LIVE VU METER IN ADVANCED',
        visualizerEnabled: false,
      );
      return;
    }

    if (!state.isPlaying) {
      _telemetry?.setInactiveTelemetry(
        statusLabel: 'PAUSED · HARDWARE METER READY',
        visualizerEnabled: true,
      );
      return;
    }

    _telemetryTimer = Timer.periodic(const Duration(milliseconds: 48), (_) {
      unawaited(_pollAndroidTelemetry());
    });
  }

  Future<void> _pollAndroidTelemetry() async {
    if (_isDisposed || !_studioMonitoringActive || !_androidVisualizerActive) {
      return;
    }
    if (!state.isPlaying) {
      _telemetry?.setInactiveTelemetry(
        statusLabel: 'PAUSED · HARDWARE METER READY',
        visualizerEnabled: true,
      );
      return;
    }
    try {
      final raw = await _androidDspChannel.invokeMapMethod<String, dynamic>(
        'readTelemetry',
      );
      if (raw == null || _isDisposed) return;
      final rmsDb = (raw['rmsDb'] as num?)?.toDouble() ?? -60.0;
      final peakDb = (raw['peakDb'] as num?)?.toDouble() ?? -60.0;
      final rawBins = (raw['bins'] as List?) ?? const [];
      final bins = rawBins
          .map((e) => ((e as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0))
          .toList(growable: false);
      final inputEst = (rmsDb - _currentEq.preampGainDb - _currentEq.masterGainDb)
          .clamp(-60.0, 0.0);
      _telemetry?.updateLiveTelemetry(
        inputDb: inputEst,
        leftDb: rmsDb,
        rightDb: rmsDb,
        leftPeakDb: peakDb,
        rightPeakDb: peakDb,
        spectrumBins: bins,
        statusLabel: 'LIVE HARDWARE SESSION VU + FFT',
        visualizerEnabled: true,
      );
    } catch (_) {}
  }

  /// Interpolates our 10 parametric EQ bands (+ Bass/Treble shelves) at any Hz.
  double _sampleParametricDbAt(double targetHz) {
    final freqs = EqualizerState.defaultFrequencies;
    final bands = _currentEq.bands;
    if (bands.isEmpty) return 0.0;
    final logTarget = log(max(20.0, targetHz));
    double weightedSum = 0.0;
    double weightTotal = 0.0;
    for (int i = 0; i < min(freqs.length, bands.length); i++) {
      final dist = (logTarget - log(freqs[i].toDouble())).abs();
      final w = exp(-dist * dist * 2.2);
      weightedSum += bands[i].gainDb * w;
      weightTotal += w;
    }
    double db = weightTotal > 0 ? weightedSum / weightTotal : 0.0;
    if (targetHz <= 180.0) {
      db += _currentEq.bassBoost * 5.0 * (1.0 - targetHz / 220.0);
    } else if (targetHz >= 3200.0) {
      db += _currentEq.trebleBoost * 4.5 * ((targetHz - 3000.0) / 13000.0).clamp(0.0, 1.0);
    }
    return db;
  }

  Future<void> _syncAndroidHardwareDsp() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    if (_androidEqWriteInFlight) return;
    _androidEqWriteInFlight = true;
    try {
      final eq = _currentEq;
      final studio = _currentStudio;

      if (_androidEqualizer != null) {
        await _androidEqualizer!.setEnabled(eq.isEnabled);
        if (eq.isEnabled) {
          final params = await _androidEqualizer!.parameters;
          for (final hwBand in params.bands) {
            final db = _sampleParametricDbAt(hwBand.centerFrequency).clamp(
              params.minDecibels,
              params.maxDecibels,
            );
            await hwBand.setGain(db);
          }
        }
      }

      if (_androidLoudnessEnhancer != null) {
        final targetBoost = eq.isEnabled
            ? (eq.preampGainDb + eq.masterGainDb).clamp(-6.0, 12.0)
            : eq.masterGainDb.clamp(-6.0, 6.0);
        await _androidLoudnessEnhancer!.setEnabled(targetBoost.abs() > 0.05);
        await _androidLoudnessEnhancer!.setTargetGain(targetBoost);
      }

      if (_androidAudioSessionId > 0) {
        await _androidDspChannel.invokeMethod('updateDsp', {
          'spatialEnabled': eq.isEnabled && eq.virtualizer > 0.02,
          'spatialStrength': (eq.virtualizer * 1000).round().clamp(0, 1000),
          'reverbEnabled': studio.isReverbEnabled,
          'reverbDecayMs': (studio.reverbDecay * 1000).round().clamp(100, 8000),
          'reverbWetLevel': (-2800 + studio.reverbWetDryMix * 2800)
              .round()
              .clamp(-9000, 1000),
          'roomLevel': (-3200 + studio.reverbRoomSize * 2800)
              .round()
              .clamp(-9000, 0),
        });
      }
    } catch (_) {
    } finally {
      _androidEqWriteInFlight = false;
    }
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
      // On Android, hardware AndroidEqualizer + AndroidLoudnessEnhancer handle EQ/Preamp;
      // use clean master trim scalar here to avoid double-attenuating.
      final useHardwareAndroid =
          !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android &&
          _androidEqualizer != null;
      if (!kIsWeb &&
          defaultTargetPlatform == TargetPlatform.windows &&
          _windowsDspMode) {
        unawaited(_syncWindowsHardwareDsp());
        return;
      }
      final acousticMultiplier = useHardwareAndroid
          ? pow(10.0, _currentEq.masterGainDb.clamp(-12.0, 0.0) / 20.0).toDouble()
          : _currentEq.computeAcousticGainMultiplier();
      final losslessBoost = _isBoostedLossless ? 1.18 : 1.0;
      final effectiveVolume = (baseVolume * acousticMultiplier * losslessBoost)
          .clamp(0.0, 1.0);
      _player.setVolume(effectiveVolume);
    } catch (_) {}
  }

  Future<void> _syncWindowsHardwareDsp() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
    if (_windowsDspWriteInFlight) {
      _windowsDspPendingSync = true;
      return;
    }
    _windowsDspWriteInFlight = true;
    try {
      do {
        _windowsDspPendingSync = false;
        final eq = _currentEq;
        final studio = _currentStudio;
        final baseVolume = state.isMuted ? 0.0 : state.volume;
        final losslessBoost = _isBoostedLossless ? 1.12 : 1.0;
        final outputVol = (baseVolume * losslessBoost).clamp(0.0, 1.0);
        await _winDspChannel.invokeMethod('updateDsp', {
          'enabled': eq.isEnabled,
          'bands': eq.bands.map((b) => b.gainDb).toList(growable: false),
          'preampDb': eq.preampGainDb,
          'masterGainDb': eq.masterGainDb,
          'bassBoost': eq.bassBoost,
          'trebleBoost': eq.trebleBoost,
          'virtualizer': eq.virtualizer,
          'speed': studio.playbackSpeed,
          'pitchSemitones': studio.pitchShiftSemitones,
          'isSlowedAndReverb': studio.isSlowedAndReverb,
          'slowedIntensity': studio.slowedIntensity,
          'isReverbEnabled': studio.isReverbEnabled,
          'reverbDecay': studio.reverbDecay,
          'reverbMix': studio.reverbWetDryMix,
          'reverbRoomSize': studio.reverbRoomSize,
          'isKaraokeEnabled': studio.isKaraokeEnabled,
          'vocalAttenuation': studio.vocalAttenuation,
          'volume': outputVol,
        });
      } while (_windowsDspPendingSync && !_isDisposed);
    } catch (_) {
    } finally {
      _windowsDspWriteInFlight = false;
    }
  }

  void _reconfigureWindowsPolling() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
    if (!_windowsDspMode) {
      _windowsPollTimer?.cancel();
      _windowsPollTimer = null;
      return;
    }
    final wantFast = _studioMonitoringActive && state.isPlaying;
    if (_windowsPollTimer != null && wantFast == _windowsLastFastPoll) {
      return;
    }
    _windowsPollTimer?.cancel();
    _windowsLastFastPoll = wantFast;
    _windowsPollTimer = Timer.periodic(
      Duration(milliseconds: wantFast ? 48 : 180),
      (_) => unawaited(_pollWindowsState()),
    );
  }

  Future<void> _stopWindowsDsp() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
    _windowsDspMode = false;
    _windowsPollTimer?.cancel();
    _windowsPollTimer = null;
    try {
      await _winDspChannel.invokeMethod('stop');
    } catch (_) {}
  }

  Future<void> _pollWindowsState() async {
    if (_isDisposed || !_windowsDspMode || _windowsPollInFlight) return;
    _windowsPollInFlight = true;
    try {
      final raw = await _winDspChannel.invokeMapMethod<String, dynamic>(
        'pollState',
      );
      if (raw == null || _isDisposed || !_windowsDspMode) return;

      final openState = raw['openState']?.toString() ?? 'idle';
      final playing = (raw['playing'] as bool?) ?? false;
      final completed = (raw['completed'] as bool?) ?? false;
      final posMs = (raw['positionMs'] as num?)?.toInt() ?? 0;
      final durMs = (raw['durationMs'] as num?)?.toInt() ?? 0;
      final bufMs = (raw['bufferedMs'] as num?)?.toInt() ?? posMs;

      if (completed) {
        if (!_windowsCompletedHandled) {
          _windowsCompletedHandled = true;
          _handleTrackCompleted();
        }
        return;
      }

      if (openState == 'ready') {
        final nextDur = durMs > 0 ? Duration(milliseconds: durMs) : state.duration;
        final nextPos = Duration(milliseconds: max(0, posMs));
        final nextBuf = Duration(milliseconds: max(0, bufMs));
        final nextStatus = playing
            ? PlaybackStatus.playing
            : (state.status == PlaybackStatus.loading
                  ? PlaybackStatus.loading
                  : PlaybackStatus.paused);
        state = state.copyWith(
          status: nextStatus,
          position: nextPos,
          duration: nextDur,
          bufferedPosition: nextBuf,
        );
        if (durMs > 0) {
          _audioHandler?.updateDuration(nextDur);
        }
        final now = DateTime.now();
        if (now.difference(_lastHandlerPositionSync).inMilliseconds >= 1500) {
          _lastHandlerPositionSync = now;
          _syncHandlerState();
        }
      }

      if (_studioMonitoringActive) {
        if (playing && openState == 'ready') {
          final inDb = (raw['inputDb'] as num?)?.toDouble() ?? -60.0;
          final lDb = (raw['leftDb'] as num?)?.toDouble() ?? -60.0;
          final rDb = (raw['rightDb'] as num?)?.toDouble() ?? -60.0;
          final lPk = (raw['leftPeakDb'] as num?)?.toDouble() ?? -60.0;
          final rPk = (raw['rightPeakDb'] as num?)?.toDouble() ?? -60.0;
          final rawBins = (raw['bins'] as List?) ?? const [];
          final bins = rawBins
              .map((e) => ((e as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0))
              .toList(growable: false);
          _telemetry?.updateLiveTelemetry(
            inputDb: inDb,
            leftDb: lDb,
            rightDb: rDb,
            leftPeakDb: lPk,
            rightPeakDb: rPk,
            spectrumBins: bins,
            statusLabel: 'LIVE WINDOWS WASAPI PCM + FFT',
            visualizerEnabled: true,
            windowsPcmActive: true,
          );
        } else {
          _telemetry?.setInactiveTelemetry(
            statusLabel: 'PAUSED · WASAPI PCM METER READY',
            visualizerEnabled: true,
            windowsPcmActive: true,
          );
        }
      }
    } catch (_) {
    } finally {
      _windowsPollInFlight = false;
    }
  }

  void _initAudioListeners() {
    _playerStateSub = _player.playerStateStream.listen(
      (playerState) {
        if (_isDisposed || _windowsDspMode) return;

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
        _refreshTelemetryPolling();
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
      if (_isDisposed || _windowsDspMode) return;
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
      if (!_isDisposed && !_windowsDspMode && dur != null) {
        state = state.copyWith(duration: dur);
        _audioHandler?.updateDuration(dur);
      }
    });

    _bufferedPositionSub = _player.bufferedPositionStream.listen((buf) {
      if (_isDisposed || _windowsDspMode) return;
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
          if (!kIsWeb && Platform.isWindows) {
            final openedWin = await _tryOpenAndPlayWindowsDsp(
              resolvedPath,
              requestId,
              isLiveRadio: false,
            );
            if (_isDisposed || requestId != _playRequestId) return;
            if (openedWin) {
              _databaseService?.recordPlayedTrack(track);
              return;
            }
          }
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

  Future<bool> _tryOpenAndPlayWindowsDsp(
    String source,
    int requestId, {
    required bool isLiveRadio,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) {
      return false;
    }
    if (source.toLowerCase().contains('.m3u8')) {
      return false;
    }
    try {
      await _player.stop();
    } catch (_) {}
    await _stopWindowsDsp();
    if (_isDisposed || requestId != _playRequestId) return false;

    try {
      _windowsCompletedHandled = false;
      await _syncWindowsHardwareDsp();
      await _winDspChannel.invokeMethod('openAndPlay', {'uri': source});

      final deadline = DateTime.now().add(
        Duration(seconds: isLiveRadio ? 8 : 6),
      );
      while (!_isDisposed &&
          requestId == _playRequestId &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 45));
        if (_isDisposed || requestId != _playRequestId) {
          await _stopWindowsDsp();
          return false;
        }
        final raw = await _winDspChannel.invokeMapMethod<String, dynamic>(
          'pollState',
        );
        final openState = raw?['openState']?.toString() ?? 'idle';
        if (openState == 'ready') {
          _windowsDspMode = true;
          _hasLoadedSource = true;
          final durMs = (raw?['durationMs'] as num?)?.toInt() ?? 0;
          final nextDur = durMs > 0
              ? Duration(milliseconds: durMs)
              : state.duration;
          if (_pausedDuringLoad) {
            await _winDspChannel.invokeMethod('pause');
            state = state.copyWith(
              status: PlaybackStatus.paused,
              duration: nextDur,
            );
          } else {
            state = state.copyWith(
              status: PlaybackStatus.playing,
              duration: nextDur,
            );
          }
          if (durMs > 0) _audioHandler?.updateDuration(nextDur);
          _syncHandlerState(forceActive: !_pausedDuringLoad);
          _refreshTelemetryPolling();
          return true;
        }
        if (openState == 'error') {
          await _stopWindowsDsp();
          return false;
        }
      }
      await _stopWindowsDsp();
    } catch (_) {
      await _stopWindowsDsp();
    }
    return false;
  }

  Future<void> _openAndPlayUri(
    String uri,
    int requestId, {
    bool isLiveRadio = false,
  }) async {
    if (!kIsWeb && Platform.isWindows) {
      final openedWin = await _tryOpenAndPlayWindowsDsp(
        uri,
        requestId,
        isLiveRadio: isLiveRadio,
      );
      if (_isDisposed || requestId != _playRequestId) return;
      if (openedWin) return;
      _refreshTelemetryPolling();
    }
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
    if (_windowsDspMode) {
      _windowsCompletedHandled = false;
      unawaited(_winDspChannel.invokeMethod('play').catchError((_) {}));
      state = state.copyWith(status: PlaybackStatus.playing);
      _refreshTelemetryPolling();
      _syncHandlerState(forceActive: true);
      return;
    }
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
    if (_windowsDspMode) {
      unawaited(_winDspChannel.invokeMethod('pause').catchError((_) {}));
      state = state.copyWith(status: PlaybackStatus.paused);
      _refreshTelemetryPolling();
      _syncHandlerState();
      return;
    }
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
    unawaited(_stopWindowsDsp());
    _player.stop();
    state = state.copyWith(
      status: PlaybackStatus.idle,
      position: Duration.zero,
    );
    _refreshTelemetryPolling();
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
    if (_windowsDspMode) {
      _windowsCompletedHandled = false;
      unawaited(
        _winDspChannel
            .invokeMethod('seek', {'positionMs': clamped.inMilliseconds})
            .catchError((_) {}),
      );
      state = state.copyWith(position: clamped);
      _syncHandlerState();
      return;
    }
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
    _telemetryTimer?.cancel();
    _windowsPollTimer?.cancel();
    unawaited(_stopWindowsDsp());
    _audioHandler?.clearCallbacks();
    _playerStateSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _bufferedPositionSub?.cancel();
    _androidSessionSub?.cancel();
    _player.dispose();
    super.dispose();
  }
}
