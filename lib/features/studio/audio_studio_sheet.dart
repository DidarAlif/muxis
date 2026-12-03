import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/muxis_colors.dart';
import '../../app/theme/muxis_typography.dart';
import '../../core/audio/audio_playback_service.dart';
import '../../core/audio/dsp/equalizer_node.dart';
import '../../core/audio/dsp/vocal_remover.dart';
import '../../shared/widgets/muxis_button.dart';
import '../../shared/widgets/muxis_scroll_view.dart';
import 'widgets/mechanical_eq_controls.dart';

class AudioStudioSheet extends ConsumerStatefulWidget {
  const AudioStudioSheet({super.key});

  @override
  ConsumerState<AudioStudioSheet> createState() => _AudioStudioSheetState();
}

class _AudioStudioSheetState extends ConsumerState<AudioStudioSheet>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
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
    if (isPlaying && !_animController.isAnimating) {
      _animController.repeat();
    } else if (!isPlaying && _animController.isAnimating) {
      _animController.stop();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = MuxisColors.accent(isDark);
    final teal = MuxisColors.teal(isDark);
    final violet = MuxisColors.violet(isDark);
    final coral = MuxisColors.coral(isDark);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 850, maxHeight: 750),
        child: MechanicalChassisCard(
          accentColor: accent,
          borderRadius: 22,
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Console Rack Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0A0E16),
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: eq.isEnabled
                                  ? accent.withValues(alpha: 0.55)
                                  : Colors.grey.withValues(alpha: 0.35),
                            ),
                            boxShadow: [
                              if (eq.isEnabled)
                                BoxShadow(
                                  color: accent.withValues(alpha: 0.25),
                                  blurRadius: 12,
                                ),
                            ],
                          ),
                          child: Icon(
                            Icons.tune_rounded,
                            size: 22,
                            color: eq.isEnabled ? accent : Colors.grey,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    'MUXIS MASTERING DSP CONSOLE',
                                    style: MuxisTypography.sectionHeading(
                                      isDark: isDark,
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF070A0F),
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(
                                        color: eq.isEnabled
                                            ? accent.withValues(alpha: 0.55)
                                            : Colors.grey.withValues(alpha: 0.35),
                                      ),
                                    ),
                                    child: Text(
                                      eq.isEnabled ? 'ONLINE' : 'BYPASS',
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.0,
                                        color: eq.isEnabled
                                            ? accent
                                            : Colors.grey,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                '10-Band Tactile Mixer • Analog Rotary Drives • Real-Time Pitch & Space DSP',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: MuxisColors.textMuted(isDark),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  MechanicalHardwareSwitch(
                    label: eq.isEnabled ? 'DSP ON' : 'BYPASSED',
                    icon: Icons.power_settings_new_rounded,
                    isOn: eq.isEnabled,
                    activeColor: accent,
                    onTap: eqNotifier.toggleEnabled,
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              Expanded(
                child: MuxisScrollView(
                  padding: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1. Hardware OLED Frequency Response Bezel
                      AnimatedBuilder(
                        animation: _animController,
                        builder: (context, _) {
                          return HardwareAnalyzerDisplay(
                            bands: eq.bands,
                            isEnabled: eq.isEnabled,
                            isPlaying: isPlaying,
                            animPhase: _animController.value,
                            activeColor: accent,
                            height: 116,
                          );
                        },
                      ),
                      const SizedBox(height: 14),

                      // 2. Acoustic Preset Push-Button Bank
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'SOUND BANK PRESETS',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.1,
                              color: accent,
                            ),
                          ),
                          TextButton.icon(
                            onPressed: eqNotifier.resetToFlat,
                            icon: const Icon(Icons.horizontal_rule_rounded, size: 15),
                            label: const Text('Zero All Bands'),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      MechanicalPresetStrip(
                        activePreset: eq.activePreset,
                        activeColor: accent,
                        onSelect: eqNotifier.applyPreset,
                      ),
                      const SizedBox(height: 14),

                      // 3. 10-Band Vertical Hardware Channel Faders
                      MechanicalChassisCard(
                        accentColor: accent,
                        borderRadius: 16,
                        padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    '10-CHANNEL PARAMETRIC FADER BANK',
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.1,
                                      color: MuxisColors.textMuted(isDark),
                                    ),
                                  ),
                                  Text(
                                    'Drag fader or double-tap for 0.0 dB',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: MuxisColors.textMuted(isDark),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final canFitRow = constraints.maxWidth >= 530;
                                if (canFitRow) {
                                  return Row(
                                    children: List.generate(eq.bands.length, (i) {
                                      final band = eq.bands[i];
                                      return Expanded(
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 2.5),
                                          child: MechanicalChannelFader(
                                            freqLabel: formatEqFreqLabel(band.frequencyHz),
                                            gainDb: band.gainDb,
                                            enabled: eq.isEnabled,
                                            activeColor: accent,
                                            faderHeight: 148,
                                            onChanged: (v) => eqNotifier.setBandGain(i, v),
                                          ),
                                        ),
                                      );
                                    }),
                                  );
                                }
                                return SizedBox(
                                  height: 214,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: eq.bands.length,
                                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                                    itemBuilder: (_, i) {
                                      final band = eq.bands[i];
                                      return SizedBox(
                                        width: 54,
                                        child: MechanicalChannelFader(
                                          freqLabel: formatEqFreqLabel(band.frequencyHz),
                                          gainDb: band.gainDb,
                                          enabled: eq.isEnabled,
                                          activeColor: accent,
                                          faderHeight: 148,
                                          onChanged: (v) => eqNotifier.setBandGain(i, v),
                                        ),
                                      );
                                    },
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // 4. Tactile Rotary Potentiometer Deck (Drives, Spatial, Time & Pitch)
                      MechanicalChassisCard(
                        accentColor: accent,
                        borderRadius: 16,
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'ANALOG DRIVE & TIME MODULATION POTENTIOMETERS',
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.1,
                                    color: accent,
                                  ),
                                ),
                                Text(
                                  'Drag vertically • Scroll wheel • Double-tap reset',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: MuxisColors.textMuted(isDark),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Center(
                              child: Wrap(
                                alignment: WrapAlignment.spaceEvenly,
                                spacing: 22,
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
                                    onChanged: eqNotifier.setBassBoost,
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
                                    onChanged: eqNotifier.setTrebleBoost,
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
                                    activeColor: coral,
                                    enabled: eq.isEnabled,
                                    onChanged: eqNotifier.setPreampGain,
                                  ),
                                  MechanicalRotaryKnob(
                                    label: 'Speed',
                                    valueText: '${studio.playbackSpeed.toStringAsFixed(2)}x',
                                    value: studio.playbackSpeed,
                                    min: 0.5,
                                    max: 2.0,
                                    defaultValue: 1.0,
                                    activeColor: accent,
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
                                    activeColor: coral,
                                    onChanged: studioNotifier.setPitchShift,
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
                                      onChanged: studioNotifier.setVocalAttenuation,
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
                                      onChanged: studioNotifier.setReverbMix,
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                            Divider(
                              height: 1,
                              color: Colors.white.withValues(alpha: isDark ? 0.08 : 0.3),
                            ),
                            const SizedBox(height: 12),
                            // Hardware Rocker Switches + Factory Reset
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                MechanicalHardwareSwitch(
                                  label: 'Slowed + Reverb',
                                  icon: Icons.waves_rounded,
                                  isOn: studio.isSlowedAndReverb,
                                  activeColor: violet,
                                  onTap: studioNotifier.toggleSlowedAndReverb,
                                ),
                                MechanicalHardwareSwitch(
                                  label: 'Karaoke / Vocal Cut',
                                  icon: Icons.mic_off_rounded,
                                  isOn: studio.isKaraokeEnabled,
                                  activeColor: coral,
                                  onTap: studioNotifier.toggleKaraoke,
                                ),
                                MechanicalHardwareSwitch(
                                  label: 'Spatial Reverb',
                                  icon: Icons.surround_sound_rounded,
                                  isOn: studio.isReverbEnabled,
                                  activeColor: teal,
                                  onTap: studioNotifier.toggleReverb,
                                ),
                                MuxisButton(
                                  label: 'Reset All DSP',
                                  variant: MuxisButtonVariant.secondary,
                                  height: 36,
                                  onPressed: () {
                                    eqNotifier.resetToFlat();
                                    studioNotifier.resetAll();
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
