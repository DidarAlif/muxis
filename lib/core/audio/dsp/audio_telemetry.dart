import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum StudioSupportLevel { nativeHardware, scalarTrim, unsupported }

class StudioEngineCapabilities {
  final String engineLabel;
  final StudioSupportLevel eqBandsSupport;
  final StudioSupportLevel preampAndMasterSupport;
  final StudioSupportLevel spatialSupport;
  final StudioSupportLevel reverbSupport;
  final StudioSupportLevel vocalCutSupport;
  final StudioSupportLevel independentPitchSupport;
  final StudioSupportLevel speedSupport;
  final StudioSupportLevel liveMeteringSupport;

  const StudioEngineCapabilities({
    required this.engineLabel,
    required this.eqBandsSupport,
    required this.preampAndMasterSupport,
    required this.spatialSupport,
    required this.reverbSupport,
    required this.vocalCutSupport,
    required this.independentPitchSupport,
    required this.speedSupport,
    required this.liveMeteringSupport,
  });

  factory StudioEngineCapabilities.detectCurrent({
    required bool androidVisualizerActive,
    bool windowsPcmActive = true,
  }) {
    if (kIsWeb) {
      return const StudioEngineCapabilities(
        engineLabel: 'Web Audio API PCM Graph',
        eqBandsSupport: StudioSupportLevel.nativeHardware,
        preampAndMasterSupport: StudioSupportLevel.nativeHardware,
        spatialSupport: StudioSupportLevel.nativeHardware,
        reverbSupport: StudioSupportLevel.nativeHardware,
        vocalCutSupport: StudioSupportLevel.nativeHardware,
        independentPitchSupport: StudioSupportLevel.nativeHardware,
        speedSupport: StudioSupportLevel.nativeHardware,
        liveMeteringSupport: StudioSupportLevel.nativeHardware,
      );
    }

    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return StudioEngineCapabilities(
          engineLabel: 'Android ExoPlayer + AudioEffect Hardware DSP',
          eqBandsSupport: StudioSupportLevel.nativeHardware,
          preampAndMasterSupport: StudioSupportLevel.nativeHardware,
          spatialSupport: StudioSupportLevel.nativeHardware,
          reverbSupport: StudioSupportLevel.nativeHardware,
          vocalCutSupport: StudioSupportLevel.unsupported,
          independentPitchSupport: StudioSupportLevel.nativeHardware,
          speedSupport: StudioSupportLevel.nativeHardware,
          liveMeteringSupport: androidVisualizerActive
              ? StudioSupportLevel.nativeHardware
              : StudioSupportLevel.unsupported,
        );
      case TargetPlatform.windows:
        if (windowsPcmActive) {
          return const StudioEngineCapabilities(
            engineLabel: 'Windows WASAPI + MediaFoundation PCM DSP',
            eqBandsSupport: StudioSupportLevel.nativeHardware,
            preampAndMasterSupport: StudioSupportLevel.nativeHardware,
            spatialSupport: StudioSupportLevel.nativeHardware,
            reverbSupport: StudioSupportLevel.nativeHardware,
            vocalCutSupport: StudioSupportLevel.nativeHardware,
            independentPitchSupport: StudioSupportLevel.nativeHardware,
            speedSupport: StudioSupportLevel.nativeHardware,
            liveMeteringSupport: StudioSupportLevel.nativeHardware,
          );
        }
        return const StudioEngineCapabilities(
          engineLabel: 'Windows MediaEngine (HLS / Codec Fallback)',
          eqBandsSupport: StudioSupportLevel.scalarTrim,
          preampAndMasterSupport: StudioSupportLevel.scalarTrim,
          spatialSupport: StudioSupportLevel.unsupported,
          reverbSupport: StudioSupportLevel.unsupported,
          vocalCutSupport: StudioSupportLevel.unsupported,
          independentPitchSupport: StudioSupportLevel.unsupported,
          speedSupport: StudioSupportLevel.nativeHardware,
          liveMeteringSupport: StudioSupportLevel.unsupported,
        );
      case TargetPlatform.macOS:
      case TargetPlatform.iOS:
        return const StudioEngineCapabilities(
          engineLabel: 'Apple AVFoundation (Rate, Pitch & Output Gain)',
          eqBandsSupport: StudioSupportLevel.scalarTrim,
          preampAndMasterSupport: StudioSupportLevel.scalarTrim,
          spatialSupport: StudioSupportLevel.unsupported,
          reverbSupport: StudioSupportLevel.unsupported,
          vocalCutSupport: StudioSupportLevel.unsupported,
          independentPitchSupport: StudioSupportLevel.nativeHardware,
          speedSupport: StudioSupportLevel.nativeHardware,
          liveMeteringSupport: StudioSupportLevel.unsupported,
        );
      case TargetPlatform.linux:
      default:
        return const StudioEngineCapabilities(
          engineLabel: 'Desktop Media Engine (Rate & Output Gain)',
          eqBandsSupport: StudioSupportLevel.scalarTrim,
          preampAndMasterSupport: StudioSupportLevel.scalarTrim,
          spatialSupport: StudioSupportLevel.unsupported,
          reverbSupport: StudioSupportLevel.unsupported,
          vocalCutSupport: StudioSupportLevel.unsupported,
          independentPitchSupport: StudioSupportLevel.unsupported,
          speedSupport: StudioSupportLevel.nativeHardware,
          liveMeteringSupport: StudioSupportLevel.unsupported,
        );
    }
  }
}

class AudioTelemetryState {
  final double inputDb; // -60.0 to 0.0 dB
  final double leftDb; // -60.0 to +3.0 dB
  final double rightDb; // -60.0 to +3.0 dB
  final double leftPeakDb;
  final double rightPeakDb;
  final bool peakClipLatched;
  final bool hasLiveTelemetry;
  final bool visualizerPermissionEnabled;
  final String statusLabel;
  final List<double> spectrumBins; // Real FFT bins 0..1 when available
  final StudioEngineCapabilities capabilities;

  const AudioTelemetryState({
    this.inputDb = -60.0,
    this.leftDb = -60.0,
    this.rightDb = -60.0,
    this.leftPeakDb = -60.0,
    this.rightPeakDb = -60.0,
    this.peakClipLatched = false,
    this.hasLiveTelemetry = false,
    this.visualizerPermissionEnabled = false,
    this.statusLabel = 'STANDBY',
    this.spectrumBins = const [],
    required this.capabilities,
  });

  factory AudioTelemetryState.initial() => AudioTelemetryState(
    capabilities: StudioEngineCapabilities.detectCurrent(
      androidVisualizerActive: false,
    ),
  );

  /// Converts dB (-20 to +3 dB analog VU meter range) -> 0.0 .. 1.0 needle fraction.
  static double dbToVuNormalized(double db) {
    const minDb = -20.0;
    const maxDb = 3.0;
    return ((db - minDb) / (maxDb - minDb)).clamp(0.0, 1.0);
  }

  AudioTelemetryState copyWith({
    double? inputDb,
    double? leftDb,
    double? rightDb,
    double? leftPeakDb,
    double? rightPeakDb,
    bool? peakClipLatched,
    bool? hasLiveTelemetry,
    bool? visualizerPermissionEnabled,
    String? statusLabel,
    List<double>? spectrumBins,
    StudioEngineCapabilities? capabilities,
  }) {
    return AudioTelemetryState(
      inputDb: inputDb ?? this.inputDb,
      leftDb: leftDb ?? this.leftDb,
      rightDb: rightDb ?? this.rightDb,
      leftPeakDb: leftPeakDb ?? this.leftPeakDb,
      rightPeakDb: rightPeakDb ?? this.rightPeakDb,
      peakClipLatched: peakClipLatched ?? this.peakClipLatched,
      hasLiveTelemetry: hasLiveTelemetry ?? this.hasLiveTelemetry,
      visualizerPermissionEnabled:
          visualizerPermissionEnabled ?? this.visualizerPermissionEnabled,
      statusLabel: statusLabel ?? this.statusLabel,
      spectrumBins: spectrumBins ?? this.spectrumBins,
      capabilities: capabilities ?? this.capabilities,
    );
  }
}

final audioTelemetryProvider =
    StateNotifierProvider<AudioTelemetryNotifier, AudioTelemetryState>((ref) {
      return AudioTelemetryNotifier();
    });

class AudioTelemetryNotifier extends StateNotifier<AudioTelemetryState> {
  AudioTelemetryNotifier() : super(AudioTelemetryState.initial());

  void updateLiveTelemetry({
    required double inputDb,
    required double leftDb,
    required double rightDb,
    required double leftPeakDb,
    required double rightPeakDb,
    required List<double> spectrumBins,
    required String statusLabel,
    required bool visualizerEnabled,
    bool windowsPcmActive = true,
  }) {
    final clipped =
        state.peakClipLatched || leftPeakDb >= -0.2 || rightPeakDb >= -0.2;
    state = state.copyWith(
      inputDb: inputDb.clamp(-60.0, 3.0),
      leftDb: leftDb.clamp(-60.0, 3.0),
      rightDb: rightDb.clamp(-60.0, 3.0),
      leftPeakDb: leftPeakDb.clamp(-60.0, 3.0),
      rightPeakDb: rightPeakDb.clamp(-60.0, 3.0),
      peakClipLatched: clipped,
      hasLiveTelemetry: true,
      visualizerPermissionEnabled: visualizerEnabled,
      statusLabel: statusLabel,
      spectrumBins: spectrumBins,
      capabilities: StudioEngineCapabilities.detectCurrent(
        androidVisualizerActive: visualizerEnabled,
        windowsPcmActive: windowsPcmActive,
      ),
    );
  }

  void setInactiveTelemetry({
    required String statusLabel,
    bool visualizerEnabled = false,
    bool windowsPcmActive = true,
  }) {
    state = state.copyWith(
      inputDb: -60.0,
      leftDb: -60.0,
      rightDb: -60.0,
      leftPeakDb: -60.0,
      rightPeakDb: -60.0,
      hasLiveTelemetry: false,
      visualizerPermissionEnabled: visualizerEnabled,
      statusLabel: statusLabel,
      spectrumBins: const [],
      capabilities: StudioEngineCapabilities.detectCurrent(
        androidVisualizerActive: visualizerEnabled,
        windowsPcmActive: windowsPcmActive,
      ),
    );
  }

  void clearPeakClip() {
    state = state.copyWith(peakClipLatched: false);
  }
}
