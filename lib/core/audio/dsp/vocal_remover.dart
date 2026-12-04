import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../storage/preferences_service.dart';

class AudioStudioState {
  // Vocal Reduction (Karaoke Center Extraction)
  final bool isKaraokeEnabled;
  final double vocalAttenuation; // 0.0 to 1.0
  final double centerWidth; // 0.0 to 1.0

  // Pitch & Speed (Independent time-stretch & semitone transposition where supported)
  final double playbackSpeed; // 0.5x to 2.0x
  final double pitchShiftSemitones; // -12 to +12 semitones
  final bool isSlowedAndReverb;
  final double slowedIntensity; // 0.0 to 1.0

  // Spatial Reverb
  final bool isReverbEnabled;
  final double reverbDecay; // 0.5 to 8.0 seconds
  final double reverbWetDryMix; // 0.0 to 1.0
  final double reverbRoomSize; // 0.2 to 1.0

  const AudioStudioState({
    this.isKaraokeEnabled = false,
    this.vocalAttenuation = 0.85,
    this.centerWidth = 0.5,
    this.playbackSpeed = 1.0,
    this.pitchShiftSemitones = 0.0,
    this.isSlowedAndReverb = false,
    this.slowedIntensity = 0.65,
    this.isReverbEnabled = false,
    this.reverbDecay = 2.5,
    this.reverbWetDryMix = 0.35,
    this.reverbRoomSize = 0.62,
  });

  AudioStudioState copyWith({
    bool? isKaraokeEnabled,
    double? vocalAttenuation,
    double? centerWidth,
    double? playbackSpeed,
    double? pitchShiftSemitones,
    bool? isSlowedAndReverb,
    double? slowedIntensity,
    bool? isReverbEnabled,
    double? reverbDecay,
    double? reverbWetDryMix,
    double? reverbRoomSize,
  }) {
    return AudioStudioState(
      isKaraokeEnabled: isKaraokeEnabled ?? this.isKaraokeEnabled,
      vocalAttenuation: vocalAttenuation ?? this.vocalAttenuation,
      centerWidth: centerWidth ?? this.centerWidth,
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      pitchShiftSemitones: pitchShiftSemitones ?? this.pitchShiftSemitones,
      isSlowedAndReverb: isSlowedAndReverb ?? this.isSlowedAndReverb,
      slowedIntensity: slowedIntensity ?? this.slowedIntensity,
      isReverbEnabled: isReverbEnabled ?? this.isReverbEnabled,
      reverbDecay: reverbDecay ?? this.reverbDecay,
      reverbWetDryMix: reverbWetDryMix ?? this.reverbWetDryMix,
      reverbRoomSize: reverbRoomSize ?? this.reverbRoomSize,
    );
  }

  Map<String, dynamic> toJson() => {
    'isKaraokeEnabled': isKaraokeEnabled,
    'vocalAttenuation': vocalAttenuation,
    'centerWidth': centerWidth,
    'playbackSpeed': playbackSpeed,
    'pitchShiftSemitones': pitchShiftSemitones,
    'isSlowedAndReverb': isSlowedAndReverb,
    'slowedIntensity': slowedIntensity,
    'isReverbEnabled': isReverbEnabled,
    'reverbDecay': reverbDecay,
    'reverbWetDryMix': reverbWetDryMix,
    'reverbRoomSize': reverbRoomSize,
  };

  factory AudioStudioState.fromJson(Map<String, dynamic> m) => AudioStudioState(
    isKaraokeEnabled: (m['isKaraokeEnabled'] as bool?) ?? false,
    vocalAttenuation: ((m['vocalAttenuation'] as num?)?.toDouble() ?? 0.85).clamp(0.0, 1.0),
    centerWidth: ((m['centerWidth'] as num?)?.toDouble() ?? 0.5).clamp(0.0, 1.0),
    playbackSpeed: ((m['playbackSpeed'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.0),
    pitchShiftSemitones: ((m['pitchShiftSemitones'] as num?)?.toDouble() ?? 0.0).clamp(-12.0, 12.0),
    isSlowedAndReverb: (m['isSlowedAndReverb'] as bool?) ?? false,
    slowedIntensity: ((m['slowedIntensity'] as num?)?.toDouble() ?? 0.65).clamp(0.0, 1.0),
    isReverbEnabled: (m['isReverbEnabled'] as bool?) ?? false,
    reverbDecay: ((m['reverbDecay'] as num?)?.toDouble() ?? 2.5).clamp(0.5, 8.0),
    reverbWetDryMix: ((m['reverbWetDryMix'] as num?)?.toDouble() ?? 0.35).clamp(0.0, 1.0),
    reverbRoomSize: ((m['reverbRoomSize'] as num?)?.toDouble() ?? 0.62).clamp(0.2, 1.0),
  );
}

final audioStudioProvider =
    StateNotifierProvider<AudioStudioNotifier, AudioStudioState>((ref) {
      return AudioStudioNotifier(ref.read(preferencesServiceProvider));
    });

class AudioStudioNotifier extends StateNotifier<AudioStudioState> {
  final PreferencesService _prefs;
  Timer? _persistDebounce;

  AudioStudioNotifier(this._prefs) : super(const AudioStudioState()) {
    unawaited(_restoreFromPrefs());
  }

  @override
  void dispose() {
    _persistDebounce?.cancel();
    super.dispose();
  }

  Future<void> _restoreFromPrefs() async {
    try {
      final raw = await _prefs.getStudioFxStateJson();
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        state = AudioStudioState.fromJson(decoded);
      }
    } catch (_) {}
  }

  void _schedulePersist() {
    _persistDebounce?.cancel();
    _persistDebounce = Timer(const Duration(milliseconds: 350), () {
      unawaited(
        _prefs.saveStudioFxStateJson(jsonEncode(state.toJson())).catchError((_) {}),
      );
    });
  }

  void toggleKaraoke() {
    state = state.copyWith(isKaraokeEnabled: !state.isKaraokeEnabled);
    _schedulePersist();
  }

  void setVocalAttenuation(double val) {
    state = state.copyWith(vocalAttenuation: val.clamp(0.0, 1.0));
    _schedulePersist();
  }

  void setPlaybackSpeed(double speed) {
    state = state.copyWith(playbackSpeed: speed.clamp(0.5, 2.0));
    _schedulePersist();
  }

  void setPitchShift(double semitones) {
    state = state.copyWith(pitchShiftSemitones: semitones.clamp(-12.0, 12.0));
    _schedulePersist();
  }

  void setSlowedIntensity(double intensity) {
    final next = intensity.clamp(0.0, 1.0);
    if (state.isSlowedAndReverb) {
      state = state.copyWith(
        slowedIntensity: next,
        playbackSpeed: (1.0 - next * 0.24).clamp(0.5, 1.0),
        pitchShiftSemitones: -(next * 3.5),
        reverbWetDryMix: (0.20 + next * 0.40).clamp(0.0, 1.0),
        reverbDecay: 1.8 + next * 3.0,
      );
    } else {
      state = state.copyWith(slowedIntensity: next);
    }
    _schedulePersist();
  }

  void toggleSlowedAndReverb() {
    final next = !state.isSlowedAndReverb;
    if (next) {
      final k = state.slowedIntensity;
      state = state.copyWith(
        isSlowedAndReverb: true,
        playbackSpeed: (1.0 - k * 0.24).clamp(0.5, 1.0),
        pitchShiftSemitones: -(k * 3.5),
        isReverbEnabled: true,
        reverbDecay: 1.8 + k * 3.0,
        reverbWetDryMix: (0.20 + k * 0.40).clamp(0.0, 1.0),
      );
    } else {
      state = state.copyWith(
        isSlowedAndReverb: false,
        playbackSpeed: 1.0,
        pitchShiftSemitones: 0.0,
        isReverbEnabled: false,
      );
    }
    _schedulePersist();
  }

  void toggleReverb() {
    state = state.copyWith(isReverbEnabled: !state.isReverbEnabled);
    _schedulePersist();
  }

  void setReverbDecay(double decay) {
    state = state.copyWith(reverbDecay: decay.clamp(0.5, 8.0));
    _schedulePersist();
  }

  void setReverbMix(double mix) {
    state = state.copyWith(reverbWetDryMix: mix.clamp(0.0, 1.0));
    _schedulePersist();
  }

  void setReverbRoomSize(double size) {
    state = state.copyWith(reverbRoomSize: size.clamp(0.2, 1.0));
    _schedulePersist();
  }

  void resetAll() {
    state = const AudioStudioState();
    _schedulePersist();
  }
}
