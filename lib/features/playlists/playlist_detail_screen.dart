import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/muxis_colors.dart';
import '../../app/theme/muxis_gradients.dart';
import '../../app/theme/muxis_typography.dart';
import '../../core/audio/audio_playback_service.dart';
import '../../core/downloads/track_download_service.dart';
import '../../shared/models/playlist.dart';
import '../../shared/models/track.dart';
import '../../shared/widgets/muxis_button.dart';
import '../../shared/widgets/muxis_scroll_view.dart';
import '../../shared/widgets/muxis_track_row.dart';

class PlaylistDetailScreen extends ConsumerWidget {
  final Playlist playlist;
  final VoidCallback onBack;

  const PlaylistDetailScreen({
    super.key,
    required this.playlist,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playingTrackId = ref.watch(
      playbackServiceProvider.select((s) => s.currentTrack?.id),
    );
    final isPlaying = ref.watch(
      playbackServiceProvider.select((s) => s.isPlaying),
    );
    final audioService = ref.read(playbackServiceProvider.notifier);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return MuxisScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Back Button
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.arrow_back_rounded, size: 18),
              label: const Text('Back'),
              onPressed: onBack,
            ),
          ),
          const SizedBox(height: 12),

          // Playlist Header
          LayoutBuilder(
            builder: (context, constraints) {
              final isCompact = constraints.maxWidth < 560;
              final coverSize = isCompact ? 132.0 : 180.0;
              final coverArt = Container(
                width: coverSize,
                height: coverSize,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: MuxisGradients.auroraSpectrum,
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x33000000),
                      blurRadius: 18,
                      offset: Offset(0, 6),
                    ),
                  ],
                ),
                child: Center(
                  child: Icon(
                    Icons.playlist_play_rounded,
                    size: isCompact ? 54 : 72,
                    color: Colors.white,
                  ),
                ),
              );

              final metadata = Column(
                crossAxisAlignment: isCompact
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  const Text(
                    'PLAYLIST',
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.5,
                      color: MuxisColors.electricCyan,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    playlist.title,
                    textAlign: isCompact ? TextAlign.center : TextAlign.start,
                    style: isCompact
                        ? MuxisTypography.pageTitle(isDark: isDark)
                        : MuxisTypography.displayHero(isDark: isDark),
                  ),
                  if (playlist.description != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      playlist.description!,
                      textAlign: isCompact ? TextAlign.center : TextAlign.start,
                      style: TextStyle(
                        fontSize: 13,
                        color: MuxisColors.textSecondary(isDark),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    '${playlist.trackCount} tracks • ${_formatDuration(playlist.totalDuration)}',
                    style: MuxisTypography.timecode(isDark: isDark),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: isCompact
                        ? WrapAlignment.center
                        : WrapAlignment.start,
                    children: [
                      MuxisButton(
                        label: 'Play',
                        icon: Icon(
                          Icons.play_arrow_rounded,
                          color: isDark ? Colors.black : Colors.white,
                        ),
                        variant: MuxisButtonVariant.primary,
                        height: isCompact ? 34 : 38,
                        onPressed: () {
                          if (playlist.tracks.isNotEmpty) {
                            audioService.playTrack(
                              playlist.tracks[0],
                              newQueue: playlist.tracks,
                            );
                          }
                        },
                      ),
                      MuxisButton(
                        label: 'Shuffle',
                        icon: const Icon(Icons.shuffle_rounded, size: 17),
                        variant: MuxisButtonVariant.secondary,
                        height: isCompact ? 34 : 38,
                        onPressed: () {
                          if (playlist.tracks.isNotEmpty) {
                            audioService.toggleShuffle();
                            audioService.playTrack(
                              playlist.tracks[0],
                              newQueue: playlist.tracks,
                            );
                          }
                        },
                      ),
                      if (playlist.tracks.any(
                        (t) => t.source != MusicSource.radio,
                      ))
                        MuxisButton(
                          label: 'Download All',
                          icon: const Icon(Icons.download_rounded, size: 17),
                          variant: MuxisButtonVariant.secondary,
                          height: isCompact ? 34 : 38,
                          onPressed: () {
                            ref
                                .read(trackDownloadProvider.notifier)
                                .downloadPlaylist(
                                  playlist.tracks,
                                  collectionName: playlist.title,
                                );
                          },
                        ),
                    ],
                  ),
                ],
              );

              if (isCompact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [coverArt, const SizedBox(height: 16), metadata],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  coverArt,
                  const SizedBox(width: 24),
                  Expanded(child: metadata),
                ],
              );
            },
          ),

          const SizedBox(height: 36),

          // Track Table
          ...List.generate(playlist.tracks.length, (i) {
            final track = playlist.tracks[i];
            return MuxisTrackRow(
              track: track,
              index: i,
              isPlaying: playingTrackId == track.id && isPlaying,
              onTap: () =>
                  audioService.playTrack(track, newQueue: playlist.tracks),
              onFavoriteTap: () => audioService.toggleFavoriteCurrentTrack(),
              onPlayNextTap: () =>
                  audioService.addToQueue(track, playNext: true),
              onAddToQueueTap: () => audioService.addToQueue(track),
            );
          }),
        ],
      ),
    );
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m min $s sec';
  }
}
