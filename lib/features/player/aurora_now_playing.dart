import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/muxis_colors.dart';
import '../../app/theme/muxis_gradients.dart';
import '../../app/theme/muxis_shadows.dart';
import '../../app/theme/muxis_typography.dart';
import '../../core/audio/audio_playback_service.dart';
import '../../core/audio/dsp/equalizer_node.dart';
import '../../core/audio/playback_state.dart';
import '../../core/downloads/track_download_service.dart';
import '../../core/lyrics/lyrics_service.dart';
import '../../shared/models/lyrics_line.dart';
import '../../shared/models/track.dart';
import '../../shared/widgets/muxis_slider.dart';
import '../../shared/widgets/track_download_button.dart';
import 'audio_visualizer.dart';
import 'right_drawer_panel.dart';
import 'synced_lyrics_view.dart';

class AuroraNowPlaying extends ConsumerStatefulWidget {
  final VoidCallback onClose;
  final VoidCallback? onOpenAudioStudio;
  final VoidCallback? onEnterMiniPlayer;

  const AuroraNowPlaying({
    super.key,
    required this.onClose,
    this.onOpenAudioStudio,
    this.onEnterMiniPlayer,
  });

  @override
  ConsumerState<AuroraNowPlaying> createState() => _AuroraNowPlayingState();
}

class _AuroraNowPlayingState extends ConsumerState<AuroraNowPlaying>
    with SingleTickerProviderStateMixin {
  bool _showLyrics = true;
  bool _loadingLyrics = false;
  String? _loadedTrackId;
  List<LyricsLine> _lyrics = const [];
  late final AnimationController _ambientCtrl;

  @override
  void initState() {
    super.initState();
    _ambientCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat(reverse: true);
    final track = ref.read(playbackServiceProvider).currentTrack;
    if (track != null) {
      _loadLyricsForTrack(track);
    }
  }

  @override
  void dispose() {
    _ambientCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadLyricsForTrack(Track? track) async {
    final targetId = track?.id;
    _loadedTrackId = targetId;

    if (track == null) {
      if (mounted) {
        setState(() {
          _lyrics = const [];
          _loadingLyrics = false;
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _lyrics = const [];
        _loadingLyrics = true;
      });
    }

    final lyrics = await ref.read(lyricsServiceProvider).fetchLyrics(track);
    if (!mounted || _loadedTrackId != targetId) return;

    setState(() {
      _lyrics = lyrics;
      _loadingLyrics = false;
    });
  }

  Color _resolveStageAccent(Track? track, bool isDark) {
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

  String _resolveSourceTag(Track? track) {
    if (track == null) return 'MUXIS AUDIO';
    switch (track.source) {
      case MusicSource.spotify:
        return 'SPOTIFY BRIDGE';
      case MusicSource.youtube:
        return 'YOUTUBE MUSIC';
      case MusicSource.soundcloud:
        return 'SOUNDCLOUD';
      case MusicSource.radio:
        return 'LIVE RADIO';
      case MusicSource.local:
        return track.audioFormat?.toUpperCase() ?? 'LOSSLESS LOCAL';
      case MusicSource.publicDomain:
        return 'OPEN ARCHIVE';
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(
      playbackServiceProvider.select(
        (s) => (
          track: s.currentTrack,
          isPlaying: s.isPlaying,
          isLoading: s.isLoading,
          isShuffle: s.isShuffle,
          repeatMode: s.repeatMode,
          volume: s.volume,
          isMuted: s.isMuted,
          queueCount: s.queue.length,
          currentIndex: s.currentIndex,
        ),
      ),
    );
    final eq = ref.watch(equalizerProvider);
    final audioService = ref.read(playbackServiceProvider.notifier);
    final track = meta.track;
    final playback = PlaybackState(
      currentTrack: track,
      isPlaying: meta.isPlaying,
      isLoading: meta.isLoading,
      isShuffle: meta.isShuffle,
      repeatMode: meta.repeatMode,
      volume: meta.volume,
      isMuted: meta.isMuted,
      currentIndex: meta.currentIndex,
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMobilePerf =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);

    if (meta.isPlaying && !_ambientCtrl.isAnimating) {
      _ambientCtrl.repeat(reverse: true);
    } else if (!meta.isPlaying && _ambientCtrl.isAnimating) {
      _ambientCtrl.stop();
    }

    ref.listen<String?>(
      playbackServiceProvider.select((s) => s.currentTrack?.id),
      (prevId, nextId) {
        if (prevId != nextId) {
          _loadLyricsForTrack(ref.read(playbackServiceProvider).currentTrack);
        }
      },
    );
    ref.listen<int>(
      trackDownloadProvider.select((s) => s.noticeVersion),
      (prev, next) {
        if (prev == next) return;
        final dlState = ref.read(trackDownloadProvider);
        final msg = dlState.statusNotice;
        if (msg == null || msg.isEmpty) return;
        showTrackDownloadSnackBar(
          context,
          message: msg,
          isError: dlState.noticeIsError,
        );
      },
    );

    final hasLyrics = _lyrics.isNotEmpty;
    final showLyricsPane = hasLyrics && _showLyrics;
    final accent = MuxisColors.accent(isDark);
    final stageAccent = _resolveStageAccent(track, isDark);
    final stageSecondary = MuxisColors.teal(isDark);
    final stageViolet = MuxisColors.violet(isDark);
    final textPrimary = isDark
        ? MuxisColors.textPrimaryDark
        : MuxisColors.textPrimaryLight;
    final textSecondary = isDark
        ? MuxisColors.textSecondaryDark
        : MuxisColors.textSecondaryLight;
    final textMuted = isDark
        ? MuxisColors.textMutedDark
        : MuxisColors.textMutedLight;
    final bandGains = eq.isEnabled
        ? eq.bands.map((b) => b.gainDb).toList()
        : null;
    final effectiveVolume = playback.isMuted ? 0.0 : playback.volume;
    final isRadio = track?.source == MusicSource.radio;

    return Scaffold(
      backgroundColor: isDark ? MuxisColors.obsidian : MuxisColors.porcelain,
      body: Stack(
        children: [
          // Multi-layer Aurora Ambient Mesh Backdrop (aligned for Light & Dark)
          Positioned.fill(
            child: Container(
              decoration: isDark
                  ? MuxisGradients.darkAmbientBackground()
                  : MuxisGradients.lightAmbientBackground(),
            ),
          ),
          // Blurred album-art atmospheric color wash (downsampled & RepaintBoundary isolated for smooth mobile FPS)
          if (track?.artworkUrl != null && track!.artworkUrl!.isNotEmpty)
            Positioned.fill(
              child: RepaintBoundary(
                child: IgnorePointer(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 550),
                    child: SizedBox.expand(
                      key: ValueKey(track.artworkUrl),
                      child: Opacity(
                        opacity: isDark ? 0.30 : 0.18,
                        child: ImageFiltered(
                          imageFilter: ImageFilter.blur(
                            sigmaX: isMobilePerf ? 20 : 60,
                            sigmaY: isMobilePerf ? 20 : 60,
                          ),
                          child: Image.network(
                            track.artworkUrl!,
                            cacheWidth: isMobilePerf ? 96 : 240,
                            cacheHeight: isMobilePerf ? 96 : 240,
                            gaplessPlayback: true,
                            fit: BoxFit.cover,
                            width: double.infinity,
                            height: double.infinity,
                            errorBuilder: (_, __, ___) =>
                                const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          // Contrast-preserving radial vignette veil over blurred artwork
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0.0, -0.15),
                    radius: 1.15,
                    colors: isDark
                        ? [
                            Colors.transparent,
                            MuxisColors.obsidian.withValues(alpha: 0.56),
                          ]
                        : [
                            Colors.white.withValues(alpha: 0.24),
                            MuxisColors.porcelain.withValues(alpha: 0.68),
                          ],
                  ),
                ),
              ),
            ),
          ),
          // Animated breathing ambient aurora light orbs matching active platform/track
          Positioned.fill(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _ambientCtrl,
                builder: (_, __) {
                  final pulse = _ambientCtrl.value;
                  return CustomPaint(
                    painter: _AuroraStageBackdropPainter(
                      phase: pulse * math.pi,
                      primary: stageAccent,
                      secondary: stageSecondary,
                      violet: stageViolet,
                      isDark: isDark,
                      isPlaying: playback.isPlaying,
                    ),
                  );
                },
              ),
            ),
          ),

          // Main Expanded Console Layout
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isCompactWidth = constraints.maxWidth < 820;
                final isPhoneWidth = constraints.maxWidth < 520;
                final isTightHeight = constraints.maxHeight < 710;
                final horizontalPad = isPhoneWidth ? 12.0 : (isCompactWidth ? 18.0 : 36.0);
                final verticalPad = isTightHeight ? 10.0 : 18.0;

                return Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPad,
                    vertical: verticalPad,
                  ),
                  child: Column(
                    children: [
                      // Top Command Bar
                      _buildTopBar(
                        isDark: isDark,
                        isCompactWidth: isCompactWidth,
                        isPhoneWidth: isPhoneWidth,
                        accent: stageAccent,
                        textPrimary: textPrimary,
                        textSecondary: textSecondary,
                        hasLyrics: hasLyrics,
                        showLyricsPane: showLyricsPane,
                        eq: eq,
                        track: track,
                      ),
                      SizedBox(height: isTightHeight ? 8 : 14),

                      // Adaptive Center Stage (guarantees zero clipping at all allowed window sizes)
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, stageConstraints) {
                            if (isCompactWidth) {
                              return _buildCompactCenterStage(
                                track: track,
                                playback: playback,
                                isDark: isDark,
                                accent: stageAccent,
                                secondary: stageSecondary,
                                showLyricsPane: showLyricsPane,
                                bandGains: bandGains,
                                effectiveVolume: effectiveVolume,
                                eq: eq,
                                maxStageH: stageConstraints.maxHeight,
                                maxStageW: stageConstraints.maxWidth,
                                audioService: audioService,
                              );
                            }
                            return _buildWideCenterStage(
                              track: track,
                              playback: playback,
                              isDark: isDark,
                              accent: stageAccent,
                              secondary: stageSecondary,
                              showLyricsPane: showLyricsPane,
                              bandGains: bandGains,
                              effectiveVolume: effectiveVolume,
                              eq: eq,
                              maxStageH: stageConstraints.maxHeight,
                              maxStageW: stageConstraints.maxWidth,
                              audioService: audioService,
                            );
                          },
                        ),
                      ),
                      SizedBox(height: isTightHeight ? 10 : 14),

                      // Upgraded Liquid Crystal Controls Console (with Braided Wave Bar + Volume Bar)
                      _buildControlDock(
                        isCompactWidth: isCompactWidth,
                        isTightHeight: isTightHeight,
                        maxWidth: constraints.maxWidth,
                        isDark: isDark,
                        isMobilePerf: isMobilePerf,
                        accent: accent,
                        stageAccent: stageAccent,
                        stageSecondary: stageSecondary,
                        textPrimary: textPrimary,
                        textSecondary: textSecondary,
                        textMuted: textMuted,
                        track: track,
                        playback: playback,
                        queueCount: meta.queueCount,
                        effectiveVolume: effectiveVolume,
                        isRadio: isRadio,
                        audioService: audioService,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildControlDock({
    required bool isCompactWidth,
    required bool isTightHeight,
    required double maxWidth,
    required bool isDark,
    required bool isMobilePerf,
    required Color accent,
    required Color stageAccent,
    required Color stageSecondary,
    required Color textPrimary,
    required Color textSecondary,
    required Color textMuted,
    required Track? track,
    required PlaybackState playback,
    required int queueCount,
    required double effectiveVolume,
    required bool isRadio,
    required AudioPlaybackService audioService,
  }) {
    final showInlineVolume = !isCompactWidth && maxWidth >= 780;
    final volPct = (effectiveVolume * 100).round();

    final volumeControls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 30, height: 30),
          icon: Icon(
            playback.isMuted || effectiveVolume == 0
                ? Icons.volume_off_rounded
                : (effectiveVolume < 0.5
                      ? Icons.volume_down_rounded
                      : Icons.volume_up_rounded),
            size: 20,
            color: playback.isMuted ? textMuted : stageAccent,
          ),
          tooltip: playback.isMuted ? 'Unmute' : 'Mute',
          onPressed: audioService.toggleMute,
        ),
        const SizedBox(width: 6),
        SizedBox(
          width: showInlineVolume ? 108 : 136,
          child: MuxisSlider(
            value: effectiveVolume,
            accentColor: stageAccent,
            height: 20,
            showThumbAlways: true,
            onChanged: audioService.setVolume,
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 34,
          child: Text(
            '$volPct%',
            textAlign: TextAlign.right,
            style: TextStyle(
              fontFamily: 'JetBrains Mono',
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: textSecondary,
            ),
          ),
        ),
      ],
    );

    final isPhone = maxWidth < 520;
    final transportCluster = FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: BoxConstraints.tightFor(
              width: isCompactWidth ? 38 : 44,
              height: isCompactWidth ? 38 : 44,
            ),
            icon: Icon(
              Icons.shuffle_rounded,
              size: isCompactWidth ? 19 : 20,
              color: playback.isShuffle ? stageAccent : textMuted,
            ),
            tooltip: 'Shuffle',
            onPressed: audioService.toggleShuffle,
          ),
          SizedBox(width: isPhone ? 4 : (isCompactWidth ? 8 : 14)),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: BoxConstraints.tightFor(
              width: isCompactWidth ? 40 : 48,
              height: isCompactWidth ? 40 : 48,
            ),
            icon: Icon(
              Icons.skip_previous_rounded,
              size: isTightHeight ? 28 : 34,
              color: textPrimary,
            ),
            tooltip: 'Previous',
            onPressed: audioService.playPrevious,
          ),
          SizedBox(width: isPhone ? 8 : (isCompactWidth ? 10 : 16)),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: audioService.togglePlay,
            child: Container(
              width: isTightHeight ? 50 : 58,
              height: isTightHeight ? 50 : 58,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [stageAccent, stageSecondary],
                ),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: stageAccent.withValues(alpha: 0.48),
                    blurRadius: 18,
                    spreadRadius: 1,
                  ),
                  BoxShadow(
                    color: stageSecondary.withValues(alpha: 0.30),
                    blurRadius: 24,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Center(
                child: playback.isLoading
                    ? SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: stageAccent.computeLuminance() > 0.44
                              ? Colors.black
                              : Colors.white,
                        ),
                      )
                    : Icon(
                        playback.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: stageAccent.computeLuminance() > 0.44
                            ? Colors.black
                            : Colors.white,
                        size: isTightHeight ? 28 : 34,
                      ),
              ),
            ),
          ),
          SizedBox(width: isPhone ? 8 : (isCompactWidth ? 10 : 16)),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: BoxConstraints.tightFor(
              width: isCompactWidth ? 40 : 48,
              height: isCompactWidth ? 40 : 48,
            ),
            icon: Icon(
              Icons.skip_next_rounded,
              size: isTightHeight ? 28 : 34,
              color: textPrimary,
            ),
            tooltip: 'Next',
            onPressed: audioService.playNext,
          ),
          SizedBox(width: isPhone ? 4 : (isCompactWidth ? 8 : 14)),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: BoxConstraints.tightFor(
              width: isCompactWidth ? 38 : 44,
              height: isCompactWidth ? 38 : 44,
            ),
            icon: Icon(
              playback.repeatMode == RepeatMode.one
                  ? Icons.repeat_one_rounded
                  : Icons.repeat_rounded,
              size: isCompactWidth ? 19 : 20,
              color: playback.repeatMode != RepeatMode.off
                  ? stageAccent
                  : textMuted,
            ),
            tooltip: 'Repeat: ${playback.repeatMode.name}',
            onPressed: audioService.cycleRepeatMode,
          ),
        ],
      ),
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 860),
      child: Container(
        padding: const EdgeInsets.all(1.2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              stageAccent.withValues(alpha: 0.44),
              Colors.white.withValues(alpha: isDark ? 0.20 : 0.92),
              stageSecondary.withValues(alpha: 0.34),
            ],
          ),
          boxShadow: [
            BoxShadow(
              color: stageAccent.withValues(alpha: isDark ? 0.16 : 0.10),
              blurRadius: 28,
              offset: const Offset(0, 8),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.40 : 0.12),
              blurRadius: 30,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26.8),
          child: isMobilePerf
              ? Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: isPhone ? 14 : (isCompactWidth ? 18 : 26),
                    vertical: isTightHeight ? 12 : 16,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: isDark
                          ? [
                              MuxisColors.elevatedSurface.withValues(alpha: 0.88),
                              MuxisColors.obsidian.withValues(alpha: 0.94),
                            ]
                          : [
                              Colors.white.withValues(alpha: 0.92),
                              MuxisColors.secondarySurface.withValues(alpha: 0.88),
                            ],
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: _buildControlDockChildren(
                      isCompactWidth: isCompactWidth,
                      isTightHeight: isTightHeight,
                      isPhone: isPhone,
                      isDark: isDark,
                      stageAccent: stageAccent,
                      stageSecondary: stageSecondary,
                      textPrimary: textPrimary,
                      textSecondary: textSecondary,
                      textMuted: textMuted,
                      track: track,
                      playback: playback,
                      queueCount: queueCount,
                      effectiveVolume: effectiveVolume,
                      isRadio: isRadio,
                      showInlineVolume: showInlineVolume,
                      transportCluster: transportCluster,
                      volumeControls: volumeControls,
                      audioService: audioService,
                    ),
                  ),
                )
              : BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: isPhone ? 14 : (isCompactWidth ? 18 : 26),
                      vertical: isTightHeight ? 12 : 16,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: isDark
                            ? [
                                MuxisColors.elevatedSurface.withValues(alpha: 0.42),
                                MuxisColors.obsidian.withValues(alpha: 0.54),
                              ]
                            : [
                                Colors.white.withValues(alpha: 0.76),
                                MuxisColors.secondarySurface.withValues(alpha: 0.68),
                              ],
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: _buildControlDockChildren(
                        isCompactWidth: isCompactWidth,
                        isTightHeight: isTightHeight,
                        isPhone: isPhone,
                        isDark: isDark,
                        stageAccent: stageAccent,
                        stageSecondary: stageSecondary,
                        textPrimary: textPrimary,
                        textSecondary: textSecondary,
                        textMuted: textMuted,
                        track: track,
                        playback: playback,
                        queueCount: queueCount,
                        effectiveVolume: effectiveVolume,
                        isRadio: isRadio,
                        showInlineVolume: showInlineVolume,
                        transportCluster: transportCluster,
                        volumeControls: volumeControls,
                        audioService: audioService,
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  List<Widget> _buildControlDockChildren({
    required bool isCompactWidth,
    required bool isTightHeight,
    required bool isPhone,
    required bool isDark,
    required Color stageAccent,
    required Color stageSecondary,
    required Color textPrimary,
    required Color textSecondary,
    required Color textMuted,
    required Track? track,
    required PlaybackState playback,
    required int queueCount,
    required double effectiveVolume,
    required bool isRadio,
    required bool showInlineVolume,
    required Widget transportCluster,
    required Widget volumeControls,
    required AudioPlaybackService audioService,
  }) {
    return [
                  // Title, Artist, Source Pill & Favorite
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    track?.title ?? 'No track',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: MuxisTypography.pageTitle(
                                      isDark: isDark,
                                    ).copyWith(
                                      fontSize: isTightHeight ? 19 : 21,
                                    ),
                                  ),
                                ),
                                if (track != null) ...[
                                  const SizedBox(width: 10),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: stageAccent.withValues(
                                        alpha: isDark ? 0.18 : 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: stageAccent.withValues(
                                          alpha: 0.42,
                                        ),
                                      ),
                                    ),
                                    child: Text(
                                      _resolveSourceTag(track),
                                      style: TextStyle(
                                        fontFamily: 'JetBrains Mono',
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.6,
                                        color: stageAccent,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              [
                                track?.artist ?? 'Unknown Artist',
                                if (track != null && track.album.isNotEmpty)
                                  track.album,
                              ].join('  •  '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: MuxisTypography.sectionHeading(
                                isDark: isDark,
                              ).copyWith(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: BoxConstraints.tightFor(
                          width: isPhone ? 34 : 38,
                          height: isPhone ? 34 : 38,
                        ),
                        icon: Icon(
                          (track?.isFavorite ?? false)
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: isPhone ? 22 : 24,
                          color: (track?.isFavorite ?? false)
                              ? (isDark
                                    ? MuxisColors.coralPulse
                                    : MuxisColors.coralPulseLight)
                              : textSecondary,
                        ),
                        tooltip: 'Favorite',
                        onPressed: audioService.toggleFavoriteCurrentTrack,
                      ),
                      if (track != null && track.source != MusicSource.radio)
                        TrackDownloadButton(
                          track: track,
                          iconSize: isPhone ? 21 : 23,
                          buttonSize: isPhone ? 34 : 38,
                          idleColor: textSecondary,
                        ),
                    ],
                  ),
                  SizedBox(height: isTightHeight ? 8 : 12),

                  // Braided Waving-Rope Progress Scrubber (isolated Consumer so position updates don't rebuild full stage)
                  Consumer(
                    builder: (context, innerRef, _) {
                      final prog = innerRef.watch(
                        playbackServiceProvider.select(
                          (s) => (
                            frac: s.progressFraction,
                            buf: s.bufferedFraction,
                            pos: s.position,
                            dur: s.duration,
                          ),
                        ),
                      );
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          MuxisWaveProgressBar(
                            value: isRadio ? 1.0 : prog.frac,
                            bufferedValue: prog.buf,
                            isPlaying: playback.isPlaying,
                            accentColor: stageAccent,
                            secondaryColor: stageSecondary,
                            onChanged: (frac) {
                              if (isRadio) return;
                              final targetMs =
                                  (frac * prog.dur.inMilliseconds).toInt();
                              audioService.seek(
                                Duration(milliseconds: targetMs),
                              );
                            },
                          ),
                          const SizedBox(height: 2),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                isRadio ? 'LIVE' : _formatDuration(prog.pos),
                                style: MuxisTypography.timecode(isDark: isDark)
                                    .copyWith(
                                      color: isRadio ? stageAccent : null,
                                    ),
                              ),
                              Text(
                                isRadio
                                    ? 'RADIO STREAM'
                                    : _formatDuration(prog.dur),
                                style: MuxisTypography.timecode(isDark: isDark),
                              ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                  SizedBox(height: isTightHeight ? 6 : 8),

                  // Transport Controls + Volume Controller Bar
                  if (showInlineVolume)
                    Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.06)
                                    : Colors.black.withValues(alpha: 0.045),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: Colors.white.withValues(
                                    alpha: isDark ? 0.10 : 0.60,
                                  ),
                                ),
                              ),
                              child: Text(
                                queueCount > 0
                                    ? 'QUEUE ${(playback.currentIndex + 1).clamp(1, queueCount)}/$queueCount'
                                    : 'READY',
                                style: TextStyle(
                                  fontFamily: 'JetBrains Mono',
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.9,
                                  color: textMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                        transportCluster,
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.06)
                                      : Colors.black.withValues(alpha: 0.045),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: Colors.white.withValues(
                                      alpha: isDark ? 0.10 : 0.60,
                                    ),
                                  ),
                                ),
                                child: volumeControls,
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  else ...[
                    transportCluster,
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                            width: 28,
                            height: 28,
                          ),
                          icon: Icon(
                            playback.isMuted || effectiveVolume == 0
                                ? Icons.volume_off_rounded
                                : (effectiveVolume < 0.5
                                      ? Icons.volume_down_rounded
                                      : Icons.volume_up_rounded),
                            size: 19,
                            color: playback.isMuted ? textMuted : stageAccent,
                          ),
                          onPressed: audioService.toggleMute,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: MuxisSlider(
                            value: effectiveVolume,
                            accentColor: stageAccent,
                            height: 20,
                            showThumbAlways: true,
                            onChanged: audioService.setVolume,
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 34,
                          child: Text(
                            '$volPct%',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontFamily: 'JetBrains Mono',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ];
  }

  void _openMobileQueueSheet(BuildContext context, bool isDark) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        height: MediaQuery.sizeOf(ctx).height * 0.72,
        decoration: BoxDecoration(
          color: isDark ? MuxisColors.deepSpace : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        clipBehavior: Clip.antiAlias,
        child: RightDrawerPanel(
          width: double.infinity,
          onClose: () => Navigator.of(ctx).pop(),
        ),
      ),
    );
  }

  Widget _buildTopBar({
    required bool isDark,
    required bool isCompactWidth,
    required bool isPhoneWidth,
    required Color accent,
    required Color textPrimary,
    required Color textSecondary,
    required bool hasLyrics,
    required bool showLyricsPane,
    required EqualizerState eq,
    required Track? track,
  }) {
    return Row(
      children: [
        Container(
          width: isPhoneWidth ? 36 : 40,
          height: isPhoneWidth ? 36 : 40,
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withValues(alpha: 0.07)
                : Colors.black.withValues(alpha: 0.05),
            shape: BoxShape.circle,
            border: Border.all(
              color: Colors.white.withValues(alpha: isDark ? 0.15 : 0.70),
            ),
          ),
          child: IconButton(
            padding: EdgeInsets.zero,
            icon: Icon(
              Icons.keyboard_arrow_down_rounded,
              size: isPhoneWidth ? 24 : 26,
              color: textPrimary,
            ),
            tooltip: 'Collapse Fullscreen Player',
            onPressed: widget.onClose,
          ),
        ),
        SizedBox(width: isPhoneWidth ? 8 : 12),
        Expanded(
          child: Center(
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: isPhoneWidth ? 11 : 14,
                vertical: isPhoneWidth ? 6 : 7,
              ),
              decoration: BoxDecoration(
                color: isDark
                    ? MuxisColors.elevatedSurface.withValues(alpha: 0.50)
                    : Colors.white.withValues(alpha: 0.76),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: accent.withValues(alpha: isDark ? 0.36 : 0.42),
                ),
                boxShadow: [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.14),
                    blurRadius: 16,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    showLyricsPane
                        ? Icons.auto_awesome_rounded
                        : Icons.graphic_eq_rounded,
                    size: 14,
                    color: accent,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      isPhoneWidth
                          ? (showLyricsPane ? 'LYRICS' : 'NOW PLAYING')
                          : (showLyricsPane
                                ? 'AURORA NOW PLAYING'
                                : 'STUDIO SPECTRUM STAGE'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: isPhoneWidth ? 10 : 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: isPhoneWidth ? 1.0 : 1.3,
                        color: accent,
                      ),
                    ),
                  ),
                  if (track != null && !isPhoneWidth) ...[
                    const SizedBox(width: 8),
                    Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        color: textSecondary.withValues(alpha: 0.5),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        eq.isEnabled ? eq.activePreset.toUpperCase() : 'DIRECT',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono',
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: textSecondary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        SizedBox(width: isPhoneWidth ? 8 : 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          decoration: BoxDecoration(
            color: isDark
                ? MuxisColors.elevatedSurface.withValues(alpha: 0.50)
                : Colors.white.withValues(alpha: 0.76),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Colors.white.withValues(alpha: isDark ? 0.14 : 0.72),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.onOpenAudioStudio != null)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 32,
                  ),
                  icon: Icon(
                    Icons.tune_rounded,
                    size: 18,
                    color: eq.isEnabled ? accent : textSecondary,
                  ),
                  tooltip: 'Audio Studio (DSP & EQ)',
                  onPressed: widget.onOpenAudioStudio,
                ),
              IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 32,
                ),
                icon: Icon(
                  Icons.queue_music_rounded,
                  size: 18,
                  color: textSecondary,
                ),
                tooltip: 'Up Next Queue',
                onPressed: () => _openMobileQueueSheet(context, isDark),
              ),
              if (widget.onEnterMiniPlayer != null)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 32,
                  ),
                  icon: Icon(
                    Icons.picture_in_picture_alt_rounded,
                    size: 18,
                    color: textSecondary,
                  ),
                  tooltip: 'Floating Mini-Player',
                  onPressed: widget.onEnterMiniPlayer,
                ),
              if (hasLyrics)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 32,
                  ),
                  icon: Icon(
                    _showLyrics
                        ? Icons.lyrics_rounded
                        : Icons.graphic_eq_rounded,
                    size: 18,
                    color: accent,
                  ),
                  tooltip: _showLyrics
                      ? 'Switch to Studio Spectrum'
                      : 'Show Synced Lyrics',
                  onPressed: () => setState(() => _showLyrics = !_showLyrics),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWideCenterStage({
    required Track? track,
    required PlaybackState playback,
    required bool isDark,
    required Color accent,
    required Color secondary,
    required bool showLyricsPane,
    required List<double>? bandGains,
    required double effectiveVolume,
    required EqualizerState eq,
    required double maxStageH,
    required double maxStageW,
    required AudioPlaybackService audioService,
  }) {
    if (showLyricsPane) {
      final orbitalSize = math.min(maxStageH - 8.0, maxStageW * 0.42).clamp(210.0, 360.0);

      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Flexible(
            flex: 5,
            child: Center(
              child: _buildOrbitalArtworkStage(
                track,
                diameter: orbitalSize,
                isDark: isDark,
                accent: accent,
                secondary: secondary,
                isPlaying: playback.isPlaying,
                bandGains: bandGains,
                effectiveVolume: effectiveVolume,
              ),
            ),
          ),
          const SizedBox(width: 24),
          Flexible(
            flex: 6,
            child: _buildLyricsStageCard(
              isDark: isDark,
              accent: accent,
              maxH: maxStageH,
              audioService: audioService,
            ),
          ),
        ],
      );
    }

    final orbitalSize = math.min(maxStageH - 42.0, maxStageW * 0.56).clamp(230.0, 410.0);

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _buildOrbitalArtworkStage(
          track,
          diameter: orbitalSize,
          isDark: isDark,
          accent: accent,
          secondary: secondary,
          isPlaying: playback.isPlaying,
          bandGains: bandGains,
          effectiveVolume: effectiveVolume,
        ),
        const SizedBox(height: 10),
        _buildSpectrumStatusPill(
          isPlaying: playback.isPlaying,
          eq: eq,
          isDark: isDark,
          accent: accent,
        ),
      ],
    );
  }

  Widget _buildCompactCenterStage({
    required Track? track,
    required PlaybackState playback,
    required bool isDark,
    required Color accent,
    required Color secondary,
    required bool showLyricsPane,
    required List<double>? bandGains,
    required double effectiveVolume,
    required EqualizerState eq,
    required double maxStageH,
    required double maxStageW,
    required AudioPlaybackService audioService,
  }) {
    if (showLyricsPane) {
      final orbitalSize = math.min(maxStageH * 0.34, maxStageW * 0.56).clamp(116.0, 200.0);
      return Column(
        children: [
          _buildOrbitalArtworkStage(
            track,
            diameter: orbitalSize,
            isDark: isDark,
            accent: accent,
            secondary: secondary,
            isPlaying: playback.isPlaying,
            bandGains: bandGains,
            effectiveVolume: effectiveVolume,
            barCount: 44,
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _buildLyricsStageCard(
              isDark: isDark,
              accent: accent,
              maxH: math.max(0.0, maxStageH - orbitalSize - 8),
              audioService: audioService,
              enforceMinHeight: false,
            ),
          ),
        ],
      );
    }

    final orbitalSize = math.min(maxStageH - 42.0, maxStageW * 0.88).clamp(200.0, 340.0);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _buildOrbitalArtworkStage(
          track,
          diameter: orbitalSize,
          isDark: isDark,
          accent: accent,
          secondary: secondary,
          isPlaying: playback.isPlaying,
          bandGains: bandGains,
          effectiveVolume: effectiveVolume,
        ),
        const SizedBox(height: 10),
        _buildSpectrumStatusPill(
          isPlaying: playback.isPlaying,
          eq: eq,
          isDark: isDark,
          accent: accent,
        ),
      ],
    );
  }

  Widget _buildOrbitalArtworkStage(
    Track? track, {
    required double diameter,
    required bool isDark,
    required Color accent,
    required Color secondary,
    required bool isPlaying,
    required List<double>? bandGains,
    required double effectiveVolume,
    int barCount = 56,
  }) {
    final fallbackIcon = Container(
      decoration: BoxDecoration(gradient: MuxisGradients.auroraSpectrum),
      child: Center(
        child: Image.asset(
          'assets/brand/muxis_mark.png',
          width: diameter * 0.28,
          height: diameter * 0.28,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => Icon(
            Icons.music_note_rounded,
            size: diameter * 0.22,
            color: Colors.white,
          ),
        ),
      ),
    );

    final portal = track?.artworkUrl != null && track!.artworkUrl!.isNotEmpty
        ? Image.network(
            track.artworkUrl!,
            cacheWidth: 512,
            cacheHeight: 512,
            gaplessPlayback: true,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => fallbackIcon,
          )
        : fallbackIcon;

    return AudioVisualizer(
      isPlaying: isPlaying,
      barCount: barCount,
      height: diameter,
      color: accent,
      bandGains: bandGains,
      volume: effectiveVolume,
      circularCenterChild: portal,
    );
  }

  Widget _buildSpectrumStatusPill({
    required bool isPlaying,
    required EqualizerState eq,
    required bool isDark,
    required Color accent,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: isDark
            ? MuxisColors.elevatedSurface.withValues(alpha: 0.60)
            : Colors.white.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: accent.withValues(alpha: isPlaying ? 0.42 : 0.20),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isPlaying ? accent : Colors.grey,
            ),
          ),
          const SizedBox(width: 7),
          Text(
            isPlaying ? '360° LIVE SPECTRUM' : 'SPECTRUM STANDBY',
            style: TextStyle(
              fontFamily: 'JetBrains Mono',
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
              color: isDark ? MuxisColors.textSecondaryDark : MuxisColors.textSecondaryLight,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            eq.isEnabled ? '• ${eq.activePreset}' : '• Bypassed',
            style: TextStyle(
              fontFamily: 'JetBrains Mono',
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLyricsStageCard({
    required bool isDark,
    required Color accent,
    required double maxH,
    required AudioPlaybackService audioService,
    bool enforceMinHeight = true,
  }) {
    final targetHeight = enforceMinHeight
        ? math.max(160.0, maxH)
        : (maxH > 0 ? maxH : null);
    return SizedBox(
      height: targetHeight,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: enforceMinHeight ? 22 : 14,
          vertical: enforceMinHeight ? 14 : 10,
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: isDark
              ? MuxisColors.elevatedSurface.withValues(alpha: 0.34)
              : Colors.white.withValues(alpha: 0.56),
          border: Border.all(
            color: Colors.white.withValues(alpha: isDark ? 0.12 : 0.65),
          ),
        ),
        child: Consumer(
          builder: (context, innerRef, _) {
            final currentPosition = innerRef.watch(
              playbackServiceProvider.select((s) => s.position),
            );
            return MuxisSyncedLyricsView(
              lyrics: _lyrics,
              currentPosition: currentPosition,
              isDark: isDark,
              accent: accent,
              trackKey: _loadedTrackId,
              activeFontSize: enforceMinHeight ? 21.0 : 18.0,
              inactiveFontSize: enforceMinHeight ? 15.5 : 14.0,
              onSeek: audioService.seek,
            );
          },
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

class _AuroraStageBackdropPainter extends CustomPainter {
  final double phase;
  final Color primary;
  final Color secondary;
  final Color violet;
  final bool isDark;
  final bool isPlaying;

  _AuroraStageBackdropPainter({
    required this.phase,
    required this.primary,
    required this.secondary,
    required this.violet,
    required this.isDark,
    required this.isPlaying,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final shift = isPlaying ? math.sin(phase) * 0.08 : 0.0;
    final orb1Center = Offset(size.width * (0.28 + shift), size.height * 0.36);
    final orb2Center = Offset(size.width * (0.72 - shift), size.height * 0.56);
    final r1 = math.max(size.width, size.height) * 0.44;
    final r2 = math.max(size.width, size.height) * 0.48;

    final alphaBoost = isDark ? 1.0 : 0.62;
    canvas.drawCircle(
      orb1Center,
      r1,
      Paint()
        ..shader = RadialGradient(
          colors: [
            primary.withValues(alpha: 0.24 * alphaBoost),
            secondary.withValues(alpha: 0.10 * alphaBoost),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: orb1Center, radius: r1)),
    );

    canvas.drawCircle(
      orb2Center,
      r2,
      Paint()
        ..shader = RadialGradient(
          colors: [
            violet.withValues(alpha: 0.20 * alphaBoost),
            secondary.withValues(alpha: 0.12 * alphaBoost),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: orb2Center, radius: r2)),
    );
  }

  @override
  bool shouldRepaint(covariant _AuroraStageBackdropPainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.primary != primary ||
        oldDelegate.isDark != isDark ||
        oldDelegate.isPlaying != isPlaying;
  }
}
