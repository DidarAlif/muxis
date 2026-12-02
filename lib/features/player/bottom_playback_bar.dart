import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/muxis_colors.dart';
import '../../app/theme/muxis_gradients.dart';
import '../../app/theme/muxis_shadows.dart';
import '../../app/theme/muxis_typography.dart';
import '../../core/audio/audio_playback_service.dart';
import '../../core/audio/playback_state.dart';
import '../../shared/models/track.dart';
import '../../shared/widgets/muxis_slider.dart';
import '../../shared/widgets/track_download_button.dart';

class BottomPlaybackBar extends ConsumerWidget {
  final VoidCallback onExpandNowPlaying;
  final VoidCallback onToggleRightDrawer;
  final VoidCallback onOpenAudioStudio;
  final VoidCallback? onEnterMiniPlayer;
  final bool isLyricsActive;
  final bool isQueueActive;

  const BottomPlaybackBar({
    super.key,
    required this.onExpandNowPlaying,
    required this.onToggleRightDrawer,
    required this.onOpenAudioStudio,
    this.onEnterMiniPlayer,
    this.isLyricsActive = false,
    this.isQueueActive = false,
  });

  Color _resolveSourceAccent(Track? track, bool isDark) {
    if (track == null) return MuxisColors.accent(isDark);
    switch (track.source) {
      case MusicSource.spotify:
        return MuxisColors.spotifyGreen;
      case MusicSource.youtube:
        return MuxisColors.youtubeRed;
      case MusicSource.soundcloud:
        return MuxisColors.soundcloudOrange;
      case MusicSource.radio:
        return MuxisColors.cyberTeal;
      default:
        return MuxisColors.accent(isDark);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackServiceProvider);
    final audioService = ref.read(playbackServiceProvider.notifier);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final track = playback.currentTrack;
    final accent = _resolveSourceAccent(track, isDark);
    final secondary = MuxisColors.teal(isDark);
    final effectiveVol = playback.isMuted ? 0.0 : playback.volume;

    return LayoutBuilder(
      builder: (context, constraints) {
        final barWidth = constraints.maxWidth;
        final isCompactBar = barWidth < 1080;
        final horizPad = isCompactBar ? 16.0 : 22.0;
        final volWidth = isCompactBar ? 62.0 : 84.0;

        return ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
            child: Container(
              height: 92,
              decoration: BoxDecoration(
                color: isDark
                    ? MuxisColors.background(true).withOpacity(0.84)
                    : MuxisColors.surface(false).withOpacity(0.88),
                border: Border(
                  top: BorderSide(
                    color: accent.withOpacity(isDark ? 0.24 : 0.28),
                    width: 1.0,
                  ),
                ),
                boxShadow: isDark
                    ? MuxisShadows.playbackBarDark
                    : MuxisShadows.playbackBarLight,
              ),
              child: Stack(
                children: [
                  // Subtle ambient aurora glow under the left track bay
                  Positioned(
                    left: -30,
                    top: -28,
                    child: IgnorePointer(
                      child: Container(
                        width: 240,
                        height: 120,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              accent.withOpacity(isDark ? 0.16 : 0.12),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: horizPad,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        // Left: Current Track Artwork, Title, Artist & Favorite
                        Expanded(
                          flex: 3,
                          child: Row(
                            children: [
                              GestureDetector(
                                onTap: onExpandNowPlaying,
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: Container(
                                    width: 54,
                                    height: 54,
                                    padding: const EdgeInsets.all(1.5),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(13),
                                      gradient: LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          accent.withOpacity(
                                            playback.isPlaying ? 0.85 : 0.45,
                                          ),
                                          secondary.withOpacity(0.50),
                                        ],
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: accent.withOpacity(
                                            playback.isPlaying ? 0.30 : 0.12,
                                          ),
                                          blurRadius: 12,
                                          offset: const Offset(0, 3),
                                        ),
                                      ],
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(11.5),
                                      child: track?.artworkUrl != null &&
                                              track!.artworkUrl!.isNotEmpty
                                          ? Image.network(
                                              track.artworkUrl!,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, __, ___) =>
                                                  _artPlaceholder(isDark),
                                            )
                                          : _artPlaceholder(
                                              isDark,
                                              isEmpty: track == null,
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: onExpandNowPlaying,
                                  child: MouseRegion(
                                    cursor: SystemMouseCursors.click,
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          track?.title ?? 'No track playing',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13.8,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: -0.15,
                                            color: isDark
                                                ? MuxisColors.textPrimaryDark
                                                : MuxisColors.textPrimaryLight,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          track?.artist ??
                                              'Select a track to start listening',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                            color: isDark
                                                ? MuxisColors.textSecondaryDark
                                                : MuxisColors
                                                      .textSecondaryLight,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              if (track != null)
                                _DockIconBtn(
                                  icon: track.isFavorite
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  tooltip: track.isFavorite
                                      ? 'Remove from Favorites'
                                      : 'Save to Favorites',
                                  color: track.isFavorite
                                      ? MuxisColors.neonMagenta
                                      : MuxisColors.textSecondary(isDark),
                                  onPressed:
                                      audioService.toggleFavoriteCurrentTrack,
                                ),
                              if (track != null &&
                                  track.source != MusicSource.radio)
                                TrackDownloadButton(
                                  track: track,
                                  iconSize: 18,
                                  buttonSize: 32,
                                  idleColor: MuxisColors.textSecondary(isDark),
                                ),
                            ],
                          ),
                        ),

                        const SizedBox(width: 10),

                        // Center: Primary Playback Controls & Waving Rope Progress Scrubber
                        Expanded(
                          flex: 5,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  _DockIconBtn(
                                    icon: Icons.shuffle_rounded,
                                    size: 17,
                                    tooltip: 'Shuffle',
                                    color: playback.isShuffle
                                        ? accent
                                        : MuxisColors.textSecondary(isDark),
                                    isActive: playback.isShuffle,
                                    accentColor: accent,
                                    onPressed: audioService.toggleShuffle,
                                  ),
                                  const SizedBox(width: 4),
                                  _DockIconBtn(
                                    icon: Icons.skip_previous_rounded,
                                    size: 23,
                                    tooltip: 'Previous (Ctrl + Left)',
                                    color: MuxisColors.textPrimary(isDark),
                                    onPressed: audioService.playPrevious,
                                  ),
                                  const SizedBox(width: 10),
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: audioService.togglePlay,
                                    child: MouseRegion(
                                      cursor: SystemMouseCursors.click,
                                      child: Container(
                                        width: 42,
                                        height: 42,
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                            colors: [accent, secondary],
                                          ),
                                          shape: BoxShape.circle,
                                          boxShadow: [
                                            BoxShadow(
                                              color: accent.withOpacity(
                                                playback.isPlaying ? 0.45 : 0.24,
                                              ),
                                              blurRadius: 16,
                                              spreadRadius: 0.5,
                                            ),
                                          ],
                                        ),
                                        child: Center(
                                          child: playback.isLoading
                                              ? SizedBox(
                                                  width: 18,
                                                  height: 18,
                                                  child: CircularProgressIndicator(
                                                    strokeWidth: 2.2,
                                                    color:
                                                        accent.computeLuminance() >
                                                            0.44
                                                        ? Colors.black
                                                        : Colors.white,
                                                  ),
                                                )
                                              : Icon(
                                                  playback.isPlaying
                                                      ? Icons.pause_rounded
                                                      : Icons
                                                            .play_arrow_rounded,
                                                  color:
                                                      accent.computeLuminance() >
                                                          0.44
                                                      ? Colors.black
                                                      : Colors.white,
                                                  size: 25,
                                                ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  _DockIconBtn(
                                    icon: Icons.skip_next_rounded,
                                    size: 23,
                                    tooltip: 'Next (Ctrl + Right)',
                                    color: MuxisColors.textPrimary(isDark),
                                    onPressed: audioService.playNext,
                                  ),
                                  const SizedBox(width: 4),
                                  _DockIconBtn(
                                    icon:
                                        playback.repeatMode == RepeatMode.one
                                        ? Icons.repeat_one_rounded
                                        : Icons.repeat_rounded,
                                    size: 17,
                                    tooltip:
                                        'Repeat: ${playback.repeatMode.name}',
                                    color:
                                        playback.repeatMode != RepeatMode.off
                                        ? accent
                                        : MuxisColors.textSecondary(isDark),
                                    isActive:
                                        playback.repeatMode != RepeatMode.off,
                                    accentColor: accent,
                                    onPressed: audioService.cycleRepeatMode,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  Text(
                                    _formatDuration(playback.position),
                                    style: MuxisTypography.timecode(
                                      isDark: isDark,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: MuxisWaveProgressBar(
                                      value: playback.progressFraction,
                                      bufferedValue: playback.bufferedFraction,
                                      isPlaying: playback.isPlaying,
                                      accentColor: accent,
                                      secondaryColor: secondary,
                                      height: 18,
                                      onChanged: (fraction) {
                                        final targetMs =
                                            (fraction *
                                                    playback
                                                        .duration
                                                        .inMilliseconds)
                                                .toInt();
                                        audioService.seek(
                                          Duration(milliseconds: targetMs),
                                        );
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    _formatDuration(playback.duration),
                                    style: MuxisTypography.timecode(
                                      isDark: isDark,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(width: 10),

                        // Right: Utility Pill, Compact Volume Bar & Prominent Fullscreen / Mini-Player Controls
                        Expanded(
                          flex: 4,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              // Glass Utility Capsule (Lyrics, Queue, Studio)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? Colors.white.withOpacity(0.06)
                                      : Colors.black.withOpacity(0.045),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: Colors.white.withOpacity(
                                      isDark ? 0.10 : 0.70,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _DockIconBtn(
                                      icon: Icons.lyrics_rounded,
                                      size: 17,
                                      tooltip: 'Synchronized Lyrics',
                                      color: isLyricsActive
                                          ? accent
                                          : MuxisColors.textSecondary(isDark),
                                      isActive: isLyricsActive,
                                      accentColor: accent,
                                      onPressed: onToggleRightDrawer,
                                    ),
                                    _DockIconBtn(
                                      icon: Icons.queue_music_rounded,
                                      size: 17,
                                      tooltip: 'Play Queue',
                                      color: isQueueActive
                                          ? accent
                                          : MuxisColors.textSecondary(isDark),
                                      isActive: isQueueActive,
                                      accentColor: accent,
                                      onPressed: onToggleRightDrawer,
                                    ),
                                    _DockIconBtn(
                                      icon: Icons.tune_rounded,
                                      size: 17,
                                      tooltip: 'Audio Studio & Effects',
                                      color: MuxisColors.textSecondary(isDark),
                                      onPressed: onOpenAudioStudio,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),

                              // Mute + Compact Responsive Volume Slider
                              _DockIconBtn(
                                icon:
                                    playback.isMuted || effectiveVol == 0
                                    ? Icons.volume_off_rounded
                                    : (effectiveVol < 0.5
                                          ? Icons.volume_down_rounded
                                          : Icons.volume_up_rounded),
                                size: 18,
                                tooltip: playback.isMuted ? 'Unmute' : 'Mute',
                                color: playback.isMuted
                                    ? MuxisColors.textMuted(isDark)
                                    : MuxisColors.textSecondary(isDark),
                                onPressed: audioService.toggleMute,
                              ),
                              SizedBox(
                                width: volWidth,
                                child: MuxisSlider(
                                  value: effectiveVol,
                                  accentColor: accent,
                                  height: 18,
                                  onChanged: audioService.setVolume,
                                ),
                              ),
                              const SizedBox(width: 6),

                              // Window Mode Capsule: Mini-Player + Fullscreen Stage Expand
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: accent.withOpacity(
                                    isDark ? 0.14 : 0.11,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: accent.withOpacity(
                                      isDark ? 0.34 : 0.30,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (onEnterMiniPlayer != null)
                                      _DockIconBtn(
                                        icon: Icons
                                            .picture_in_picture_alt_rounded,
                                        size: 16.5,
                                        tooltip: 'Floating Mini-Player',
                                        color: MuxisColors.textPrimary(isDark),
                                        onPressed: onEnterMiniPlayer!,
                                      ),
                                    _DockIconBtn(
                                      icon: Icons.open_in_full_rounded,
                                      size: 16.5,
                                      tooltip: 'Full Screen Aurora Player',
                                      color: accent,
                                      onPressed: onExpandNowPlaying,
                                    ),
                                  ],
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
            ),
          ),
        );
      },
    );
  }

  Widget _artPlaceholder(bool isDark, {bool isEmpty = false}) {
    if (isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(10),
        child: Image.asset(
          'assets/brand/muxis_mark.png',
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
        ),
      );
    }
    return Container(
      decoration: const BoxDecoration(gradient: MuxisGradients.prismaticPrimary),
      child: Center(
        child: Icon(
          Icons.music_note_rounded,
          color: isDark ? Colors.black : Colors.white,
          size: 26,
        ),
      ),
    );
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

class _DockIconBtn extends StatelessWidget {
  final IconData icon;
  final double size;
  final String tooltip;
  final Color color;
  final bool isActive;
  final Color? accentColor;
  final VoidCallback onPressed;

  const _DockIconBtn({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onPressed,
    this.size = 19,
    this.isActive = false,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final btn = IconButton(
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 30, height: 30),
      icon: Icon(icon, size: size, color: color),
      tooltip: tooltip,
      onPressed: onPressed,
    );
    if (!isActive || accentColor == null) return btn;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: accentColor!.withOpacity(0.16),
        borderRadius: BorderRadius.circular(8),
      ),
      child: btn,
    );
  }
}
