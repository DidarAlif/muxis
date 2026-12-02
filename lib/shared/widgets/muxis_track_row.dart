import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/muxis_colors.dart';
import '../../app/theme/muxis_typography.dart';
import '../../core/downloads/track_download_service.dart';
import '../models/track.dart';
import 'muxis_badge.dart';
import 'muxis_liquid_surface.dart';
import 'track_download_button.dart';

class MuxisTrackRow extends ConsumerStatefulWidget {
  final Track track;
  final int index;
  final bool isPlaying;
  final VoidCallback onTap;
  final VoidCallback? onFavoriteTap;
  final VoidCallback? onPlayNextTap;
  final VoidCallback? onAddToQueueTap;

  const MuxisTrackRow({
    super.key,
    required this.track,
    required this.index,
    this.isPlaying = false,
    required this.onTap,
    this.onFavoriteTap,
    this.onPlayNextTap,
    this.onAddToQueueTap,
  });

  @override
  ConsumerState<MuxisTrackRow> createState() => _MuxisTrackRowState();
}

class _MuxisTrackRowState extends ConsumerState<MuxisTrackRow> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return LayoutBuilder(
      builder: (context, constraints) {
        final rowWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;

        return MouseRegion(
          onEnter: (_) => setState(() => _isHovered = true),
          onExit: (_) => setState(() => _isHovered = false),
          child: MuxisLiquidSurface(
            onTap: widget.onTap,
            enableGlass: false,
            blurSigma: 0,
            borderRadius: 12,
            padding: EdgeInsets.symmetric(
              horizontal: rowWidth < 400 ? 10 : 16,
              vertical: 8,
            ),
            colorOverride: widget.isPlaying
                ? (isDark
                      ? MuxisColors.elevatedSurface.withOpacity(0.85)
                      : Colors.white.withOpacity(0.85))
                : (_isHovered
                      ? (isDark
                            ? MuxisColors.hoverSurface.withOpacity(0.50)
                            : Colors.white.withOpacity(0.55))
                      : Colors.transparent),
            borderOverride: widget.isPlaying
                ? Border.all(
                    color: MuxisColors.accent(isDark).withOpacity(0.45),
                    width: 1,
                  )
                : null,
            child: Row(
              children: [
                // Index or Playing Equalizer Indicator (hidden on narrow rows)
                if (rowWidth >= 500)
                  SizedBox(
                    width: 32,
                    child: widget.isPlaying
                        ? _buildEqualizerIndicator()
                        : Text(
                            '${widget.index + 1}',
                            style: MuxisTypography.timecode(isDark: isDark)
                                .copyWith(
                                  color: isDark
                                      ? MuxisColors.textMutedDark
                                      : MuxisColors.textMutedLight,
                                ),
                          ),
                  ),

            // Small Cover Thumbnail
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                gradient: isDark
                    ? null
                    : LinearGradient(
                        colors: [
                          MuxisColors.neonGreenLight.withOpacity(0.14),
                          MuxisColors.cyberTealLight.withOpacity(0.14),
                        ],
                      ),
                color: isDark ? MuxisColors.deepSpace : null,
              ),
              clipBehavior: Clip.antiAlias,
              child:
                  widget.track.artworkUrl != null &&
                      widget.track.artworkUrl!.isNotEmpty
                  ? Image.network(
                      widget.track.artworkUrl!,
                      width: 40,
                      height: 40,
                      cacheWidth: 96,
                      cacheHeight: 96,
                      gaplessPlayback: true,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Center(
                        child: Icon(
                          Icons.music_note_rounded,
                          size: 20,
                          color: widget.isPlaying
                              ? MuxisColors.accent(isDark)
                              : MuxisColors.textMuted(isDark),
                        ),
                      ),
                    )
                  : Center(
                      child: Icon(
                        Icons.music_note_rounded,
                        size: 20,
                        color: widget.isPlaying
                            ? MuxisColors.accent(isDark)
                            : MuxisColors.textMuted(isDark),
                      ),
                    ),
            ),
            const SizedBox(width: 14),

            // Title & Artist
            Expanded(
              flex: 4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MuxisTypography.trackTitle(isDark: isDark).copyWith(
                      color: widget.isPlaying
                          ? MuxisColors.accent(isDark)
                          : (isDark
                                ? MuxisColors.textPrimaryDark
                                : MuxisColors.textPrimaryLight),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MuxisTypography.artistSubtitle(isDark: isDark),
                  ),
                ],
              ),
            ),

            // Album Name (Hidden on narrow viewports)
            if (rowWidth >= 620)
              Expanded(
                flex: 3,
                child: Text(
                  widget.track.album,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MuxisTypography.caption(isDark: isDark),
                ),
              ),

            // Audio Format Badge (e.g. FLAC 24-bit) — wider rows only
            if (rowWidth >= 540 && widget.track.audioFormat != null)
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: MuxisBadge(label: widget.track.audioFormat!),
              ),

            // Favorite Heart Toggle
            IconButton(
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              padding: const EdgeInsets.all(6),
              icon: Icon(
                widget.track.isFavorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                size: 18,
                color: widget.track.isFavorite
                    ? MuxisColors.neonMagenta
                    : (_isHovered
                          ? (isDark
                                ? MuxisColors.textSecondaryDark
                                : MuxisColors.textSecondaryLight)
                          : Colors.transparent),
              ),
              onPressed: widget.onFavoriteTap,
            ),

            if (widget.track.source != MusicSource.radio)
              TrackDownloadButton(
                track: widget.track,
                iconSize: 18,
                buttonSize: 32,
              ),

            // Duration (hidden on ultra-narrow rows so title stays legible)
            if (rowWidth >= 380)
              SizedBox(
                width: 44,
                child: Text(
                  _formatDuration(widget.track.duration),
                  textAlign: TextAlign.end,
                  style: MuxisTypography.timecode(
                    isDark: isDark,
                    active: widget.isPlaying,
                  ),
                ),
              ),

            // Quick Context Menu Actions
            PopupMenuButton<String>(
              padding: const EdgeInsets.all(6),
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              icon: Icon(
                Icons.more_horiz_rounded,
                size: 18,
                color: _isHovered
                    ? (isDark
                          ? MuxisColors.textPrimaryDark
                          : MuxisColors.textPrimaryLight)
                    : Colors.transparent,
              ),
              color: isDark
                  ? MuxisColors.elevatedSurface
                  : MuxisColors.whiteSurface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              onSelected: (val) {
                if (val == 'play_next') widget.onPlayNextTap?.call();
                if (val == 'add_queue') widget.onAddToQueueTap?.call();
                if (val == 'download') {
                  ref.read(trackDownloadProvider.notifier).downloadTrack(
                    widget.track,
                  );
                }
              },
              itemBuilder: (context) => [
                if (widget.track.source != MusicSource.radio)
                  PopupMenuItem(
                    value: 'download',
                    child: Row(
                      children: [
                        Icon(
                          ref.read(trackDownloadProvider).isDownloaded(
                                widget.track,
                              )
                              ? Icons.download_done_rounded
                              : Icons.download_rounded,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          ref.read(trackDownloadProvider).isDownloaded(
                                widget.track,
                              )
                              ? 'Saved Offline'
                              : 'Download to Device',
                        ),
                      ],
                    ),
                  ),
                const PopupMenuItem(
                  value: 'play_next',
                  child: Row(
                    children: [
                      Icon(Icons.playlist_play_rounded, size: 18),
                      SizedBox(width: 10),
                      Text('Play Next'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'add_queue',
                  child: Row(
                    children: [
                      Icon(Icons.queue_music_rounded, size: 18),
                      SizedBox(width: 10),
                      Text('Add to Queue'),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
      },
    );
  }

  Widget _buildEqualizerIndicator() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _eqBar(14),
        const SizedBox(width: 2),
        _eqBar(20),
        const SizedBox(width: 2),
        _eqBar(10),
      ],
    );
  }

  Widget _eqBar(double height) {
    return Container(
      width: 3,
      height: height,
      decoration: BoxDecoration(
        color: MuxisColors.electricCyan,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}
