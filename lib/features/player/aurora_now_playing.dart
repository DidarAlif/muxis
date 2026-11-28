import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/muxis_colors.dart';
import '../../app/theme/muxis_gradients.dart';
import '../../app/theme/muxis_shadows.dart';
import '../../app/theme/muxis_typography.dart';
import '../../core/audio/audio_playback_service.dart';
import '../../core/audio/dsp/equalizer_node.dart';
import '../../core/audio/playback_state.dart';
import '../../core/lyrics/lyrics_service.dart';
import '../../shared/models/lyrics_line.dart';
import '../../shared/models/track.dart';
import '../../shared/widgets/muxis_slider.dart';
import 'audio_visualizer.dart';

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
  final ScrollController _lyricsScroll = ScrollController();
  late final AnimationController _ambientCtrl;
  int _lastActiveLyricIdx = -1;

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
    _lyricsScroll.dispose();
    super.dispose();
  }

  Future<void> _loadLyricsForTrack(Track? track) async {
    final targetId = track?.id;
    _loadedTrackId = targetId;
    _lastActiveLyricIdx = -1;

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

  void _syncLyricsScroll(int activeIdx) {
    if (activeIdx < 0 || activeIdx == _lastActiveLyricIdx) return;
    _lastActiveLyricIdx = activeIdx;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_lyricsScroll.hasClients) return;
      final maxExt = _lyricsScroll.position.maxScrollExtent;
      final approxOffset = (activeIdx * 54.0 - 110.0).clamp(0.0, maxExt);
      _lyricsScroll.animateTo(
        approxOffset,
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final playback = ref.watch(playbackServiceProvider);
    final eq = ref.watch(equalizerProvider);
    final audioService = ref.read(playbackServiceProvider.notifier);
    final track = playback.currentTrack;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    ref.listen<String?>(
      playbackServiceProvider.select((s) => s.currentTrack?.id),
      (prevId, nextId) {
        if (prevId != nextId) {
          _loadLyricsForTrack(ref.read(playbackServiceProvider).currentTrack);
        }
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
          // Blurred album-art atmospheric color wash (smoothly crossfaded)
          if (track?.artworkUrl != null && track!.artworkUrl!.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 550),
                  child: SizedBox.expand(
                    key: ValueKey(track.artworkUrl),
                    child: Opacity(
                      opacity: isDark ? 0.30 : 0.18,
                      child: ImageFiltered(
                        imageFilter: ImageFilter.blur(sigmaX: 72, sigmaY: 72),
                        child: Image.network(
                          track.artworkUrl!,
                          fit: BoxFit.cover,
                          width: double.infinity,
                          height: double.infinity,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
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

          // Main Expanded Console Layout
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isCompactWidth = constraints.maxWidth < 820;
                final isTightHeight = constraints.maxHeight < 710;
                final horizontalPad = isCompactWidth ? 18.0 : 36.0;
                final verticalPad = isTightHeight ? 12.0 : 18.0;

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
                        accent: stageAccent,
                        textPrimary: textPrimary,
                        textSecondary: textSecondary,
                        hasLyrics: hasLyrics,
                        showLyricsPane: showLyricsPane,
                        eq: eq,
                        track: track,
                      ),
                      SizedBox(height: isTightHeight ? 10 : 16),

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
                                maxStageH: stageConstraints.maxHeight,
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
                        accent: accent,
                        stageAccent: stageAccent,
                        stageSecondary: stageSecondary,
                        textPrimary: textPrimary,
                        textSecondary: textSecondary,
                        textMuted: textMuted,
                        track: track,
                        playback: playback,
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
    required Color accent,
    required Color stageAccent,
    required Color stageSecondary,
    required Color textPrimary,
    required Color textSecondary,
    required Color textMuted,
    required Track? track,
    required PlaybackState playback,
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

    final transportCluster = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          visualDensity: VisualDensity.compact,
          icon: Icon(
            Icons.shuffle_rounded,
            size: 20,
            color: playback.isShuffle ? stageAccent : textMuted,
          ),
          tooltip: 'Shuffle',
          onPressed: audioService.toggleShuffle,
        ),
        SizedBox(width: isCompactWidth ? 6 : 14),
        IconButton(
          icon: Icon(
            Icons.skip_previous_rounded,
            size: isTightHeight ? 30 : 34,
            color: textPrimary,
          ),
          tooltip: 'Previous',
          onPressed: audioService.playPrevious,
        ),
        SizedBox(width: isCompactWidth ? 10 : 16),
        GestureDetector(
          onTap: audioService.togglePlay,
          child: Container(
            width: isTightHeight ? 52 : 58,
            height: isTightHeight ? 52 : 58,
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
              child: Icon(
                playback.isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                color: stageAccent.computeLuminance() > 0.44
                    ? Colors.black
                    : Colors.white,
                size: isTightHeight ? 30 : 34,
              ),
            ),
          ),
        ),
        SizedBox(width: isCompactWidth ? 10 : 16),
        IconButton(
          icon: Icon(
            Icons.skip_next_rounded,
            size: isTightHeight ? 30 : 34,
            color: textPrimary,
          ),
          tooltip: 'Next',
          onPressed: audioService.playNext,
        ),
        SizedBox(width: isCompactWidth ? 6 : 14),
        IconButton(
          visualDensity: VisualDensity.compact,
          icon: Icon(
            playback.repeatMode == RepeatMode.one
                ? Icons.repeat_one_rounded
                : Icons.repeat_rounded,
            size: 20,
            color: playback.repeatMode != RepeatMode.off
                ? stageAccent
                : textMuted,
          ),
          tooltip: 'Repeat: ${playback.repeatMode.name}',
          onPressed: audioService.cycleRepeatMode,
        ),
      ],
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
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: isCompactWidth ? 18 : 26,
                vertical: isTightHeight ? 14 : 18,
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
                children: [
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
                      const SizedBox(width: 8),
                      IconButton(
                        icon: Icon(
                          (track?.isFavorite ?? false)
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: 25,
                          color: (track?.isFavorite ?? false)
                              ? (isDark
                                    ? MuxisColors.coralPulse
                                    : MuxisColors.coralPulseLight)
                              : textSecondary,
                        ),
                        tooltip: 'Favorite',
                        onPressed: audioService.toggleFavoriteCurrentTrack,
                      ),
                    ],
                  ),
                  SizedBox(height: isTightHeight ? 8 : 12),

                  // Braided Waving-Rope Progress Scrubber
                  MuxisWaveProgressBar(
                    value: isRadio ? 1.0 : playback.progressFraction,
                    bufferedValue: playback.bufferedFraction,
                    isPlaying: playback.isPlaying,
                    accentColor: stageAccent,
                    secondaryColor: stageSecondary,
                    onChanged: (frac) {
                      if (isRadio) return;
                      final targetMs =
                          (frac * playback.duration.inMilliseconds).toInt();
                      audioService.seek(Duration(milliseconds: targetMs));
                    },
                  ),
                  const SizedBox(height: 2),

                  // Timestamps
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isRadio
                            ? 'LIVE'
                            : _formatDuration(playback.position),
                        style: MuxisTypography.timecode(isDark: isDark).copyWith(
                          color: isRadio ? stageAccent : null,
                        ),
                      ),
                      Text(
                        isRadio
                            ? 'RADIO STREAM'
                            : _formatDuration(playback.duration),
                        style: MuxisTypography.timecode(isDark: isDark),
                      ),
                    ],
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
                                playback.queue.isNotEmpty
                                    ? 'QUEUE ${(playback.currentIndex + 1).clamp(1, playback.queue.length)}/${playback.queue.length}'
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
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar({
    required bool isDark,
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
          width: 40,
          height: 40,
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
              size: 26,
              color: textPrimary,
            ),
            tooltip: 'Collapse Fullscreen Player',
            onPressed: widget.onClose,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 7,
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
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      showLyricsPane
                          ? 'AURORA NOW PLAYING'
                          : 'STUDIO SPECTRUM STAGE',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.3,
                        color: accent,
                      ),
                    ),
                  ),
                  if (track != null) ...[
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
                    Text(
                      eq.isEnabled ? eq.activePreset.toUpperCase() : 'DIRECT',
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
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
                    size: 19,
                    color: eq.isEnabled ? accent : textSecondary,
                  ),
                  tooltip: 'Audio Studio (DSP & EQ)',
                  onPressed: widget.onOpenAudioStudio,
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
                    size: 19,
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
                    size: 19,
                    color: accent,
                  ),
                  tooltip: _showLyrics
                      ? 'Switch to Studio Spectrum'
                      : 'Show Synced Lyrics',
                  onPressed: () => setState(() => _showLyrics = !_showLyrics),
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Text(
                    _loadingLyrics
                        ? 'SYNCING...'
                        : (eq.isEnabled
                              ? 'DSP ${eq.activePreset.toUpperCase()}'
                              : 'DSP BYPASS'),
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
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
      final vizH = (maxStageH * 0.13).clamp(32.0, 48.0);
      final maxArtByH = maxStageH - vizH - 28.0;
      final maxArtByW = maxStageW * 0.36;
      final artSize = math.min(maxArtByH, maxArtByW).clamp(150.0, 304.0);

      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Flexible(
            flex: 5,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildArtworkCard(
                    track,
                    size: artSize,
                    isDark: isDark,
                    accent: accent,
                    secondary: secondary,
                    isPlaying: playback.isPlaying,
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: artSize,
                    child: AudioVisualizer(
                      isPlaying: playback.isPlaying,
                      barCount: 44,
                      height: vizH,
                      color: accent,
                      bandGains: bandGains,
                      volume: effectiveVolume,
                      position: playback.position,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 24),
          Flexible(
            flex: 6,
            child: _buildLyricsStageCard(
              currentPosition: playback.position,
              isDark: isDark,
              accent: accent,
              maxH: maxStageH,
              audioService: audioService,
            ),
          ),
        ],
      );
    }

    final maxArtByH = maxStageH - 20.0;
    final artSize = math.min(maxArtByH, maxStageW * 0.34).clamp(160.0, 304.0);
    final spectrumH = (maxStageH * 0.54).clamp(120.0, 224.0);

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Flexible(
          flex: 4,
          child: Center(
            child: _buildArtworkCard(
              track,
              size: artSize,
              isDark: isDark,
              accent: accent,
              secondary: secondary,
              isPlaying: playback.isPlaying,
            ),
          ),
        ),
        const SizedBox(width: 28),
        Flexible(
          flex: 6,
          child: _buildStudioSpectrumCard(
            playback: playback,
            isDark: isDark,
            accent: accent,
            bandGains: bandGains,
            effectiveVolume: effectiveVolume,
            eq: eq,
            height: spectrumH,
          ),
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
    required double maxStageH,
    required AudioPlaybackService audioService,
  }) {
    if (showLyricsPane) {
      final artSize = (maxStageH * 0.32).clamp(108.0, 176.0);
      return Column(
        children: [
          _buildArtworkCard(
            track,
            size: artSize,
            isDark: isDark,
            accent: accent,
            secondary: secondary,
            isPlaying: playback.isPlaying,
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _buildLyricsStageCard(
              currentPosition: playback.position,
              isDark: isDark,
              accent: accent,
              maxH: maxStageH - artSize - 16,
              audioService: audioService,
            ),
          ),
        ],
      );
    }

    final artSize = (maxStageH * 0.44).clamp(124.0, 210.0);
    final vizH = (maxStageH * 0.32).clamp(72.0, 145.0);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _buildArtworkCard(
          track,
          size: artSize,
          isDark: isDark,
          accent: accent,
          secondary: secondary,
          isPlaying: playback.isPlaying,
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: vizH,
          child: AudioVisualizer(
            isPlaying: playback.isPlaying,
            expandedStudio: true,
            barCount: 44,
            height: vizH,
            color: accent,
            bandGains: bandGains,
            volume: effectiveVolume,
            position: playback.position,
            showMirror: true,
          ),
        ),
      ],
    );
  }

  Widget _buildArtworkCard(
    Track? track, {
    required double size,
    required bool isDark,
    required Color accent,
    required Color secondary,
    required bool isPlaying,
  }) {
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(2.2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: isPlaying ? 0.78 : 0.45),
            Colors.white.withValues(alpha: isDark ? 0.28 : 0.72),
            secondary.withValues(alpha: 0.65),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: isPlaying ? 0.38 : 0.20),
            blurRadius: 36,
            spreadRadius: 2,
            offset: const Offset(0, 12),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.14),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(23.8),
        child: track?.artworkUrl != null && track!.artworkUrl!.isNotEmpty
            ? Image.network(
                track.artworkUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Center(
                  child: Icon(
                    Icons.music_note_rounded,
                    size: size * 0.34,
                    color: Colors.white,
                  ),
                ),
              )
            : Container(
                decoration: BoxDecoration(gradient: MuxisGradients.auroraSpectrum),
                child: Center(
                  child: Icon(
                    Icons.music_note_rounded,
                    size: size * 0.34,
                    color: Colors.white,
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildLyricsStageCard({
    required Duration currentPosition,
    required bool isDark,
    required Color accent,
    required double maxH,
    required AudioPlaybackService audioService,
  }) {
    final textPrimary = isDark
        ? MuxisColors.textPrimaryDark
        : MuxisColors.textPrimaryLight;
    final textDim = isDark
        ? Colors.white.withValues(alpha: 0.36)
        : MuxisColors.textMutedLight;
    final transDim = isDark
        ? Colors.white.withValues(alpha: 0.24)
        : MuxisColors.textMutedLight.withValues(alpha: 0.72);

    int activeIdx = -1;
    for (int i = 0; i < _lyrics.length; i++) {
      final line = _lyrics[i];
      if (currentPosition >= line.startTime &&
          (line.endTime == null || currentPosition < line.endTime!)) {
        activeIdx = i;
        break;
      }
    }
    _syncLyricsScroll(activeIdx);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: math.max(160.0, maxH)),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: isDark
              ? MuxisColors.elevatedSurface.withValues(alpha: 0.28)
              : Colors.white.withValues(alpha: 0.45),
          border: Border.all(
            color: Colors.white.withValues(alpha: isDark ? 0.10 : 0.65),
          ),
        ),
        child: ShaderMask(
          shaderCallback: (bounds) {
            return const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Colors.white,
                Colors.white,
                Colors.transparent,
              ],
              stops: [0.0, 0.10, 0.90, 1.0],
            ).createShader(bounds);
          },
          blendMode: BlendMode.dstIn,
          child: ListView.builder(
            controller: _lyricsScroll,
            padding: const EdgeInsets.symmetric(vertical: 16),
            itemCount: _lyrics.length,
            itemBuilder: (context, i) {
              final line = _lyrics[i];
              final isActive = i == activeIdx;

              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => audioService.seek(line.startTime),
                child: AnimatedPadding(
                  duration: const Duration(milliseconds: 220),
                  padding: EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: isActive ? 11.0 : 7.0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        line.text,
                        style: TextStyle(
                          fontSize: isActive ? 21 : 15.5,
                          fontWeight: isActive
                              ? FontWeight.w800
                              : FontWeight.w500,
                          color: isActive ? textPrimary : textDim,
                          shadows: isActive
                              ? [
                                  Shadow(
                                    color: accent.withValues(
                                      alpha: isDark ? 0.78 : 0.35,
                                    ),
                                    blurRadius: 14,
                                  ),
                                ]
                              : null,
                        ),
                      ),
                      if (line.translation != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          line.translation!,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: isActive ? accent : transDim,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildStudioSpectrumCard({
    required PlaybackState playback,
    required bool isDark,
    required Color accent,
    required List<double>? bandGains,
    required double effectiveVolume,
    required EqualizerState eq,
    required double height,
  }) {
    final textSecondary = isDark
        ? MuxisColors.textSecondaryDark
        : MuxisColors.textSecondaryLight;
    final textMuted = isDark
        ? MuxisColors.textMutedDark
        : MuxisColors.textMutedLight;

    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: isDark
                ? MuxisColors.elevatedSurface.withValues(alpha: 0.50)
                : Colors.white.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.14)
                  : Colors.white.withValues(alpha: 0.92),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: isDark ? 0.14 : 0.10),
                blurRadius: 32,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: playback.isPlaying ? accent : textMuted,
                          shape: BoxShape.circle,
                          boxShadow: playback.isPlaying
                              ? [
                                  BoxShadow(
                                    color: accent.withValues(alpha: 0.65),
                                    blurRadius: 8,
                                  ),
                                ]
                              : null,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        playback.isPlaying
                            ? 'LIVE HARMONIC SPECTRUM'
                            : 'SPECTRUM STANDBY',
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.1,
                          color: textSecondary,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    eq.isEnabled ? 'EQ: ${eq.activePreset}' : 'EQ: Bypassed',
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              AudioVisualizer(
                isPlaying: playback.isPlaying,
                expandedStudio: true,
                barCount: 60,
                height: height,
                color: accent,
                bandGains: bandGains,
                volume: effectiveVolume,
                position: playback.position,
                showMirror: true,
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: ['32Hz', '125Hz', '500Hz', '2kHz', '8kHz', '16kHz']
                    .map(
                      (hz) => Text(
                        hz,
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono',
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                          color: textMuted,
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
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
