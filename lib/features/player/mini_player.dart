import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import '../../app/theme/muxis_colors.dart';
import '../../core/audio/audio_playback_service.dart';
import '../../core/audio/playback_state.dart';
import '../../shared/models/track.dart';

/// Compact, translucent floating liquid-glass Mini-Player for Windows & macOS.
class MuxisMiniPlayer extends ConsumerStatefulWidget {
  final VoidCallback? onExpandFull;
  final VoidCallback? onMinimizeToTaskbar;

  const MuxisMiniPlayer({
    super.key,
    this.onExpandFull,
    this.onMinimizeToTaskbar,
  });

  @override
  ConsumerState<MuxisMiniPlayer> createState() => _MuxisMiniPlayerState();
}

class _MuxisMiniPlayerState extends ConsumerState<MuxisMiniPlayer> {
  // 0 = Crystal Ultra-Transparent, 1 = Frosted Translucent (default), 2 = Smoked
  int _glassTier = 1;
  bool _isHovered = false;
  bool _alwaysOnTop = true;

  bool get _isDesktopOS =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.linux);

  void _cycleGlassTier() {
    setState(() => _glassTier = (_glassTier + 1) % 3);
  }

  Future<void> _togglePinOnTop() async {
    if (!_isDesktopOS) return;
    final next = !_alwaysOnTop;
    setState(() => _alwaysOnTop = next);
    try {
      await windowManager.setAlwaysOnTop(next);
    } catch (_) {}
  }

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

  String? _resolveSourceLabel(Track? track) {
    if (track == null) return null;
    switch (track.source) {
      case MusicSource.spotify:
        return 'SPOTIFY';
      case MusicSource.youtube:
        return 'YT MUSIC';
      case MusicSource.soundcloud:
        return 'SC';
      case MusicSource.radio:
        return 'LIVE';
      case MusicSource.local:
        return 'HI-RES';
      case MusicSource.publicDomain:
        return 'ARCHIVE';
    }
  }

  double _glassAlpha(bool isDark) {
    switch (_glassTier) {
      case 0:
        return isDark ? 0.22 : 0.28;
      case 2:
        return isDark ? 0.62 : 0.68;
      default:
        return isDark ? 0.36 : 0.44;
    }
  }

  String get _glassLabel {
    switch (_glassTier) {
      case 0:
        return 'Glass: Crystal (Ultra Transparent)';
      case 2:
        return 'Glass: Smoked';
      default:
        return 'Glass: Frosted (Transparent)';
    }
  }

  String _formatClock(Duration d) {
    final total = d.inSeconds;
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final playback = ref.watch(playbackServiceProvider);
    final audioService = ref.read(playbackServiceProvider.notifier);
    final track = playback.currentTrack;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryAccent = _resolveSourceAccent(track, isDark);
    final secondaryAccent = MuxisColors.teal(isDark);
    final violetAccent = MuxisColors.violet(isDark);
    final isRadio = track?.source == MusicSource.radio;
    final sourceLabel = _resolveSourceLabel(track);
    final baseAlpha = _glassAlpha(isDark);

    final baseWash = isDark
        ? const Color(0xFF070C16)
        : const Color(0xFFF3F9FA);
    final secWash = isDark
        ? MuxisColors.secondaryBg(true)
        : const Color(0xFFFFFFFF);

    final outerCard = MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.all(1.3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              primaryAccent.withOpacity(_isHovered ? 0.72 : 0.52),
              Colors.white.withOpacity(isDark ? 0.24 : 0.75),
              secondaryAccent.withOpacity(_isHovered ? 0.62 : 0.40),
              violetAccent.withOpacity(0.44),
            ],
          ),
          boxShadow: [
            BoxShadow(
              color: primaryAccent.withOpacity(_isHovered ? 0.26 : 0.16),
              blurRadius: 18,
              spreadRadius: 0.5,
            ),
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.34 : 0.12),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22.7),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: Stack(
              children: [
                // Subtle internal aurora mesh wash layered over transparent canvas
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          secWash.withOpacity(baseAlpha),
                          baseWash.withOpacity((baseAlpha + 0.08).clamp(0, 1)),
                        ],
                      ),
                    ),
                  ),
                ),
                // Soft luminous ambient orb glowing behind artwork & title
                Positioned(
                  left: -26,
                  top: -28,
                  child: IgnorePointer(
                    child: Container(
                      width: 146,
                      height: 112,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            primaryAccent.withOpacity(isDark ? 0.24 : 0.18),
                            secondaryAccent.withOpacity(0.08),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // Top specular liquid glass highlight
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 36,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.white.withOpacity(isDark ? 0.14 : 0.42),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // Foreground layout
                Padding(
                  padding: const EdgeInsets.fromLTRB(13, 11, 11, 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Header: Artwork + Track Metadata + Glass Window Controls
                      Row(
                        children: [
                          _MiniArtworkOrb(
                            track: track,
                            isPlaying: playback.isPlaying,
                            isRadio: isRadio,
                            accent: primaryAccent,
                            secondaryAccent: secondaryAccent,
                            isDark: isDark,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    if (sourceLabel != null)
                                      Container(
                                        margin: const EdgeInsets.only(right: 6),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: primaryAccent.withOpacity(
                                            isDark ? 0.22 : 0.16,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border: Border.all(
                                            color: primaryAccent.withOpacity(
                                              0.42,
                                            ),
                                            width: 0.7,
                                          ),
                                        ),
                                        child: Text(
                                          sourceLabel,
                                          style: TextStyle(
                                            fontSize: 9,
                                            letterSpacing: 0.5,
                                            fontWeight: FontWeight.w800,
                                            color: isDark
                                                ? primaryAccent
                                                : primaryAccent.withOpacity(
                                                    0.92,
                                                  ),
                                          ),
                                        ),
                                      ),
                                    Expanded(
                                      child: Text(
                                        track?.title ?? 'MUXIS Ready',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13.5,
                                          letterSpacing: -0.2,
                                          color: MuxisColors.textPrimary(
                                            isDark,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  track?.artist ??
                                      'Select a song or radio stream',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: MuxisColors.textSecondary(
                                      isDark,
                                    ).withOpacity(0.88),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          // Glassmorphic Top Chrome Pill
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 3,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white.withOpacity(0.06)
                                  : Colors.black.withOpacity(0.05),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: Colors.white.withOpacity(
                                  isDark ? 0.10 : 0.35,
                                ),
                                width: 0.8,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _MiniWindowBtn(
                                  icon: Icons.blur_on_rounded,
                                  tooltip: _glassLabel,
                                  isDark: isDark,
                                  accentColor: _glassTier == 0
                                      ? secondaryAccent
                                      : null,
                                  onPressed: _cycleGlassTier,
                                ),
                                if (_isDesktopOS)
                                  _MiniWindowBtn(
                                    icon: _alwaysOnTop
                                        ? Icons.push_pin_rounded
                                        : Icons.push_pin_outlined,
                                    tooltip: _alwaysOnTop
                                        ? 'Pinned On Top'
                                        : 'Unpinned',
                                    isDark: isDark,
                                    accentColor: _alwaysOnTop
                                        ? primaryAccent
                                        : null,
                                    onPressed: _togglePinOnTop,
                                  ),
                                if (widget.onMinimizeToTaskbar != null)
                                  _MiniWindowBtn(
                                    icon: Icons.remove_rounded,
                                    tooltip: 'Minimize to Taskbar',
                                    isDark: isDark,
                                    onPressed: widget.onMinimizeToTaskbar!,
                                  ),
                                if (widget.onExpandFull != null)
                                  _MiniWindowBtn(
                                    icon: Icons.open_in_full_rounded,
                                    tooltip: 'Restore Full Window',
                                    isDark: isDark,
                                    accentColor: primaryAccent,
                                    onPressed: widget.onExpandFull!,
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // Footer: Interactive Scrubber + Clock + Transport Console
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _MiniScrubber(
                                  fraction: isRadio
                                      ? 1.0
                                      : playback.progressFraction,
                                  isRadio: isRadio,
                                  isHovered: _isHovered,
                                  primaryAccent: primaryAccent,
                                  secondaryAccent: secondaryAccent,
                                  isDark: isDark,
                                  onSeekFraction:
                                      (!isRadio &&
                                          playback.duration.inMilliseconds > 0)
                                      ? (frac) {
                                          final ms =
                                              (frac *
                                                      playback
                                                          .duration
                                                          .inMilliseconds)
                                                  .round();
                                          audioService.seek(
                                            Duration(milliseconds: ms),
                                          );
                                        }
                                      : null,
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      isRadio
                                          ? 'LIVE STREAM'
                                          : _formatClock(playback.position),
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: isRadio
                                            ? primaryAccent
                                            : MuxisColors.textMuted(isDark),
                                      ),
                                    ),
                                    if (!isRadio)
                                      Text(
                                        _formatClock(playback.duration),
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: MuxisColors.textMuted(isDark),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          _MiniTransportCluster(
                            track: track,
                            playback: playback,
                            audioService: audioService,
                            primaryAccent: primaryAccent,
                            secondaryAccent: secondaryAccent,
                            isDark: isDark,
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
      ),
    );

    if (_isDesktopOS) {
      return DragToMoveArea(child: outerCard);
    }
    return outerCard;
  }
}

class _MiniArtworkOrb extends StatelessWidget {
  final Track? track;
  final bool isPlaying;
  final bool isRadio;
  final Color accent;
  final Color secondaryAccent;
  final bool isDark;

  const _MiniArtworkOrb({
    required this.track,
    required this.isPlaying,
    required this.isRadio,
    required this.accent,
    required this.secondaryAccent,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 54,
      height: 54,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withOpacity(0.32),
            secondaryAccent.withOpacity(0.18),
          ],
        ),
        border: Border.all(
          color: accent.withOpacity(isPlaying ? 0.55 : 0.25),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withOpacity(isPlaying ? 0.34 : 0.14),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: track?.artworkUrl != null && track!.artworkUrl!.isNotEmpty
                ? Image.network(
                    track!.artworkUrl!,
                    width: 54,
                    height: 54,
                    cacheWidth: 162,
                    cacheHeight: 162,
                    gaplessPlayback: true,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _fallbackArt(),
                  )
                : _fallbackArt(),
          ),
          if (isPlaying)
            Positioned(
              right: 4,
              bottom: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.65),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: _MiniEqualizerBars(color: accent),
              ),
            ),
        ],
      ),
    );
  }

  Widget _fallbackArt() {
    if (isRadio) {
      return Center(
        child: Icon(Icons.radio_rounded, color: accent, size: 26),
      );
    }
    return Image.asset(
      'assets/brand/muxis_mark_square.png',
      fit: BoxFit.cover,
    );
  }
}

class _MiniEqualizerBars extends StatefulWidget {
  final Color color;

  const _MiniEqualizerBars({required this.color});

  @override
  State<_MiniEqualizerBars> createState() => _MiniEqualizerBarsState();
}

class _MiniEqualizerBarsState extends State<_MiniEqualizerBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        final t = _ctrl.value;
        final h1 = 4.0 + 7.0 * t;
        final h2 = 4.0 + 7.0 * (1.0 - (t - 0.5).abs() * 2);
        final h3 = 4.0 + 7.0 * (1.0 - t);
        return SizedBox(
          width: 11,
          height: 11,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _bar(h1),
              _bar(h2),
              _bar(h3),
            ],
          ),
        );
      },
    );
  }

  Widget _bar(double height) {
    return Container(
      width: 2.3,
      height: height,
      decoration: BoxDecoration(
        color: widget.color,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}

class _MiniScrubber extends StatelessWidget {
  final double fraction;
  final bool isRadio;
  final bool isHovered;
  final Color primaryAccent;
  final Color secondaryAccent;
  final bool isDark;
  final ValueChanged<double>? onSeekFraction;

  const _MiniScrubber({
    required this.fraction,
    required this.isRadio,
    required this.isHovered,
    required this.primaryAccent,
    required this.secondaryAccent,
    required this.isDark,
    this.onSeekFraction,
  });

  @override
  Widget build(BuildContext context) {
    final clamped = fraction.clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth <= 0 ? 1.0 : constraints.maxWidth;
        void emit(Offset localPos) {
          if (onSeekFraction == null) return;
          onSeekFraction!((localPos.dx / maxW).clamp(0.0, 1.0));
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: onSeekFraction == null
              ? null
              : (d) => emit(d.localPosition),
          onHorizontalDragUpdate: onSeekFraction == null
              ? null
              : (d) => emit(d.localPosition),
          child: SizedBox(
            height: 14,
            child: Center(
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.centerLeft,
                children: [
                  Container(
                    height: isHovered ? 5 : 4,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      color: isDark
                          ? Colors.white.withOpacity(0.14)
                          : Colors.black.withOpacity(0.10),
                    ),
                  ),
                  FractionallySizedBox(
                    widthFactor: clamped,
                    child: Container(
                      height: isHovered ? 5 : 4,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        gradient: LinearGradient(
                          colors: isRadio
                              ? [
                                  MuxisColors.neonGreen,
                                  MuxisColors.cyberTeal,
                                  MuxisColors.coralPulse,
                                ]
                              : [primaryAccent, secondaryAccent],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: primaryAccent.withOpacity(0.45),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!isRadio && isHovered && onSeekFraction != null)
                    Positioned(
                      left: (maxW * clamped - 5).clamp(0.0, maxW - 10),
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white,
                          boxShadow: [
                            BoxShadow(
                              color: primaryAccent.withOpacity(0.75),
                              blurRadius: 6,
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
      },
    );
  }
}

class _MiniTransportCluster extends StatelessWidget {
  final Track? track;
  final PlaybackState playback;
  final AudioPlaybackService audioService;
  final Color primaryAccent;
  final Color secondaryAccent;
  final bool isDark;

  const _MiniTransportCluster({
    required this.track,
    required this.playback,
    required this.audioService,
    required this.primaryAccent,
    required this.secondaryAccent,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final onBtnColor =
        primaryAccent.computeLuminance() > 0.44 ? Colors.black : Colors.white;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 28, height: 28),
          icon: Icon(
            (track?.isFavorite ?? false)
                ? Icons.favorite_rounded
                : Icons.favorite_border_rounded,
            size: 16,
            color: (track?.isFavorite ?? false)
                ? MuxisColors.coralPulse
                : MuxisColors.textMuted(isDark),
          ),
          tooltip: 'Favorite',
          onPressed:
              track == null ? null : audioService.toggleFavoriteCurrentTrack,
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 28, height: 28),
          icon: Icon(
            Icons.skip_previous_rounded,
            size: 20,
            color: MuxisColors.textPrimary(isDark),
          ),
          tooltip: 'Previous',
          onPressed: audioService.playPrevious,
        ),
        const SizedBox(width: 2),
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [primaryAccent, secondaryAccent],
            ),
            boxShadow: [
              BoxShadow(
                color: primaryAccent.withOpacity(0.45),
                blurRadius: 10,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: IconButton(
            padding: EdgeInsets.zero,
            icon: playback.isLoading
                ? SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: onBtnColor,
                    ),
                  )
                : Icon(
                    playback.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: 20,
                    color: onBtnColor,
                  ),
            tooltip: playback.isPlaying ? 'Pause' : 'Play',
            onPressed: audioService.togglePlay,
          ),
        ),
        const SizedBox(width: 2),
        IconButton(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 28, height: 28),
          icon: Icon(
            Icons.skip_next_rounded,
            size: 20,
            color: MuxisColors.textPrimary(isDark),
          ),
          tooltip: 'Next',
          onPressed: audioService.playNext,
        ),
      ],
    );
  }
}

class _MiniWindowBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool isDark;
  final Color? accentColor;
  final VoidCallback onPressed;

  const _MiniWindowBtn({
    required this.icon,
    required this.tooltip,
    required this.isDark,
    required this.onPressed,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 26, height: 26),
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(
        icon,
        size: 14.5,
        color: accentColor ?? MuxisColors.textSecondary(isDark),
      ),
    );
  }
}
