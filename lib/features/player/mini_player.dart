import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import '../../app/theme/muxis_colors.dart';
import '../../core/audio/audio_playback_service.dart';
import '../../core/audio/playback_state.dart';
import '../../shared/models/track.dart';

/// Compact, translucent crystal-glass floating Mini-Player for Windows & macOS.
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
  // 0 = Crystal Ultra-Transparent (14%), 1 = Sheer Frost (24%, default), 2 = Smoked (48%)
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
        return isDark ? 0.14 : 0.18;
      case 2:
        return isDark ? 0.48 : 0.56;
      default:
        return isDark ? 0.24 : 0.30;
    }
  }

  String get _glassLabel {
    switch (_glassTier) {
      case 0:
        return 'Transparency: Ultra Crystal (14%)';
      case 2:
        return 'Transparency: Smoked Glass (48%)';
      default:
        return 'Transparency: Sheer Frost (24%)';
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
        ? const Color(0xFF060B15)
        : const Color(0xFFF6FBFC);
    final secWash = isDark
        ? MuxisColors.secondaryBg(true)
        : const Color(0xFFFFFFFF);
    final textShadow = Shadow(
      color: isDark
          ? Colors.black.withOpacity(0.72)
          : Colors.white.withOpacity(0.85),
      blurRadius: 8,
    );

    final outerCard = MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.all(1.25),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              primaryAccent.withOpacity(_isHovered ? 0.85 : 0.62),
              Colors.white.withOpacity(isDark ? 0.34 : 0.82),
              secondaryAccent.withOpacity(_isHovered ? 0.75 : 0.50),
              violetAccent.withOpacity(0.55),
            ],
          ),
          boxShadow: [
            BoxShadow(
              color: primaryAccent.withOpacity(_isHovered ? 0.24 : 0.14),
              blurRadius: 16,
              spreadRadius: 0.4,
            ),
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.26 : 0.10),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24.75),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Stack(
              children: [
                // Crystal translucent base tint so background desktop shows through
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24.75),
                      border: Border.all(
                        color: Colors.white.withOpacity(isDark ? 0.16 : 0.58),
                        width: 0.7,
                      ),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          secWash.withOpacity(baseAlpha),
                          baseWash.withOpacity((baseAlpha + 0.05).clamp(0, 1)),
                        ],
                      ),
                    ),
                  ),
                ),
                // Soft ambient aurora orb radiating subtly from artwork area
                Positioned(
                  left: -24,
                  top: -26,
                  child: IgnorePointer(
                    child: Container(
                      width: 158,
                      height: 118,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            primaryAccent.withOpacity(isDark ? 0.22 : 0.16),
                            secondaryAccent.withOpacity(0.08),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // Secondary prism highlight bottom-right
                Positioned(
                  right: -20,
                  bottom: -32,
                  child: IgnorePointer(
                    child: Container(
                      width: 120,
                      height: 92,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            violetAccent.withOpacity(isDark ? 0.16 : 0.12),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // Top crystal glass specular glint
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 32,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.white.withOpacity(isDark ? 0.15 : 0.40),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // Subtle animated liquid spectrum ribbon behind bottom controls
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 0,
                  height: 36,
                  child: IgnorePointer(
                    child: _MiniSpectrumRibbon(
                      isPlaying: playback.isPlaying,
                      primaryAccent: primaryAccent,
                      secondaryAccent: secondaryAccent,
                      violetAccent: violetAccent,
                    ),
                  ),
                ),
                // Foreground layout
                Padding(
                  padding: const EdgeInsets.fromLTRB(13, 12, 12, 11),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Header Row: Glowing Artwork + Track Info + Floating Window Chrome
                      Row(
                        children: [
                          _MiniArtworkOrb(
                            track: track,
                            isPlaying: playback.isPlaying,
                            isRadio: isRadio,
                            accent: primaryAccent,
                            secondaryAccent: secondaryAccent,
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
                                              0.48,
                                            ),
                                            width: 0.75,
                                          ),
                                        ),
                                        child: Text(
                                          sourceLabel,
                                          style: TextStyle(
                                            fontSize: 8.8,
                                            letterSpacing: 0.55,
                                            fontWeight: FontWeight.w800,
                                            color: isDark
                                                ? primaryAccent
                                                : primaryAccent.withOpacity(
                                                    0.94,
                                                  ),
                                          ),
                                        ),
                                      ),
                                    Expanded(
                                      child: Text(
                                        track?.title ?? 'MUXIS Crystal Ready',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13.8,
                                          letterSpacing: -0.25,
                                          color: MuxisColors.textPrimary(
                                            isDark,
                                          ),
                                          shadows: [textShadow],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  track?.artist ??
                                      'Play any track, mix or radio stream',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: MuxisColors.textSecondary(
                                      isDark,
                                    ).withOpacity(0.92),
                                    shadows: [textShadow],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          // Translucent Pill Chrome Toolbar
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white.withOpacity(
                                      _isHovered ? 0.11 : 0.06,
                                    )
                                  : Colors.black.withOpacity(
                                      _isHovered ? 0.08 : 0.04,
                                    ),
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: Colors.white.withOpacity(
                                  isDark ? 0.16 : 0.45,
                                ),
                                width: 0.75,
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
                                      : (_glassTier == 1
                                            ? primaryAccent.withOpacity(0.9)
                                            : null),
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
                      const SizedBox(height: 11),

                      // Footer: Interactive Liquid Scrubber + Tabular Clock + Transport Console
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
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                        color: isRadio
                                            ? primaryAccent
                                            : MuxisColors.textSecondary(
                                                isDark,
                                              ).withOpacity(0.82),
                                        shadows: [textShadow],
                                      ),
                                    ),
                                    if (!isRadio)
                                      Text(
                                        _formatClock(playback.duration),
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                          color: MuxisColors.textSecondary(
                                            isDark,
                                          ).withOpacity(0.82),
                                          shadows: [textShadow],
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

class _MiniSpectrumRibbon extends StatefulWidget {
  final bool isPlaying;
  final Color primaryAccent;
  final Color secondaryAccent;
  final Color violetAccent;

  const _MiniSpectrumRibbon({
    required this.isPlaying,
    required this.primaryAccent,
    required this.secondaryAccent,
    required this.violetAccent,
  });

  @override
  State<_MiniSpectrumRibbon> createState() => _MiniSpectrumRibbonState();
}

class _MiniSpectrumRibbonState extends State<_MiniSpectrumRibbon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    if (widget.isPlaying) {
      _ctrl.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant _MiniSpectrumRibbon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_ctrl.isAnimating) {
      _ctrl.repeat();
    } else if (!widget.isPlaying && _ctrl.isAnimating) {
      _ctrl.stop();
    }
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
        return CustomPaint(
          painter: _SpectrumRibbonPainter(
            phase: _ctrl.value * math.pi * 2,
            isPlaying: widget.isPlaying,
            primaryAccent: widget.primaryAccent,
            secondaryAccent: widget.secondaryAccent,
            violetAccent: widget.violetAccent,
          ),
        );
      },
    );
  }
}

class _SpectrumRibbonPainter extends CustomPainter {
  final double phase;
  final bool isPlaying;
  final Color primaryAccent;
  final Color secondaryAccent;
  final Color violetAccent;

  _SpectrumRibbonPainter({
    required this.phase,
    required this.isPlaying,
    required this.primaryAccent,
    required this.secondaryAccent,
    required this.violetAccent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const barCount = 22;
    final barW = size.width / (barCount * 1.8);
    final step = size.width / barCount;

    for (int i = 0; i < barCount; i++) {
      final norm = i / (barCount - 1);
      final wave = isPlaying
          ? 0.30 +
                0.70 *
                    ((math.sin(phase + i * 0.55) +
                            math.cos(phase * 1.5 - i * 0.35)) *
                        0.25 +
                        0.5)
          : 0.16;
      final h = (size.height * 0.72 * wave).clamp(3.0, size.height);
      final color = Color.lerp(
        Color.lerp(primaryAccent, secondaryAccent, norm) ?? primaryAccent,
        violetAccent,
        norm * 0.45,
      )!
          .withOpacity(isPlaying ? 0.24 : 0.08);
      final paint = Paint()..color = color;
      final x = i * step + (step - barW) * 0.5;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, size.height - h, barW, h),
        const Radius.circular(3),
      );
      canvas.drawRRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SpectrumRibbonPainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.isPlaying != isPlaying ||
        oldDelegate.primaryAccent != primaryAccent;
  }
}

class _MiniArtworkOrb extends StatelessWidget {
  final Track? track;
  final bool isPlaying;
  final bool isRadio;
  final Color accent;
  final Color secondaryAccent;

  const _MiniArtworkOrb({
    required this.track,
    required this.isPlaying,
    required this.isRadio,
    required this.accent,
    required this.secondaryAccent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withOpacity(0.45),
            secondaryAccent.withOpacity(0.24),
          ],
        ),
        border: Border.all(
          color: accent.withOpacity(isPlaying ? 0.70 : 0.32),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withOpacity(isPlaying ? 0.38 : 0.16),
            blurRadius: 14,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(15),
            child: track?.artworkUrl != null && track!.artworkUrl!.isNotEmpty
                ? Image.network(
                    track!.artworkUrl!,
                    width: 56,
                    height: 56,
                    cacheWidth: 168,
                    cacheHeight: 168,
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
                  color: Colors.black.withOpacity(0.68),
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
      duration: const Duration(milliseconds: 680),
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
                          ? Colors.white.withOpacity(0.16)
                          : Colors.black.withOpacity(0.12),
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
                            color: primaryAccent.withOpacity(0.55),
                            blurRadius: 7,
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
                              color: primaryAccent.withOpacity(0.8),
                              blurRadius: 7,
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
        const SizedBox(width: 3),
        Container(
          width: 35,
          height: 35,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [primaryAccent, secondaryAccent],
            ),
            boxShadow: [
              BoxShadow(
                color: primaryAccent.withOpacity(0.52),
                blurRadius: 12,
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
        const SizedBox(width: 3),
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
