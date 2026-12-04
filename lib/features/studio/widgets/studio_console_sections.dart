import 'package:flutter/material.dart';

import '../../../core/audio/dsp/audio_telemetry.dart';
import '../../../core/audio/dsp/equalizer_node.dart';
import '../../../core/audio/dsp/vocal_remover.dart';
import 'mechanical_eq_controls.dart';

/// Shared hardware console header strip used by Desktop Dialog & Mobile Sheet.
class StudioConsoleHeader extends StatelessWidget {
  final EqualizerState eq;
  final AudioTelemetryState telemetry;
  final bool isMinimized;
  final bool compact;
  final VoidCallback onTogglePower;
  final VoidCallback onToggleMinimize;
  final VoidCallback onClose;
  final VoidCallback onClearClip;

  const StudioConsoleHeader({
    super.key,
    required this.eq,
    required this.telemetry,
    required this.isMinimized,
    required this.onTogglePower,
    required this.onToggleMinimize,
    required this.onClose,
    required this.onClearClip,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final bool clipActive = eq.isOverloadWarning || telemetry.peakClipLatched;
    final String statusText = eq.isEnabled
        ? (telemetry.hasLiveTelemetry ? 'DSP ONLINE' : 'DSP READY')
        : 'BYPASSED';

    return Row(
      children: [
        StudioWaveformMark(size: compact ? 20 : 24),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    'Muxis',
                    style: TextStyle(
                      fontSize: compact ? 16 : 19,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.3,
                      color: StudioConsoleColors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF261C14),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(
                          color: StudioConsoleColors.bronzeBorder
                              .withValues(alpha: 0.6),
                        ),
                      ),
                      child: Text(
                        compact
                            ? 'MASTERING CONSOLE'
                            : 'DSP MASTERING CONSOLE',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.85,
                          color: StudioConsoleColors.amberBright,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '10-Band Parametric EQ • Analog Drive • Real-Time DSP',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 10 : 10.5,
                  color: StudioConsoleColors.textMuted,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
        ),
        if (!compact) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFF140F0B),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: StudioConsoleColors.bronzeBorder.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6.5,
                  height: 6.5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: eq.isEnabled
                        ? const Color(0xFF22C55E)
                        : StudioConsoleColors.textMuted.withValues(alpha: 0.5),
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  statusText,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: StudioConsoleColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
        if (clipActive) ...[
          const SizedBox(width: 6),
          Tooltip(
            message: eq.isOverloadWarning
                ? 'Combined EQ + Preamp/Master exceeds +8 dB headroom (${eq.estimatedPeakHeadroomDb.toStringAsFixed(1)} dB). Tap to clear latch.'
                : 'Output peak exceeded -0.3 dBFS. Tap to clear.',
            child: GestureDetector(
              onTap: onClearClip,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: StudioConsoleColors.meterRed.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: StudioConsoleColors.meterRed),
                ),
                child: const Text(
                  'CLIP',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 9.5,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFFFCA5A5),
                  ),
                ),
              ),
            ),
          ),
        ],
        const SizedBox(width: 8),
        StudioPowerPill(isOn: eq.isEnabled, onTap: onTogglePower),
        const SizedBox(width: 4),
        IconButton(
          tooltip: isMinimized ? 'Expand Console' : 'Minimize Console',
          visualDensity: VisualDensity.compact,
          onPressed: onToggleMinimize,
          icon: Icon(
            isMinimized ? Icons.expand_more_rounded : Icons.remove_rounded,
            size: 20,
            color: StudioConsoleColors.textMuted,
          ),
        ),
        IconButton(
          tooltip: 'Close Console',
          visualDensity: VisualDensity.compact,
          onPressed: onClose,
          icon: const Icon(
            Icons.close_rounded,
            size: 20,
            color: StudioConsoleColors.textMuted,
          ),
        ),
      ],
    );
  }
}

/// Shared Mastering Action Bar: Presets, A/B Compare, Undo/Redo, Zero, Reset, Advanced.
class StudioActionToolbar extends StatelessWidget {
  final EqualizerState eq;
  final EqualizerNotifier eqNotifier;
  final AudioStudioNotifier studioNotifier;
  final AudioTelemetryState telemetry;
  final bool showAdvanced;
  final VoidCallback onToggleAdvanced;

  const StudioActionToolbar({
    super.key,
    required this.eq,
    required this.eqNotifier,
    required this.studioNotifier,
    required this.telemetry,
    required this.showAdvanced,
    required this.onToggleAdvanced,
  });

  @override
  Widget build(BuildContext context) {
    final String inputLabel = telemetry.hasLiveTelemetry
        ? 'IN ${telemetry.inputDb.toStringAsFixed(1)} dB'
        : 'IN —';

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          MechanicalHardwareSwitch(
            label: eq.activePreset,
            icon: Icons.tune_rounded,
            trailingIcon: Icons.keyboard_arrow_down_rounded,
            isOn: eq.activePreset != 'Flat',
            tooltip: 'Open Sound Bank Presets & Custom Preset Manager',
            onTap: () => showStudioPresetManager(
              context: context,
              eq: eq,
              eqNotifier: eqNotifier,
            ),
          ),
          const SizedBox(width: 6),
          MechanicalHardwareSwitch(
            label: 'A',
            isOn: eq.activeAbSlot == 'A',
            tooltip: 'Switch to A mastering configuration',
            onTap: () => eqNotifier.switchAbSlot('A'),
          ),
          const SizedBox(width: 4),
          MechanicalHardwareSwitch(
            label: 'B',
            isOn: eq.activeAbSlot == 'B',
            tooltip: 'Switch to B comparison configuration',
            onTap: () => eqNotifier.switchAbSlot('B'),
          ),
          const SizedBox(width: 4),
          MechanicalHardwareSwitch(
            label: eq.activeAbSlot == 'A' ? 'A→B' : 'B→A',
            icon: Icons.compare_arrows_rounded,
            tooltip: 'Copy active settings into the inactive A/B comparison slot',
            onTap: eqNotifier.copyActiveSlotToInactive,
          ),
          const SizedBox(width: 6),
          MechanicalHardwareSwitch(
            label: 'Undo',
            icon: Icons.undo_rounded,
            isSupported: eq.canUndo,
            tooltip: 'Undo last EQ / analog drive change',
            onTap: eq.canUndo ? eqNotifier.undo : () {},
          ),
          const SizedBox(width: 4),
          MechanicalHardwareSwitch(
            label: 'Redo',
            icon: Icons.redo_rounded,
            isSupported: eq.canRedo,
            tooltip: 'Redo undone EQ / analog drive change',
            onTap: eq.canRedo ? eqNotifier.redo : () {},
          ),
          const SizedBox(width: 6),
          MechanicalHardwareSwitch(
            label: 'Zero EQ',
            icon: Icons.horizontal_rule_rounded,
            tooltip: 'Zero all 10 EQ fader bands to 0.0 dB',
            onTap: eqNotifier.zeroAllBands,
          ),
          const SizedBox(width: 6),
          MechanicalHardwareSwitch(
            label: 'Advanced',
            icon: Icons.settings_input_component_rounded,
            isOn: showAdvanced,
            tooltip: 'Toggle Master Output, Room Size, Slowed/Vocal sliders & Engine Diagnostics',
            onTap: onToggleAdvanced,
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: telemetry.hasLiveTelemetry
                ? 'Measured input signal RMS level before mastering stage'
                : 'Live input metering inactive (${telemetry.statusLabel})',
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6.5),
              decoration: BoxDecoration(
                color: const Color(0xFF140F0B),
                borderRadius: BorderRadius.circular(7),
                border: Border.all(
                  color: StudioConsoleColors.bronzeBorder
                      .withValues(alpha: 0.48),
                ),
              ),
              child: Text(
                inputLabel,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: StudioConsoleColors.textMuted,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared 6-Potentiometer Analog Drive & Time Modulation Deck.
class StudioKnobRack extends StatelessWidget {
  final EqualizerState eq;
  final EqualizerNotifier eqNotifier;
  final AudioStudioState studio;
  final AudioStudioNotifier studioNotifier;
  final StudioEngineCapabilities caps;
  final double knobSize;
  final bool wrapLayout;

  const StudioKnobRack({
    super.key,
    required this.eq,
    required this.eqNotifier,
    required this.studio,
    required this.studioNotifier,
    required this.caps,
    this.knobSize = 62,
    this.wrapLayout = false,
  });

  List<Widget> _buildKnobs() {
    final bool dspOn = eq.isEnabled;
    final bool spatialSupported =
        caps.spatialSupport != StudioSupportLevel.unsupported;
    final bool pitchSupported =
        caps.independentPitchSupport != StudioSupportLevel.unsupported;

    return [
      MechanicalRotaryKnob(
        label: 'Sub-Bass',
        tooltip: 'Low-frequency sub-bass hardware boost (60-90 Hz)',
        valueText: '${(eq.bassBoost * 100).round()}%',
        value: eq.bassBoost,
        min: 0.0,
        max: 1.0,
        defaultValue: 0.0,
        enabled: dspOn,
        size: knobSize,
        onDragBegin: eqNotifier.beginGestureCheckpoint,
        onDragEnd: eqNotifier.endGestureCheckpoint,
        onChanged: eqNotifier.setBassBoost,
      ),
      MechanicalRotaryKnob(
        label: 'Treble Air',
        tooltip: 'High-frequency brilliance & air shelf (10-14 kHz)',
        valueText: '${(eq.trebleBoost * 100).round()}%',
        value: eq.trebleBoost,
        min: 0.0,
        max: 1.0,
        defaultValue: 0.0,
        enabled: dspOn,
        size: knobSize,
        onDragBegin: eqNotifier.beginGestureCheckpoint,
        onDragEnd: eqNotifier.endGestureCheckpoint,
        onChanged: eqNotifier.setTrebleBoost,
      ),
      MechanicalRotaryKnob(
        label: 'Spatial',
        tooltip: spatialSupported
            ? 'Stereo width & spatial imaging depth'
            : 'Spatial widening requires Android Virtualizer or Web Audio M/S engine (unavailable on ${caps.engineLabel})',
        valueText: '${(eq.virtualizer * 100).round()}%',
        value: eq.virtualizer,
        min: 0.0,
        max: 1.0,
        defaultValue: 0.0,
        enabled: dspOn && spatialSupported,
        size: knobSize,
        onDragBegin: eqNotifier.beginGestureCheckpoint,
        onDragEnd: eqNotifier.endGestureCheckpoint,
        onChanged: eqNotifier.setVirtualizer,
      ),
      MechanicalRotaryKnob(
        label: 'Pre-Amp',
        tooltip: 'Input stage gain before EQ bands (-12 to +12 dB)',
        valueText:
            '${eq.preampGainDb >= 0 ? '+' : ''}${eq.preampGainDb.toStringAsFixed(1)} dB',
        value: eq.preampGainDb,
        min: -12.0,
        max: 12.0,
        defaultValue: 0.0,
        bipolar: true,
        enabled: dspOn,
        size: knobSize,
        onDragBegin: eqNotifier.beginGestureCheckpoint,
        onDragEnd: eqNotifier.endGestureCheckpoint,
        onChanged: eqNotifier.setPreampGain,
      ),
      MechanicalRotaryKnob(
        label: 'Speed',
        tooltip: 'Time-stretched playback rate (0.50x to 2.00x)',
        valueText: '${studio.playbackSpeed.toStringAsFixed(2)}x',
        value: studio.playbackSpeed,
        min: 0.5,
        max: 2.0,
        defaultValue: 1.0,
        enabled: dspOn,
        size: knobSize,
        onChanged: studioNotifier.setPlaybackSpeed,
      ),
      MechanicalRotaryKnob(
        label: 'Pitch',
        tooltip: pitchSupported
            ? 'Independent semitone pitch transposition (-12 to +12 st)'
            : 'Independent pitch shifting is unsupported on ${caps.engineLabel}',
        valueText:
            '${studio.pitchShiftSemitones >= 0 ? '+' : ''}${studio.pitchShiftSemitones.toStringAsFixed(1)} st',
        value: studio.pitchShiftSemitones,
        min: -12.0,
        max: 12.0,
        defaultValue: 0.0,
        bipolar: true,
        enabled: dspOn && pitchSupported,
        size: knobSize,
        onChanged: studioNotifier.setPitchShift,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final knobs = _buildKnobs();
    return MechanicalChassisCard(
      recessed: true,
      borderRadius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: wrapLayout
          ? Wrap(
              alignment: WrapAlignment.spaceEvenly,
              runAlignment: WrapAlignment.center,
              spacing: 12,
              runSpacing: 12,
              children: knobs,
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: knobs,
            ),
    );
  }
}

/// Shared 10-Band Vertical Parametric Equalizer Bank (never shrinks sliders too small).
class StudioFaderBank extends StatelessWidget {
  final EqualizerState eq;
  final EqualizerNotifier eqNotifier;
  final double faderHeight;

  const StudioFaderBank({
    super.key,
    required this.eq,
    required this.eqNotifier,
    this.faderHeight = 136,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final bandCount = eq.bands.length;
        final needsScroll = constraints.maxWidth < bandCount * 42.0;

        if (!needsScroll) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (int i = 0; i < bandCount; i++)
                Expanded(
                  child: MechanicalChannelFader(
                    freqLabel: formatEqFreqLabel(eq.bands[i].frequencyHz),
                    gainDb: eq.bands[i].gainDb,
                    enabled: eq.isEnabled,
                    faderHeight: faderHeight,
                    onDragBegin: eqNotifier.beginGestureCheckpoint,
                    onDragEnd: eqNotifier.endGestureCheckpoint,
                    onChanged: (v) => eqNotifier.setBandGain(i, v),
                  ),
                ),
            ],
          );
        }

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (int i = 0; i < bandCount; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: SizedBox(
                    width: 44,
                    child: MechanicalChannelFader(
                      freqLabel: formatEqFreqLabel(eq.bands[i].frequencyHz),
                      gainDb: eq.bands[i].gainDb,
                      enabled: eq.isEnabled,
                      faderHeight: faderHeight,
                      onDragBegin: eqNotifier.beginGestureCheckpoint,
                      onDragEnd: eqNotifier.endGestureCheckpoint,
                      onChanged: (v) => eqNotifier.setBandGain(i, v),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Shared Hardware DSP Effect Switches + Reset All DSP.
class StudioFxCommandDeck extends StatelessWidget {
  final EqualizerNotifier eqNotifier;
  final AudioStudioState studio;
  final AudioStudioNotifier studioNotifier;
  final StudioEngineCapabilities caps;
  final bool horizontalGrid;

  const StudioFxCommandDeck({
    super.key,
    required this.eqNotifier,
    required this.studio,
    required this.studioNotifier,
    required this.caps,
    this.horizontalGrid = false,
  });

  @override
  Widget build(BuildContext context) {
    final bool reverbSupported =
        caps.reverbSupport != StudioSupportLevel.unsupported;
    final bool vocalSupported =
        caps.vocalCutSupport != StudioSupportLevel.unsupported;

    final buttons = [
      MechanicalHardwareSwitch(
        label: 'Slowed + Reverb',
        icon: Icons.slow_motion_video_rounded,
        isOn: studio.isSlowedAndReverb,
        tooltip: reverbSupported
            ? 'Applies time-stretched slowdown (${(studio.slowedIntensity * 100).round()}% depth) + spatial hall reverb'
            : 'Applies playback rate slowdown; spatial reverb unavailable on ${caps.engineLabel}',
        onTap: studioNotifier.toggleSlowedAndReverb,
      ),
      MechanicalHardwareSwitch(
        label: 'Spatial Reverb',
        icon: Icons.surround_sound_rounded,
        isOn: studio.isReverbEnabled,
        isSupported: reverbSupported,
        tooltip: reverbSupported
            ? 'Acoustic room reverb (adjust Mix, Room Size & Decay in Advanced)'
            : 'Hardware/PCM reverb unavailable on ${caps.engineLabel}',
        onTap: studioNotifier.toggleReverb,
      ),
      MechanicalHardwareSwitch(
        label: 'Karaoke Cut',
        icon: Icons.mic_off_rounded,
        isOn: studio.isKaraokeEnabled,
        isSupported: vocalSupported,
        tooltip: vocalSupported
            ? 'Mid-Side phase vocal cancellation preserving stereo backing instruments'
            : 'Center-channel M/S phase cancellation requires Web Audio PCM graph (unavailable on ${caps.engineLabel})',
        onTap: studioNotifier.toggleKaraoke,
      ),
      MechanicalHardwareSwitch(
        label: 'Reset All DSP',
        icon: Icons.refresh_rounded,
        tooltip: 'Restore 10 bands to Flat, reset all knobs, master gain, speed, pitch & FX',
        onTap: () {
          eqNotifier.resetToFlat();
          studioNotifier.resetAll();
        },
      ),
    ];

    if (!horizontalGrid) {
      return SizedBox(
        width: 146,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (int i = 0; i < buttons.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              buttons[i],
            ],
          ],
        ),
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final btn in buttons)
          SizedBox(
            width: 156,
            child: btn,
          ),
      ],
    );
  }
}
