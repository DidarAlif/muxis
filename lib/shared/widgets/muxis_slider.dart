import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/muxis_colors.dart';

class MuxisSlider extends StatefulWidget {
  final double value; // 0.0 to 1.0
  final double bufferedValue; // 0.0 to 1.0
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;
  final double height;
  final bool showThumbAlways;
  final Color? accentColor;

  const MuxisSlider({
    super.key,
    required this.value,
    this.bufferedValue = 0.0,
    required this.onChanged,
    this.onChangeEnd,
    this.height = 18,
    this.showThumbAlways = false,
    this.accentColor,
  });

  @override
  State<MuxisSlider> createState() => _MuxisSliderState();
}

class _MuxisSliderState extends State<MuxisSlider> {
  bool _isHovered = false;
  bool _isDragging = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (details) {
          setState(() => _isDragging = true);
          _handleSeek(details.localPosition.dx, context.size!.width);
        },
        onHorizontalDragUpdate: (details) {
          _handleSeek(details.localPosition.dx, context.size!.width);
        },
        onHorizontalDragEnd: (details) {
          setState(() => _isDragging = false);
          widget.onChangeEnd?.call(widget.value);
        },
        onTapDown: (details) {
          _handleSeek(details.localPosition.dx, context.size!.width);
          widget.onChangeEnd?.call(widget.value);
        },
        child: SizedBox(
          height: widget.height,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final activeWidth = (widget.value.clamp(0.0, 1.0) * width);
              final bufferedWidth =
                  (widget.bufferedValue.clamp(0.0, 1.0) * width);
              final showThumb =
                  _isHovered || _isDragging || widget.showThumbAlways;

              return Stack(
                alignment: Alignment.centerLeft,
                children: [
                  // Base Inactive Track
                  Container(
                    width: width,
                    height: _isHovered || _isDragging ? 5 : 4,
                    decoration: BoxDecoration(
                      color: isDark
                          ? MuxisColors.subtleBorderDark
                          : MuxisColors.subtleBorderLight,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),

                  // Buffered Track
                  if (bufferedWidth > 0)
                    Container(
                      width: bufferedWidth,
                      height: _isHovered || _isDragging ? 5 : 4,
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0x334FACFE)
                            : const Color(0x4D4FACFE),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),

                  // Active Track (Theme-aware Accent -> Secondary gradient)
                  Container(
                    width: activeWidth,
                    height: _isHovered || _isDragging ? 5 : 4,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          widget.accentColor ?? MuxisColors.accent(isDark),
                          MuxisColors.teal(isDark),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(3),
                      boxShadow: _isHovered || _isDragging
                          ? [
                              BoxShadow(
                                color: (widget.accentColor ??
                                        MuxisColors.accent(isDark))
                                    .withOpacity(0.42),
                                blurRadius: 8,
                                offset: const Offset(0, 0),
                              ),
                            ]
                          : null,
                    ),
                  ),

                  // Scrubber Thumb
                  if (showThumb)
                    Positioned(
                      left: (activeWidth - 7).clamp(0.0, width - 14),
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: widget.accentColor ??
                                MuxisColors.accent(isDark),
                            width: 2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: (widget.accentColor ??
                                      MuxisColors.accent(isDark))
                                  .withOpacity(0.5),
                              blurRadius: 10,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  void _handleSeek(double localX, double totalWidth) {
    if (totalWidth <= 0) return;
    final frac = (localX / totalWidth).clamp(0.0, 1.0);
    widget.onChanged(frac);
  }
}

/// Tactile braided / waving-rope progress scrubber.
///
/// The played span flows as a dual-strand sinusoidal wave that animates while
/// playback is active and relaxes smoothly into a calm tensioned cord on pause,
/// paired with a buffered indicator and a glowing crystal bead thumb.
class MuxisWaveProgressBar extends StatefulWidget {
  final double value;
  final double bufferedValue;
  final bool isPlaying;
  final Color? accentColor;
  final Color? secondaryColor;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;
  final double height;

  const MuxisWaveProgressBar({
    super.key,
    required this.value,
    this.bufferedValue = 0.0,
    this.isPlaying = false,
    this.accentColor,
    this.secondaryColor,
    required this.onChanged,
    this.onChangeEnd,
    this.height = 28,
  });

  @override
  State<MuxisWaveProgressBar> createState() => _MuxisWaveProgressBarState();
}

class _MuxisWaveProgressBarState extends State<MuxisWaveProgressBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveCtrl;
  bool _isHovered = false;
  bool _isDragging = false;

  @override
  void initState() {
    super.initState();
    _waveCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1900),
    );
    if (widget.isPlaying) {
      _waveCtrl.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant MuxisWaveProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_waveCtrl.isAnimating) {
      _waveCtrl.repeat();
    } else if (!widget.isPlaying && _waveCtrl.isAnimating) {
      _waveCtrl.stop();
    }
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    super.dispose();
  }

  void _seekAt(double localX, double width) {
    if (width <= 0) return;
    widget.onChanged((localX / width).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = widget.accentColor ?? MuxisColors.accent(isDark);
    final secondary = widget.secondaryColor ?? MuxisColors.teal(isDark);
    final violet = MuxisColors.violet(isDark);
    final trackColor = isDark
        ? Colors.white.withValues(alpha: 0.16)
        : Colors.black.withValues(alpha: 0.14);
    final bufferColor = secondary.withValues(alpha: isDark ? 0.28 : 0.24);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth <= 0 ? 1.0 : constraints.maxWidth;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (d) {
              setState(() => _isDragging = true);
              _seekAt(d.localPosition.dx, width);
            },
            onHorizontalDragUpdate: (d) => _seekAt(d.localPosition.dx, width),
            onHorizontalDragEnd: (_) {
              setState(() => _isDragging = false);
              widget.onChangeEnd?.call(widget.value);
            },
            onTapDown: (d) {
              _seekAt(d.localPosition.dx, width);
              widget.onChangeEnd?.call(widget.value);
            },
            child: SizedBox(
              height: widget.height,
              width: width,
              child: AnimatedBuilder(
                animation: _waveCtrl,
                builder: (_, __) {
                  return CustomPaint(
                    painter: _WaveRopePainter(
                      value: widget.value.clamp(0.0, 1.0),
                      buffered: widget.bufferedValue.clamp(0.0, 1.0),
                      phase: _waveCtrl.value * math.pi * 2,
                      isPlaying: widget.isPlaying,
                      isActiveTouch: _isHovered || _isDragging,
                      primary: primary,
                      secondary: secondary,
                      violet: violet,
                      trackColor: trackColor,
                      bufferColor: bufferColor,
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

class _WaveRopePainter extends CustomPainter {
  final double value;
  final double buffered;
  final double phase;
  final bool isPlaying;
  final bool isActiveTouch;
  final Color primary;
  final Color secondary;
  final Color violet;
  final Color trackColor;
  final Color bufferColor;

  _WaveRopePainter({
    required this.value,
    required this.buffered,
    required this.phase,
    required this.isPlaying,
    required this.isActiveTouch,
    required this.primary,
    required this.secondary,
    required this.violet,
    required this.trackColor,
    required this.bufferColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height * 0.5;
    final activeX = (value * size.width).clamp(0.0, size.width).toDouble();
    final bufferedX = (buffered * size.width).clamp(0.0, size.width).toDouble();
    final strokeW = isActiveTouch ? 4.2 : 3.4;

    // 1. Tensioned cord unplayed track + twisted subtle notches
    if (activeX < size.width) {
      final basePaint = Paint()
        ..color = trackColor
        ..strokeWidth = 2.8
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      canvas.drawLine(Offset(activeX, cy), Offset(size.width, cy), basePaint);
    }

    // 2. Buffered span
    if (bufferedX > activeX) {
      final bufPaint = Paint()
        ..color = bufferColor
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      canvas.drawLine(Offset(activeX, cy), Offset(bufferedX, cy), bufPaint);
    }

    // 3. Active waving braided rope along [0..activeX]
    if (activeX > 1.5) {
      final amp = isPlaying ? (isActiveTouch ? 4.8 : 4.0) : 1.8;
      const wavelength = 24.0;
      final step = 2.0;

      final mainPath = Path();
      final braidPath = Path();
      for (double x = 0; x <= activeX; x += step) {
        final fadeIn = (x / 10.0).clamp(0.0, 1.0);
        final fadeOut = ((activeX - x) / 8.0).clamp(0.0, 1.0);
        final env = fadeIn * fadeOut;
        final angle = (x / wavelength) * math.pi * 2 - phase;
        final y1 = cy + math.sin(angle) * amp * env;
        final y2 = cy + math.sin(angle + math.pi) * (amp * 0.65) * env;
        if (x == 0) {
          mainPath.moveTo(x, y1);
          braidPath.moveTo(x, y2);
        } else {
          mainPath.lineTo(x, y1);
          braidPath.lineTo(x, y2);
        }
      }
      mainPath.lineTo(activeX, cy);
      braidPath.lineTo(activeX, cy);

      final ropeShader = LinearGradient(
        colors: [primary, secondary, violet],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

      // Companion braided shadow rope strand
      canvas.drawPath(
        braidPath,
        Paint()
          ..color = secondary.withValues(alpha: 0.34)
          ..strokeWidth = strokeW * 0.68
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke,
      );

      // Luminous outer aura on active rope
      canvas.drawPath(
        mainPath,
        Paint()
          ..shader = ropeShader
          ..strokeWidth = strokeW + 3.2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.0),
      );

      // Crisp primary waving rope strand
      canvas.drawPath(
        mainPath,
        Paint()
          ..shader = ropeShader
          ..strokeWidth = strokeW
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke,
      );
    }

    // 4. Tactile crystal pearl thumb knot at activeX
    final thumbX = activeX
        .clamp(6.0, math.max(6.0, size.width - 6.0))
        .toDouble();
    final thumbR = isActiveTouch ? 7.6 : 5.6;
    canvas.drawCircle(
      Offset(thumbX, cy),
      thumbR + 3.5,
      Paint()
        ..color = primary.withValues(alpha: isActiveTouch ? 0.45 : 0.25)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawCircle(
      Offset(thumbX, cy),
      thumbR,
      Paint()..color = Colors.white,
    );
    canvas.drawCircle(
      Offset(thumbX, cy),
      thumbR,
      Paint()
        ..color = primary
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _WaveRopePainter oldDelegate) {
    return oldDelegate.value != value ||
        oldDelegate.buffered != buffered ||
        oldDelegate.phase != phase ||
        oldDelegate.isPlaying != isPlaying ||
        oldDelegate.isActiveTouch != isActiveTouch ||
        oldDelegate.primary != primary;
  }
}
