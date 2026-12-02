import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/muxis_colors.dart';
import '../../core/downloads/track_download_service.dart';
import '../models/track.dart';

/// Shows a crisp download / progress / saved-offline status button for any
/// non-radio track across rows, bars, and full-screen player controls.
class TrackDownloadButton extends ConsumerWidget {
  final Track track;
  final double iconSize;
  final double buttonSize;
  final Color? idleColor;
  final Color? completedColor;

  const TrackDownloadButton({
    super.key,
    required this.track,
    this.iconSize = 19,
    this.buttonSize = 32,
    this.idleColor,
    this.completedColor,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (track.source == MusicSource.radio) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final item = ref.watch(
      trackDownloadProvider.select((s) => s.items[track.id]),
    );
    final isOffline = ref.watch(
      trackDownloadProvider.select((s) => s.isDownloaded(track)),
    );

    if (item?.status == TrackDownloadStatus.downloading) {
      final pct = item?.progress;
      return SizedBox(
        width: buttonSize,
        height: buttonSize,
        child: Tooltip(
          message: pct != null
              ? 'Downloading ${(pct * 100).round()}%...'
              : 'Downloading to device...',
          child: Center(
            child: SizedBox(
              width: iconSize - 2,
              height: iconSize - 2,
              child: CircularProgressIndicator(
                value: pct,
                strokeWidth: 2,
                color: MuxisColors.accent(isDark),
              ),
            ),
          ),
        ),
      );
    }

    final doneColor = completedColor ?? MuxisColors.teal(isDark);
    final baseColor = idleColor ?? MuxisColors.textMuted(isDark);

    return SizedBox(
      width: buttonSize,
      height: buttonSize,
      child: IconButton(
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: BoxConstraints(
          minWidth: buttonSize,
          minHeight: buttonSize,
        ),
        icon: Icon(
          isOffline ? Icons.download_done_rounded : Icons.download_rounded,
          size: iconSize,
          color: isOffline ? doneColor : baseColor,
        ),
        tooltip: isOffline ? 'Saved on this device' : 'Download to Device',
        onPressed: () {
          ref.read(trackDownloadProvider.notifier).downloadTrack(track);
        },
      ),
    );
  }
}

/// Shared SnackBar presenter for download progress/completion feedback.
void showTrackDownloadSnackBar(
  BuildContext context, {
  required String message,
  required bool isError,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: isError ? 4 : 3),
        backgroundColor: isError
            ? const Color(0xFF3E1922)
            : const Color(0xFF15292E),
      ),
    );
}
