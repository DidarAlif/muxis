import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/muxis_colors.dart';
import '../../app/theme/muxis_gradients.dart';
import '../../core/audio/audio_playback_service.dart';
import '../../core/audio/dsp/equalizer_node.dart';
import '../../core/audio/dsp/vocal_remover.dart';
import '../../shared/widgets/muxis_button.dart';
import 'widgets/mechanical_eq_controls.dart';

/// Mobile tactile Mechanical DSP Console bottom sheet.
/// Shares rotary pots, LED ladder channel faders, and hardware switches cleanly with desktop.
class MobileAudioStudioSheet extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final eq = ref.watch(equalizerProvider);
    final eqCtrl = ref.read(equalizerProvider.notifier);
    final studio = ref.watch(audioStudioProvider);
    final studioCtrl = ref.read(audioStudioProvider.notifier);
    final isPlaying = ref.watch(
      playbackServiceProvider.select((s) => s.isPlaying),
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = MuxisColors.accent(isDark);
    final teal = MuxisColors.teal(isDark);
    final violet = MuxisColors.violet(isDark);
    final coral = MuxisColors.coral(isDark);

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isDark
              ? const [Color(0xFF171D28), Color(0xFF0B0F16)]
              : const [Color(0xFFE7ECF4), Color(0xFFD3DCE8)],
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(
          color: isDark ? const Color(0xFF303A4D) : const Color(0xFFA7B3C7),
          width: 1.2,
        ),
      ),
      child: Column(
        children: [
          // Drag handle & hardware faceplate top bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
            child: Column(
              children: [
                Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: MuxisColors.textMuted(isDark).withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        gradient: MuxisGradients.auroraSpectrum,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.tune_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'AUDIO STUDIO CONSOLE',
                            style: TextStyle(
                              fontSize: 15,
                              letterSpacing: 0.6,
                              fontWeight: FontWeight.w900,
                              color: MuxisColors.textPrimary(isDark),
                            ),
                          ),
                          Text(
                            'Mechanical Faders • Rotary Knobs • Real-Time DSP',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: MuxisColors.textSecondary(isDark),
                            ),
                          ),
                        ],
                      ),
                    ),
                    MechanicalHardwareSwitch(
                      label: eq.isEnabled ? 'ON' : 'OFF',
                      icon: Icons.power_settings_new_rounded,
                      isOn: eq.isEnabled,
                      activeColor: accent,
                      onTap: eqCtrl.toggleEnabled,
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.close_rounded,
                        color: MuxisColors.textMuted(isDark),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 1, color: MuxisColors.border(isDark)),

          // Scrollable Console Body
          Expanded(
            child: ListView(
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                14,
                14,
                14,
                28 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                // 1. Hardware OLED Analyzer Visor
                HardwareAnalyzerDisplay(
                  bands: eq.bands,
                  isEnabled: eq.isEnabled,
                  isPlaying: isPlaying,
                  animPhase: 0.25,
                  activeColor: accent,
                  height: 88,
                ),
                const SizedBox(height: 14),

                // 2. Hardware Preset Strip
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'SOUND BANK PRESETS',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                        color: accent,
                      ),
                    ),
                    TextButton(
                      onPressed: eqCtrl.resetToFlat,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: Text(
                        'Zero Flat',
                        style: TextStyle(fontSize: 11, color: accent),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                MechanicalPresetStrip(
                  activePreset: eq.activePreset,
                  activeColor: accent,
                  scrollable: true,
                  onSelect: eqCtrl.applyPreset,
                ),
                const SizedBox(height: 14),

                // 3. Scrollable 10-Band Vertical Hardware Mixer Rack
                MechanicalChassisCard(
                  accentColor: accent,
                  borderRadius: 16,
                  padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '10-CHANNEL HARDWARE MIXER',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.0,
                                color: MuxisColors.textMuted(isDark),
                              ),
                            ),
                            Text(
                              'Double-tap = 0 dB',
                              style: TextStyle(
                                fontSize: 10,
                                color: MuxisColors.textMuted(isDark),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 208,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(),
                          itemCount: eq.bands.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 7),
                          itemBuilder: (_, idx) {
                            final band = eq.bands[idx];
                            return SizedBox(
                              width: 54,
                              child: MechanicalChannelFader(
                                freqLabel: formatEqFreqLabel(band.frequencyHz),
                                gainDb: band.gainDb,
                                enabled: eq.isEnabled,
                                activeColor: accent,
                                faderHeight: 140,
                                onChanged: (v) => eqCtrl.setBandGain(idx, v),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 4. Rotary Potentiometer Bank
                MechanicalChassisCard(
                  accentColor: accent,
                  borderRadius: 16,
                  padding: const EdgeInsets.fromLTRB(12, 14, 12, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ANALOG DRIVE & TIME ROTARY POTS',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.0,
                          color: accent,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Center(
                        child: Wrap(
                          alignment: WrapAlignment.spaceEvenly,
                          spacing: 18,
                          runSpacing: 16,
                          children: [
                            MechanicalRotaryKnob(
                              label: 'Sub-Bass',
                              valueText: '${(eq.bassBoost * 100).round()}%',
                              value: eq.bassBoost,
                              min: 0.0,
                              max: 1.0,
                              defaultValue: 0.35,
                              activeColor: accent,
                              enabled: eq.isEnabled,
                              size: 64,
                              onChanged: eqCtrl.setBassBoost,
                            ),
                            MechanicalRotaryKnob(
                              label: 'Treble Air',
                              valueText: '${(eq.trebleBoost * 100).round()}%',
                              value: eq.trebleBoost,
                              min: 0.0,
                              max: 1.0,
                              defaultValue: 0.25,
                              activeColor: teal,
                              enabled: eq.isEnabled,
                              size: 64,
                              onChanged: eqCtrl.setTrebleBoost,
                            ),
                            MechanicalRotaryKnob(
                              label: 'Spatial',
                              valueText: '${(eq.virtualizer * 100).round()}%',
                              value: eq.virtualizer,
                              min: 0.0,
                              max: 1.0,
                              defaultValue: 0.30,
                              activeColor: violet,
                              enabled: eq.isEnabled,
                              size: 64,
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
                              activeColor: coral,
                              enabled: eq.isEnabled,
                              size: 64,
                              onChanged: eqCtrl.setPreampGain,
                            ),
                            MechanicalRotaryKnob(
                              label: 'Speed',
                              valueText: '${studio.playbackSpeed.toStringAsFixed(2)}x',
                              value: studio.playbackSpeed,
                              min: 0.5,
                              max: 2.0,
                              defaultValue: 1.0,
                              activeColor: accent,
                              size: 64,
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
                              activeColor: coral,
                              size: 64,
                              onChanged: studioCtrl.setPitchShift,
                            ),
                            if (studio.isKaraokeEnabled)
                              MechanicalRotaryKnob(
                                label: 'Vocal Cut',
                                valueText: '${(studio.vocalAttenuation * 100).round()}%',
                                value: studio.vocalAttenuation,
                                min: 0.0,
                                max: 1.0,
                                defaultValue: 0.85,
                                activeColor: coral,
                                size: 64,
                                onChanged: studioCtrl.setVocalAttenuation,
                              ),
                            if (studio.isReverbEnabled)
                              MechanicalRotaryKnob(
                                label: 'Reverb Mix',
                                valueText: '${(studio.reverbWetDryMix * 100).round()}%',
                                value: studio.reverbWetDryMix,
                                min: 0.0,
                                max: 1.0,
                                defaultValue: 0.35,
                                activeColor: teal,
                                size: 64,
                                onChanged: studioCtrl.setReverbMix,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 5. Creative DSP Switchboard
                MechanicalChassisCard(
                  accentColor: accent,
                  borderRadius: 16,
                  padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'HARDWARE DSP SWITCHBOARD',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.0,
                          color: MuxisColors.textMuted(isDark),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          MechanicalHardwareSwitch(
                            label: 'Slowed + Reverb',
                            icon: Icons.waves_rounded,
                            isOn: studio.isSlowedAndReverb,
                            activeColor: violet,
                            onTap: studioCtrl.toggleSlowedAndReverb,
                          ),
                          MechanicalHardwareSwitch(
                            label: 'Karaoke Cut',
                            icon: Icons.mic_off_rounded,
                            isOn: studio.isKaraokeEnabled,
                            activeColor: coral,
                            onTap: studioCtrl.toggleKaraoke,
                          ),
                          MechanicalHardwareSwitch(
                            label: 'Spatial Reverb',
                            icon: Icons.surround_sound_rounded,
                            isOn: studio.isReverbEnabled,
                            activeColor: teal,
                            onTap: studioCtrl.toggleReverb,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerRight,
                        child: MuxisButton(
                          label: 'Reset All DSP',
                          variant: MuxisButtonVariant.secondary,
                          height: 34,
                          onPressed: () {
                            eqCtrl.resetToFlat();
                            studioCtrl.resetAll();
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
