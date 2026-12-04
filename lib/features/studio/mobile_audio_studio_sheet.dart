import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/audio_playback_service.dart';
import '../../core/audio/dsp/audio_telemetry.dart';
import '../../core/audio/dsp/equalizer_node.dart';
import '../../core/audio/dsp/vocal_remover.dart';
import 'widgets/mechanical_eq_controls.dart';
import 'widgets/studio_console_sections.dart';

/// Mobile Analog Studio Console Bottom Sheet matching Design #11 – Studio Console.
class MobileAudioStudioSheet extends ConsumerStatefulWidget {
  const MobileAudioStudioSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const FractionallySizedBox(
        heightFactor: 0.92,
        child: MobileAudioStudioSheet(),
      ),
    );
  }

  @override
  ConsumerState<MobileAudioStudioSheet> createState() =>
      _MobileAudioStudioSheetState();
}

class _MobileAudioStudioSheetState
    extends ConsumerState<MobileAudioStudioSheet> {
  late final AudioPlaybackService _playbackCtrl;
  bool _isMinimized = false;
  bool _showAdvanced = false;

  @override
  void initState() {
    super.initState();
    _playbackCtrl = ref.read(playbackServiceProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _playbackCtrl.setStudioConsoleMonitoring(true);
      }
    });
  }

  @override
  void dispose() {
    _playbackCtrl.setStudioConsoleMonitoring(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final eq = ref.watch(equalizerProvider);
    final eqCtrl = ref.read(equalizerProvider.notifier);
    final studio = ref.watch(audioStudioProvider);
    final studioCtrl = ref.read(audioStudioProvider.notifier);
    final telemetry = ref.watch(audioTelemetryProvider);
    final telemetryCtrl = ref.read(audioTelemetryProvider.notifier);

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
        mainAxisSize: _isMinimized ? MainAxisSize.min : MainAxisSize.max,
        children: [
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 8),
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: StudioConsoleColors.bronzeBorder.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: StudioConsoleHeader(
              eq: eq,
              telemetry: telemetry,
              isMinimized: _isMinimized,
              compact: true,
              onTogglePower: eqCtrl.toggleEnabled,
              onToggleMinimize: () =>
                  setState(() => _isMinimized = !_isMinimized),
              onClose: () => Navigator.of(context).pop(),
              onClearClip: telemetryCtrl.clearPeakClip,
            ),
          ),
          const SizedBox(height: 8),
          if (!_isMinimized)
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  14,
                  2,
                  14,
                  18 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  StereoAnalogVuBridge(
                    telemetry: telemetry,
                    isEnabled: eq.isEnabled,
                    height: 82,
                    onClearClip: telemetryCtrl.clearPeakClip,
                  ),
                  const SizedBox(height: 10),
                  HardwareAnalyzerDisplay(
                    bands: eq.bands,
                    isEnabled: eq.isEnabled,
                    comparisonSnapshot: eq.inactiveSlotSnapshot,
                    spectrumBins: telemetry.spectrumBins,
                    hasLiveFft: telemetry.hasLiveTelemetry,
                    height: 98,
                    preampDb: eq.preampGainDb,
                    bassBoost: eq.bassBoost,
                    trebleBoost: eq.trebleBoost,
                  ),
                  const SizedBox(height: 10),
                  StudioActionToolbar(
                    eq: eq,
                    eqNotifier: eqCtrl,
                    studioNotifier: studioCtrl,
                    telemetry: telemetry,
                    showAdvanced: _showAdvanced,
                    onToggleAdvanced: () =>
                        setState(() => _showAdvanced = !_showAdvanced),
                  ),
                  const SizedBox(height: 10),
                  StudioKnobRack(
                    eq: eq,
                    eqNotifier: eqCtrl,
                    studio: studio,
                    studioNotifier: studioCtrl,
                    caps: telemetry.capabilities,
                    knobSize: 58,
                    wrapLayout: true,
                  ),
                  const SizedBox(height: 10),
                  MechanicalChassisCard(
                    recessed: true,
                    borderRadius: 14,
                    padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
                    child: StudioFaderBank(
                      eq: eq,
                      eqNotifier: eqCtrl,
                      faderHeight: 130,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Center(
                    child: StudioFxCommandDeck(
                      eqNotifier: eqCtrl,
                      studio: studio,
                      studioNotifier: studioCtrl,
                      caps: telemetry.capabilities,
                      horizontalGrid: true,
                    ),
                  ),
                  if (_showAdvanced) ...[
                    const SizedBox(height: 10),
                    StudioAdvancedDrawer(
                      eq: eq,
                      eqNotifier: eqCtrl,
                      studio: studio,
                      studioNotifier: studioCtrl,
                      telemetry: telemetry,
                      onEnableAndroidVuTap:
                          _playbackCtrl.enableAndroidVisualizerTap,
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
