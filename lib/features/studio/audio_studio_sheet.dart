import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/audio_playback_service.dart';
import '../../core/audio/dsp/audio_telemetry.dart';
import '../../core/audio/dsp/equalizer_node.dart';
import '../../core/audio/dsp/vocal_remover.dart';
import '../../shared/widgets/muxis_scroll_view.dart';
import 'widgets/mechanical_eq_controls.dart';
import 'widgets/studio_console_sections.dart';

/// Desktop / Tablet Analog Studio Console Dialog matching Design #11 – Studio Console.
class AudioStudioSheet extends ConsumerStatefulWidget {
  const AudioStudioSheet({super.key});

  @override
  ConsumerState<AudioStudioSheet> createState() => _AudioStudioSheetState();
}

class _AudioStudioSheetState extends ConsumerState<AudioStudioSheet> {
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

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 920,
          maxHeight: MediaQuery.sizeOf(context).height * 0.92,
        ),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                StudioConsoleColors.cabinetTop,
                StudioConsoleColors.cabinetBottom,
              ],
            ),
            border: Border.all(
              color: StudioConsoleColors.bronzeBorder.withValues(alpha: 0.78),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.75),
                blurRadius: 42,
                offset: const Offset(0, 18),
              ),
              BoxShadow(
                color: StudioConsoleColors.amber.withValues(alpha: 0.14),
                blurRadius: 24,
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              StudioConsoleHeader(
                eq: eq,
                telemetry: telemetry,
                isMinimized: _isMinimized,
                onTogglePower: eqCtrl.toggleEnabled,
                onToggleMinimize: () =>
                    setState(() => _isMinimized = !_isMinimized),
                onClose: () => Navigator.of(context).pop(),
                onClearClip: telemetryCtrl.clearPeakClip,
              ),
              if (!_isMinimized) ...[
                const SizedBox(height: 12),
                Flexible(
                  child: MuxisScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        StereoAnalogVuBridge(
                          telemetry: telemetry,
                          isEnabled: eq.isEnabled,
                          height: 92,
                          onClearClip: telemetryCtrl.clearPeakClip,
                        ),
                        const SizedBox(height: 10),
                        HardwareAnalyzerDisplay(
                          bands: eq.bands,
                          isEnabled: eq.isEnabled,
                          comparisonSnapshot: eq.inactiveSlotSnapshot,
                          spectrumBins: telemetry.spectrumBins,
                          hasLiveFft: telemetry.hasLiveTelemetry,
                          height: 112,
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
                          knobSize: 64,
                          wrapLayout: MediaQuery.sizeOf(context).width < 680,
                        ),
                        const SizedBox(height: 10),
                        MechanicalChassisCard(
                          recessed: true,
                          borderRadius: 14,
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: StudioFaderBank(
                                  eq: eq,
                                  eqNotifier: eqCtrl,
                                  faderHeight: 140,
                                ),
                              ),
                              const SizedBox(width: 14),
                              StudioFxCommandDeck(
                                eqNotifier: eqCtrl,
                                studio: studio,
                                studioNotifier: studioCtrl,
                                caps: telemetry.capabilities,
                              ),
                            ],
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
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
