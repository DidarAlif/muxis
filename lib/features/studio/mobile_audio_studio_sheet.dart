import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/audio_playback_service.dart';
import '../../core/audio/dsp/equalizer_node.dart';
import '../../core/audio/dsp/vocal_remover.dart';
import 'widgets/mechanical_eq_controls.dart';

/// Mobile Vintage Analog Studio Console bottom sheet matching the desktop
/// Muxis Studio Console (3 backlit VU meters, 6 rotating metallic knobs,
/// amber channel faders, Presets / Reverb / Vocal Cut / Reset buttons).
class MobileAudioStudioSheet extends ConsumerStatefulWidget {
  const MobileAudioStudioSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const FractionallySizedBox(
        heightFactor: 0.90,
        child: MobileAudioStudioSheet(),
      ),
    );
  }

  @override
  ConsumerState<MobileAudioStudioSheet> createState() =>
      _MobileAudioStudioSheetState();
}

class _MobileAudioStudioSheetState extends ConsumerState<MobileAudioStudioSheet>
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

  @override
  Widget build(BuildContext context) {
    final eq = ref.watch(equalizerProvider);
    final eqCtrl = ref.read(equalizerProvider.notifier);
    final studio = ref.watch(audioStudioProvider);
    final studioCtrl = ref.read(audioStudioProvider.notifier);
    final isPlaying = ref.watch(
      playbackServiceProvider.select((s) => s.isPlaying),
    );

    if (isPlaying && eq.isEnabled && !_animController.isAnimating) {
      _animController.repeat();
    } else if ((!isPlaying || !eq.isEnabled) && _animController.isAnimating) {
      _animController.stop();
    }

    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            StudioConsoleColors.cabinetTop,
            StudioConsoleColors.cabinetBottom,
          ],
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(
          color: StudioConsoleColors.bronzeBorder.withValues(alpha: 0.72),
          width: 1.25,
        ),
      ),
      child: Column(
        children: [
          // Drag handle + Console Top Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
            child: Column(
              children: [
                Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: StudioConsoleColors.bronzeBorder.withValues(
                      alpha: 0.65,
                    ),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const StudioWaveformMark(size: 22),
                    const SizedBox(width: 9),
                    const Text(
                      'Muxis',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.3,
                        color: StudioConsoleColors.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    StudioPowerPill(
                      isOn: eq.isEnabled,
                      onTap: eqCtrl.toggleEnabled,
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      icon: const Icon(
                        Icons.close_rounded,
                        color: StudioConsoleColors.textMuted,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Divider(
            height: 1,
            color: StudioConsoleColors.bronzeBorder.withValues(alpha: 0.35),
          ),

          Expanded(
            child: ListView(
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                14,
                14,
                14,
                26 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                // 1. 3 Vintage Backlit Analog VU Meters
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
                    height: 82,
                    compact: true,
                  ),
                ),
                const SizedBox(height: 12),

                // 2. Recessed 6-Knob Polar Control Deck
                MechanicalChassisCard(
                  recessed: true,
                  borderRadius: 15,
                  padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
                  child: Column(
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceEvenly,
                        spacing: 16,
                        runSpacing: 12,
                        children: [
                          MechanicalRotaryKnob(
                            label: 'Sub-Bass',
                            valueText: '${(eq.bassBoost * 100).round()}%',
                            value: eq.bassBoost,
                            min: 0.0,
                            max: 1.0,
                            defaultValue: 0.35,
                            enabled: eq.isEnabled,
                            size: 62,
                            onChanged: eqCtrl.setBassBoost,
                          ),
                          MechanicalRotaryKnob(
                            label: 'Treble Air',
                            valueText: '${(eq.trebleBoost * 100).round()}%',
                            value: eq.trebleBoost,
                            min: 0.0,
                            max: 1.0,
                            defaultValue: 0.25,
                            enabled: eq.isEnabled,
                            size: 62,
                            onChanged: eqCtrl.setTrebleBoost,
                          ),
                          MechanicalRotaryKnob(
                            label: 'Spatial',
                            valueText: '${(eq.virtualizer * 100).round()}%',
                            value: eq.virtualizer,
                            min: 0.0,
                            max: 1.0,
                            defaultValue: 0.30,
                            enabled: eq.isEnabled,
                            size: 62,
                            onChanged: eqCtrl.setVirtualizer,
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
                            size: 62,
                            onChanged: eqCtrl.setPreampGain,
                          ),
                          MechanicalRotaryKnob(
                            label: 'Speed',
                            valueText: '${studio.playbackSpeed.toStringAsFixed(2)}x',
                            value: studio.playbackSpeed,
                            min: 0.5,
                            max: 2.0,
                            defaultValue: 1.0,
                            size: 62,
                            onChanged: studioCtrl.setPlaybackSpeed,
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
                            size: 62,
                            onChanged: studioCtrl.setPitchShift,
                          ),
                          if (studio.isKaraokeEnabled)
                            MechanicalRotaryKnob(
                              label: 'Vocal Cut',
                              valueText:
                                  '${(studio.vocalAttenuation * 100).round()}%',
                              value: studio.vocalAttenuation,
                              min: 0.0,
                              max: 1.0,
                              defaultValue: 0.85,
                              size: 62,
                              onChanged: studioCtrl.setVocalAttenuation,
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
                              size: 62,
                              onChanged: studioCtrl.setReverbMix,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // 3. 10-Channel Vertical Amber Mixer Rack
                MechanicalChassisCard(
                  recessed: true,
                  borderRadius: 15,
                  padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
                  child: SizedBox(
                    height: 184,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      itemCount: eq.bands.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 4),
                      itemBuilder: (_, idx) {
                        final band = eq.bands[idx];
                        return SizedBox(
                          width: 44,
                          child: MechanicalChannelFader(
                            freqLabel: formatEqFreqLabel(band.frequencyHz),
                            gainDb: band.gainDb,
                            enabled: eq.isEnabled,
                            faderHeight: 136,
                            onChanged: (v) => eqCtrl.setBandGain(idx, v),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // 4. Tactile 4-Button Console Switch Deck (Presets, Reverb, Vocal Cut, Reset)
                Row(
                  children: [
                    Expanded(
                      child: MechanicalHardwareSwitch(
                        label: 'Presets',
                        trailingIcon: Icons.keyboard_arrow_down_rounded,
                        isOn: eq.activePreset != 'Flat',
                        onTap: () => showStudioPresetPicker(
                          context: context,
                          activePreset: eq.activePreset,
                          isSlowedAndReverb: studio.isSlowedAndReverb,
                          onSelectPreset: eqCtrl.applyPreset,
                          onToggleSlowedAndReverb:
                              studioCtrl.toggleSlowedAndReverb,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: MechanicalHardwareSwitch(
                        label: 'Reverb',
                        isOn: studio.isReverbEnabled,
                        onTap: studioCtrl.toggleReverb,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: MechanicalHardwareSwitch(
                        label: 'Vocal Cut',
                        isOn: studio.isKaraokeEnabled,
                        onTap: studioCtrl.toggleKaraoke,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: MechanicalHardwareSwitch(
                        label: 'Reset',
                        icon: Icons.refresh_rounded,
                        isOn: false,
                        onTap: () {
                          eqCtrl.resetToFlat();
                          studioCtrl.resetAll();
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
