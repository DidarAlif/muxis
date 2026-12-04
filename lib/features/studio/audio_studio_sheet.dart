import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/audio_playback_service.dart';
import '../../core/audio/dsp/equalizer_node.dart';
import '../../core/audio/dsp/vocal_remover.dart';
import '../../shared/widgets/muxis_scroll_view.dart';
import 'widgets/mechanical_eq_controls.dart';

/// Desktop / Tablet Vintage Analog Studio Console Dialog matching the
/// charcoal-bronze faceplate, 3 backlit VU meters, 6 rotating metallic knobs,
/// 10 amber channel faders, and stacked Presets/Reverb/Vocal Cut/Reset deck.
class AudioStudioSheet extends ConsumerStatefulWidget {
  const AudioStudioSheet({super.key});

  @override
  ConsumerState<AudioStudioSheet> createState() => _AudioStudioSheetState();
}

class _AudioStudioSheetState extends ConsumerState<AudioStudioSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  Widget _buildRightCommandStack(
    BuildContext context,
    EqualizerState eq,
    EqualizerNotifier eqNotifier,
    AudioStudioState studio,
    AudioStudioNotifier studioNotifier,
  ) {
    return SizedBox(
      width: 128,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          MechanicalHardwareSwitch(
            label: eq.activePreset == 'Prismatic Neon' ? 'Presets' : eq.activePreset,
            trailingIcon: Icons.keyboard_arrow_down_rounded,
            isOn: eq.activePreset != 'Flat',
            onTap: () => showStudioPresetPicker(
              context: context,
              activePreset: eq.activePreset,
              isSlowedAndReverb: studio.isSlowedAndReverb,
              onSelectPreset: eqNotifier.applyPreset,
              onToggleSlowedAndReverb: studioNotifier.toggleSlowedAndReverb,
            ),
          ),
          const SizedBox(height: 8),
          MechanicalHardwareSwitch(
            label: 'Reverb',
            isOn: studio.isReverbEnabled,
            onTap: studioNotifier.toggleReverb,
          ),
          const SizedBox(height: 8),
          MechanicalHardwareSwitch(
            label: 'Vocal Cut',
            isOn: studio.isKaraokeEnabled,
            onTap: studioNotifier.toggleKaraoke,
          ),
          const SizedBox(height: 8),
          MechanicalHardwareSwitch(
            label: 'Reset',
            icon: Icons.refresh_rounded,
            isOn: false,
            onTap: () {
              eqNotifier.resetToFlat();
              studioNotifier.resetAll();
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final eq = ref.watch(equalizerProvider);
    final eqNotifier = ref.read(equalizerProvider.notifier);

    final studio = ref.watch(audioStudioProvider);
    final studioNotifier = ref.read(audioStudioProvider.notifier);

    final isPlaying = ref.watch(
      playbackServiceProvider.select((s) => s.isPlaying),
    );
    if (isPlaying && eq.isEnabled && !_animController.isAnimating) {
      _animController.repeat();
    } else if ((!isPlaying || !eq.isEnabled) && _animController.isAnimating) {
      _animController.stop();
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780, maxHeight: 650),
        child: MechanicalChassisCard(
          borderRadius: 22,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
          child: MuxisScrollView(
            padding: EdgeInsets.zero,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Header: Golden waveform emblem + "Muxis" + glowing "DSP ON" + Close
                Row(
                  children: [
                    const StudioWaveformMark(size: 26),
                    const SizedBox(width: 10),
                    const Text(
                      'Muxis',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.3,
                        color: StudioConsoleColors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF140E0A),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: StudioConsoleColors.bronzeBorder.withValues(
                            alpha: 0.45,
                          ),
                        ),
                      ),
                      child: const Text(
                        'STUDIO CONSOLE',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.9,
                          color: StudioConsoleColors.textMuted,
                        ),
                      ),
                    ),
                    const Spacer(),
                    StudioPowerPill(
                      isOn: eq.isEnabled,
                      onTap: eqNotifier.toggleEnabled,
                    ),
                    const SizedBox(width: 10),
                    IconButton(
                      icon: const Icon(
                        Icons.close_rounded,
                        color: StudioConsoleColors.textMuted,
                      ),
                      tooltip: 'Close Studio Console',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // 2. Top Meter Bridge: 3 Illuminated Backlit Analog VU Meters + Side Pads
                AnimatedBuilder(
                  animation: _animController,
                  builder: (context, _) => AnalogVuMeterBridge(
                    bands: eq.bands,
                    isEnabled: eq.isEnabled,
                    isPlaying: isPlaying,
                    animPhase: _animController.value,
                    bassBoost: eq.bassBoost,
                    trebleBoost: eq.trebleBoost,
                    preampGainDb: eq.preampGainDb,
                    height: 104,
                  ),
                ),
                const SizedBox(height: 14),

                // 3. Recessed Brushed-Metal 6-Knob Console Strip
                MechanicalChassisCard(
                  recessed: true,
                  borderRadius: 15,
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  child: Column(
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final knobSize =
                              constraints.maxWidth >= 560 ? 64.0 : 56.0;
                          final knobs = <Widget>[
                            MechanicalRotaryKnob(
                              label: 'Sub-Bass',
                              valueText: '${(eq.bassBoost * 100).round()}%',
                              value: eq.bassBoost,
                              min: 0.0,
                              max: 1.0,
                              defaultValue: 0.35,
                              enabled: eq.isEnabled,
                              size: knobSize,
                              onChanged: eqNotifier.setBassBoost,
                            ),
                            MechanicalRotaryKnob(
                              label: 'Treble Air',
                              valueText: '${(eq.trebleBoost * 100).round()}%',
                              value: eq.trebleBoost,
                              min: 0.0,
                              max: 1.0,
                              defaultValue: 0.25,
                              enabled: eq.isEnabled,
                              size: knobSize,
                              onChanged: eqNotifier.setTrebleBoost,
                            ),
                            MechanicalRotaryKnob(
                              label: 'Spatial',
                              valueText: '${(eq.virtualizer * 100).round()}%',
                              value: eq.virtualizer,
                              min: 0.0,
                              max: 1.0,
                              defaultValue: 0.30,
                              enabled: eq.isEnabled,
                              size: knobSize,
                              onChanged: eqNotifier.setVirtualizer,
                            ),
                            MechanicalRotaryKnob(
                              label: 'Pre-Amp',
                              valueText:
                                  '${eq.preampGainDb >= 0 ? '+' : ''}${eq.preampGainDb.toStringAsFixed(1)} dB',
                              value: eq.preampGainDb,
                              min: -6.0,
                              max: 6.0,
                              defaultValue: 0.0,
                              bipolar: true,
                              enabled: eq.isEnabled,
                              size: knobSize,
                              onChanged: eqNotifier.setPreampGain,
                            ),
                            MechanicalRotaryKnob(
                              label: 'Speed',
                              valueText:
                                  '${studio.playbackSpeed.toStringAsFixed(2)}x',
                              value: studio.playbackSpeed,
                              min: 0.5,
                              max: 2.0,
                              defaultValue: 1.0,
                              size: knobSize,
                              onChanged: studioNotifier.setPlaybackSpeed,
                            ),
                            MechanicalRotaryKnob(
                              label: 'Pitch',
                              valueText:
                                  '${studio.pitchShiftSemitones >= 0 ? '+' : ''}${studio.pitchShiftSemitones.toStringAsFixed(1)} st',
                              value: studio.pitchShiftSemitones,
                              min: -12.0,
                              max: 12.0,
                              defaultValue: 0.0,
                              bipolar: true,
                              size: knobSize,
                              onChanged: studioNotifier.setPitchShift,
                            ),
                          ];

                          if (constraints.maxWidth >= 560) {
                            return Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              children: knobs,
                            );
                          }
                          return Wrap(
                            alignment: WrapAlignment.spaceEvenly,
                            spacing: 14,
                            runSpacing: 12,
                            children: knobs,
                          );
                        },
                      ),
                      if (studio.isKaraokeEnabled || studio.isReverbEnabled) ...[
                        const SizedBox(height: 10),
                        Divider(
                          height: 1,
                          color: StudioConsoleColors.bronzeBorder.withValues(
                            alpha: 0.3,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 24,
                          runSpacing: 10,
                          children: [
                            if (studio.isKaraokeEnabled)
                              MechanicalRotaryKnob(
                                label: 'Vocal Cut',
                                valueText:
                                    '${(studio.vocalAttenuation * 100).round()}%',
                                value: studio.vocalAttenuation,
                                min: 0.0,
                                max: 1.0,
                                defaultValue: 0.85,
                                size: 54,
                                onChanged: studioNotifier.setVocalAttenuation,
                              ),
                            if (studio.isReverbEnabled)
                              MechanicalRotaryKnob(
                                label: 'Reverb Mix',
                                valueText:
                                    '${(studio.reverbWetDryMix * 100).round()}%',
                                value: studio.reverbWetDryMix,
                                min: 0.0,
                                max: 1.0,
                                defaultValue: 0.35,
                                size: 54,
                                onChanged: studioNotifier.setReverbMix,
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 4. Bottom Rack: 10 Vertical Amber Channel Faders (Left) + Button Stack (Right)
                LayoutBuilder(
                  builder: (context, constraints) {
                    final showSideStack = constraints.maxWidth >= 560;
                    final fadersWidget = Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: List.generate(eq.bands.length, (i) {
                        final band = eq.bands[i];
                        return Expanded(
                          child: MechanicalChannelFader(
                            freqLabel: formatEqFreqLabel(band.frequencyHz),
                            gainDb: band.gainDb,
                            enabled: eq.isEnabled,
                            faderHeight: 144,
                            onChanged: (v) => eqNotifier.setBandGain(i, v),
                          ),
                        );
                      }),
                    );

                    if (showSideStack) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(child: fadersWidget),
                          const SizedBox(width: 14),
                          _buildRightCommandStack(
                            context,
                            eq,
                            eqNotifier,
                            studio,
                            studioNotifier,
                          ),
                        ],
                      );
                    }

                    return Column(
                      children: [
                        SizedBox(
                          height: 192,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: eq.bands.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 4),
                            itemBuilder: (_, i) {
                              final band = eq.bands[i];
                              return SizedBox(
                                width: 46,
                                child: MechanicalChannelFader(
                                  freqLabel: formatEqFreqLabel(band.frequencyHz),
                                  gainDb: band.gainDb,
                                  enabled: eq.isEnabled,
                                  faderHeight: 144,
                                  onChanged: (v) => eqNotifier.setBandGain(i, v),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            MechanicalHardwareSwitch(
                              label: eq.activePreset == 'Prismatic Neon'
                                  ? 'Presets'
                                  : eq.activePreset,
                              trailingIcon: Icons.keyboard_arrow_down_rounded,
                              isOn: eq.activePreset != 'Flat',
                              onTap: () => showStudioPresetPicker(
                                context: context,
                                activePreset: eq.activePreset,
                                isSlowedAndReverb: studio.isSlowedAndReverb,
                                onSelectPreset: eqNotifier.applyPreset,
                                onToggleSlowedAndReverb:
                                    studioNotifier.toggleSlowedAndReverb,
                              ),
                            ),
                            MechanicalHardwareSwitch(
                              label: 'Reverb',
                              isOn: studio.isReverbEnabled,
                              onTap: studioNotifier.toggleReverb,
                            ),
                            MechanicalHardwareSwitch(
                              label: 'Vocal Cut',
                              isOn: studio.isKaraokeEnabled,
                              onTap: studioNotifier.toggleKaraoke,
                            ),
                            MechanicalHardwareSwitch(
                              label: 'Reset',
                              icon: Icons.refresh_rounded,
                              isOn: false,
                              onTap: () {
                                eqNotifier.resetToFlat();
                                studioNotifier.resetAll();
                              },
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
