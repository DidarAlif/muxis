import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../core/audio/dsp/equalizer_node.dart';

const List<String> kStudioEqPresets = [
  'Prismatic Neon',
  'Sub-Bass Thump',
  'Vocal Clarity',
  'Electronic & EDM',
  'Rock & Metal',
  'Jazz & Acoustic',
  'Lo-Fi Warmth',
  'Flat',
];

String formatEqFreqLabel(int hz) {
  if (hz >= 1000) {
    return '${(hz / 1000).toInt()}k';
  }
  return '$hz';
}

/// Machined anodized rack chassis card with corner hex bolts and brushed bezel.
class MechanicalChassisCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color accentColor;
  final bool showScrews;
  final double borderRadius;

  const MechanicalChassisCard({
    super.key,
    required this.child,
    required this.accentColor,
    this.padding = const EdgeInsets.all(14),
    this.showScrews = true,
    this.borderRadius = 18,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final topSurface = isDark
        ? const Color(0xFF181E29)
        : const Color(0xFFE7ECF4);
    final bottomSurface = isDark
        ? const Color(0xFF0D1118)
        : const Color(0xFFD4DCE8);
    final outerBorder = isDark
        ? const Color(0xFF2E384B)
        : const Color(0xFFAEB9CB);
    final innerBevel = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.white.withValues(alpha: 0.72);

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [topSurface, bottomSurface],
        ),
        border: Border.all(color: outerBorder, width: 1.25),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.16),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
          BoxShadow(
            color: accentColor.withValues(alpha: isDark ? 0.06 : 0.04),
            blurRadius: 18,
            spreadRadius: -4,
          ),
        ],
      ),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius - 1),
          border: Border.all(color: innerBevel, width: 0.8),
        ),
        child: Stack(
          children: [
            Padding(padding: padding, child: child),
            if (showScrews) ...[
              Positioned(
                top: 7,
                left: 7,
                child: _HexRackScrew(isDark: isDark),
              ),
              Positioned(
                top: 7,
                right: 7,
                child: _HexRackScrew(isDark: isDark),
              ),
              Positioned(
                bottom: 7,
                left: 7,
                child: _HexRackScrew(isDark: isDark),
              ),
              Positioned(
                bottom: 7,
                right: 7,
                child: _HexRackScrew(isDark: isDark),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HexRackScrew extends StatelessWidget {
  final bool isDark;
  const _HexRackScrew({required this.isDark});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size.square(9),
      painter: _ScrewPainter(isDark: isDark),
    );
  }
}

class _ScrewPainter extends CustomPainter {
  final bool isDark;
  _ScrewPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;
    final fill = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.35),
        colors: isDark
            ? [const Color(0xFF49546A), const Color(0xFF1A202B)]
            : [const Color(0xFFF6F9FC), const Color(0xFF8C98AB)],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r, fill);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = Colors.black.withValues(alpha: 0.45),
    );
    final slotPaint = Paint()
      ..color = isDark ? const Color(0xFF0A0D12) : const Color(0xFF485366)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(c.dx - r * 0.45, c.dy - r * 0.45),
      Offset(c.dx + r * 0.45, c.dy + r * 0.45),
      slotPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ScrewPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}

/// Tactile brushed-aluminum rotary potentiometer knob with knurled outer collar,
/// 270-degree LED calibration arc, mouse wheel support, vertical drag, and double-tap reset.
class MechanicalRotaryKnob extends StatelessWidget {
  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final double defaultValue;
  final Color activeColor;
  final bool enabled;
  final bool bipolar;
  final double size;
  final ValueChanged<double> onChanged;

  const MechanicalRotaryKnob({
    super.key,
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.activeColor,
    required this.onChanged,
    this.defaultValue = 0.0,
    this.enabled = true,
    this.bipolar = false,
    this.size = 70,
  });

  double get _normalized => ((value - min) / (max - min)).clamp(0.0, 1.0);

  void _applyDelta(double deltaPixels) {
    if (!enabled) return;
    final span = max - min;
    final next = (value + deltaPixels * span / 155.0).clamp(min, max);
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelColor = isDark
        ? const Color(0xFFB5C0D4)
        : const Color(0xFF445169);
    final visorBg = isDark
        ? const Color(0xFF070A0F)
        : const Color(0xFF17202E);
    final effectiveColor = enabled
        ? activeColor
        : (isDark ? const Color(0xFF566074) : const Color(0xFF8390A3));

    return Listener(
      onPointerSignal: (event) {
        if (!enabled) return;
        if (event is PointerScrollEvent) {
          final step = (max - min) * (event.scrollDelta.dy > 0 ? -0.04 : 0.04);
          onChanged((value + step).clamp(min, max));
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: (d) => _applyDelta(-d.delta.dy),
        onHorizontalDragUpdate: (d) => _applyDelta(d.delta.dx),
        onDoubleTap: () {
          if (enabled) onChanged(defaultValue.clamp(min, max));
        },
        child: Tooltip(
          message: '$label ($valueText) • Drag or double-tap to reset',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9.5,
                  letterSpacing: 1.05,
                  fontWeight: FontWeight.w800,
                  color: labelColor,
                ),
              ),
              const SizedBox(height: 5),
              SizedBox(
                width: size,
                height: size,
                child: CustomPaint(
                  painter: _MechanicalKnobPainter(
                    normalized: _normalized,
                    activeColor: effectiveColor,
                    isDark: isDark,
                    bipolar: bipolar,
                    enabled: enabled,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                decoration: BoxDecoration(
                  color: visorBg,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: effectiveColor.withValues(alpha: enabled ? 0.45 : 0.2),
                    width: 0.9,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.4),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                child: Text(
                  valueText,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: enabled ? activeColor : const Color(0xFF7D889B),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MechanicalKnobPainter extends CustomPainter {
  final double normalized;
  final Color activeColor;
  final bool isDark;
  final bool bipolar;
  final bool enabled;

  _MechanicalKnobPainter({
    required this.normalized,
    required this.activeColor,
    required this.isDark,
    required this.bipolar,
    required this.enabled,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width * 0.48;
    final tickOuterR = outerR;
    final tickInnerR = outerR - 4.5;
    final bodyR = outerR * 0.78;
    final capR = outerR * 0.61;

    const startDeg = 135.0;
    const sweepDeg = 270.0;
    const totalTicks = 21;

    // 1. Calibrated radial scale tick LEDs (270 deg)
    for (int i = 0; i < totalTicks; i++) {
      final frac = i / (totalTicks - 1);
      final rad = (startDeg + frac * sweepDeg) * math.pi / 180.0;
      final isMajor = i == 0 || i == 10 || i == 20;
      final bool lit;
      if (bipolar) {
        lit =
            enabled &&
            ((normalized >= 0.5 && frac >= 0.5 && frac <= normalized + 0.025) ||
                (normalized < 0.5 &&
                    frac <= 0.5 &&
                    frac >= normalized - 0.025));
      } else {
        lit = enabled && frac <= normalized + 0.025;
      }

      final p1 = Offset(
        center.dx + math.cos(rad) * (isMajor ? tickInnerR - 1.5 : tickInnerR),
        center.dy + math.sin(rad) * (isMajor ? tickInnerR - 1.5 : tickInnerR),
      );
      final p2 = Offset(
        center.dx + math.cos(rad) * tickOuterR,
        center.dy + math.sin(rad) * tickOuterR,
      );
      final tickPaint = Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = isMajor ? 2.1 : 1.35
        ..color = lit
            ? activeColor
            : (isDark ? const Color(0xFF2B3548) : const Color(0xFF98A4B7));
      canvas.drawLine(p1, p2, tickPaint);
      if (lit) {
        canvas.drawLine(
          p1,
          p2,
          Paint()
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 3.2
            ..color = activeColor.withValues(alpha: 0.28),
        );
      }
    }

    // 2. Sunken machined socket shadow
    canvas.drawCircle(
      center.translate(0, 2.2),
      bodyR + 1.5,
      Paint()..color = Colors.black.withValues(alpha: isDark ? 0.72 : 0.34),
    );

    // 3. Knurled metal outer skirt (discrete notches around perimeter)
    final skirtRect = Rect.fromCircle(center: center, radius: bodyR);
    canvas.drawCircle(
      center,
      bodyR,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFF3A4356), const Color(0xFF141821)]
              : [const Color(0xFFB8C2D2), const Color(0xFF697489)],
        ).createShader(skirtRect),
    );

    const knurlCount = 24;
    for (int k = 0; k < knurlCount; k++) {
      final kr = (k / knurlCount) * math.pi * 2;
      final kp1 = Offset(
        center.dx + math.cos(kr) * (bodyR - 2.6),
        center.dy + math.sin(kr) * (bodyR - 2.6),
      );
      final kp2 = Offset(
        center.dx + math.cos(kr) * (bodyR + 0.3),
        center.dy + math.sin(kr) * (bodyR + 0.3),
      );
      canvas.drawLine(
        kp1,
        kp2,
        Paint()
          ..strokeWidth = 1.2
          ..color = k.isEven
              ? Colors.black.withValues(alpha: 0.55)
              : Colors.white.withValues(alpha: isDark ? 0.16 : 0.35),
      );
    }

    // 4. Brushed metallic top cap with radial lathe sheen
    final capRect = Rect.fromCircle(center: center, radius: capR);
    canvas.drawCircle(
      center,
      capR,
      Paint()
        ..shader = SweepGradient(
          colors: isDark
              ? const [
                  Color(0xFF28303F),
                  Color(0xFF424E63),
                  Color(0xFF1E2531),
                  Color(0xFF384357),
                  Color(0xFF28303F),
                ]
              : const [
                  Color(0xFFD5DEE9),
                  Color(0xFFF7FAFD),
                  Color(0xFFBAC5D6),
                  Color(0xFFEDF2F8),
                  Color(0xFFD5DEE9),
                ],
        ).createShader(capRect),
    );
    canvas.drawCircle(
      center,
      capR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = Colors.white.withValues(alpha: isDark ? 0.22 : 0.65),
    );

    // 5. Recessed engraved indicator pointer + LED dot
    final pointerAngle = (startDeg + normalized * sweepDeg) * math.pi / 180.0;
    final innerDot = Offset(
      center.dx + math.cos(pointerAngle) * (capR * 0.28),
      center.dy + math.sin(pointerAngle) * (capR * 0.28),
    );
    final tipDot = Offset(
      center.dx + math.cos(pointerAngle) * (capR * 0.84),
      center.dy + math.sin(pointerAngle) * (capR * 0.84),
    );
    canvas.drawLine(
      innerDot,
      tipDot,
      Paint()
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..color = Colors.black.withValues(alpha: 0.65),
    );
    canvas.drawLine(
      innerDot,
      tipDot,
      Paint()
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = enabled ? activeColor : const Color(0xFF8390A3),
    );
    if (enabled) {
      canvas.drawCircle(
        tipDot,
        3.2,
        Paint()..color = activeColor.withValues(alpha: 0.35),
      );
      canvas.drawCircle(tipDot, 1.8, Paint()..color = activeColor);
    }
  }

  @override
  bool shouldRepaint(covariant _MechanicalKnobPainter oldDelegate) {
    return oldDelegate.normalized != normalized ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.isDark != isDark ||
        oldDelegate.bipolar != bipolar ||
        oldDelegate.enabled != enabled;
  }
}

/// Pro-console vertical linear fader strip with recessed track groove, dB ruler ticks,
/// 8-segment LED VU ladder, 3D ridged metallic fader cap, and double-tap 0 dB reset.
class MechanicalChannelFader extends StatelessWidget {
  final String freqLabel;
  final double gainDb; // -12.0 to +12.0
  final bool enabled;
  final Color activeColor;
  final double faderHeight;
  final ValueChanged<double> onChanged;

  const MechanicalChannelFader({
    super.key,
    required this.freqLabel,
    required this.gainDb,
    required this.enabled,
    required this.activeColor,
    required this.onChanged,
    this.faderHeight = 148,
  });

  double _offsetToGain(double localY, double height) {
    const inset = 14.0;
    final usable = (height - inset * 2).clamp(20.0, 400.0);
    final norm = (1.0 - ((localY - inset) / usable)).clamp(0.0, 1.0);
    return ((norm * 24.0) - 12.0).clamp(-12.0, 12.0);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final visorBg = isDark
        ? const Color(0xFF070A0F)
        : const Color(0xFF17202E);
    final formattedGain = gainDb >= 0
        ? '+${gainDb.toStringAsFixed(1)}'
        : gainDb.toStringAsFixed(1);
    final isHot = enabled && gainDb.abs() >= 0.3;

    return Listener(
      onPointerSignal: (event) {
        if (!enabled) return;
        if (event is PointerScrollEvent) {
          final delta = event.scrollDelta.dy > 0 ? -0.5 : 0.5;
          onChanged((gainDb + delta).clamp(-12.0, 12.0));
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(11),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: isDark
                ? [const Color(0xFF131822), const Color(0xFF0B0E14)]
                : [const Color(0xFFDDE4F0), const Color(0xFFCCD5E4)],
          ),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.14),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Digital dB visor
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 2.5),
              decoration: BoxDecoration(
                color: visorBg,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: isHot
                      ? activeColor.withValues(alpha: 0.45)
                      : Colors.white.withValues(alpha: 0.1),
                  width: 0.8,
                ),
              ),
              child: Text(
                formattedGain,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  color: !enabled
                      ? const Color(0xFF6B7487)
                      : (isHot ? activeColor : const Color(0xFFB7C3D6)),
                ),
              ),
            ),
            const SizedBox(height: 6),
            // Slotted vertical track + fader cap + LED meter
            SizedBox(
              height: faderHeight,
              width: 44,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) {
                  if (enabled) onChanged(_offsetToGain(d.localPosition.dy, faderHeight));
                },
                onVerticalDragStart: (d) {
                  if (enabled) onChanged(_offsetToGain(d.localPosition.dy, faderHeight));
                },
                onVerticalDragUpdate: (d) {
                  if (enabled) onChanged(_offsetToGain(d.localPosition.dy, faderHeight));
                },
                onDoubleTap: () {
                  if (enabled) onChanged(0.0);
                },
                child: CustomPaint(
                  painter: _FaderPainter(
                    gainDb: gainDb,
                    activeColor: activeColor,
                    enabled: enabled,
                    isDark: isDark,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            // Engraved frequency plate
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.black.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                freqLabel,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  color: isDark
                      ? const Color(0xFFB6C2D6)
                      : const Color(0xFF334056),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FaderPainter extends CustomPainter {
  final double gainDb;
  final Color activeColor;
  final bool enabled;
  final bool isDark;

  _FaderPainter({
    required this.gainDb,
    required this.activeColor,
    required this.enabled,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 14.0;
    final trackCenterX = size.width * 0.44;
    final topY = inset;
    final botY = size.height - inset;
    final usableH = botY - topY;
    final zeroY = topY + usableH * 0.5;
    final norm = ((gainDb + 12.0) / 24.0).clamp(0.0, 1.0);
    final knobY = botY - norm * usableH;

    // 1. Etched dB calibration ruler ticks on left & right of slot
    for (int step = 0; step <= 8; step++) {
      final y = topY + (usableH * step / 8.0);
      final isCenter = step == 4;
      final isMajor = step % 2 == 0;
      final len = isCenter ? 7.0 : (isMajor ? 5.0 : 3.0);
      final tickColor = isCenter
          ? (enabled ? Colors.amberAccent : const Color(0xFF7B8599))
          : (isDark ? const Color(0xFF3E4A5F) : const Color(0xFF7B889D));
      final p = Paint()
        ..strokeWidth = isCenter ? 1.4 : 0.9
        ..color = tickColor;
      canvas.drawLine(
        Offset(trackCenterX - 5 - len, y),
        Offset(trackCenterX - 4, y),
        p,
      );
      canvas.drawLine(
        Offset(trackCenterX + 4, y),
        Offset(trackCenterX + 5 + len, y),
        p,
      );
    }

    // 2. Recessed metal track slot
    final slotRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(trackCenterX, size.height / 2),
        width: 5.0,
        height: usableH + 8,
      ),
      const Radius.circular(2.5),
    );
    canvas.drawRRect(slotRect, Paint()..color = const Color(0xFF04060A));
    canvas.drawRRect(
      slotRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = Colors.white.withValues(alpha: isDark ? 0.12 : 0.4),
    );

    // 3. Glowing center fill from 0 dB detent to current fader position
    if (enabled && (knobY - zeroY).abs() > 1.5) {
      final fillRect = Rect.fromLTRB(
        trackCenterX - 1.5,
        math.min(zeroY, knobY),
        trackCenterX + 1.5,
        math.max(zeroY, knobY),
      );
      canvas.drawRect(fillRect, Paint()..color = activeColor);
    }

    // 4. Right-side 8-segment LED VU ladder
    final ledX = size.width - 7.5;
    final activeLeds = enabled ? ((gainDb.abs() / 12.0) * 8).round().clamp(1, 8) : 0;
    for (int i = 0; i < 8; i++) {
      final ly = botY - (i / 7.0) * usableH;
      final isLit = i < activeLeds;
      final segColor = i >= 6
          ? const Color(0xFFFF5F7E)
          : (i >= 4 ? activeColor : const Color(0xFF34D399));
      final segRect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(ledX, ly), width: 5.5, height: 3.2),
        const Radius.circular(1),
      );
      canvas.drawRRect(
        segRect,
        Paint()
          ..color = isLit
              ? segColor
              : (isDark ? const Color(0xFF1F2633) : const Color(0xFF9EA9BC)),
      );
    }

    // 5. 3D Ridged Aluminum Fader Cap
    final capRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(trackCenterX, knobY),
        width: 24,
        height: 18,
      ),
      const Radius.circular(3.5),
    );
    canvas.drawRRect(
      capRect.shift(const Offset(0, 2)),
      Paint()..color = Colors.black.withValues(alpha: 0.6),
    );
    canvas.drawRRect(
      capRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isDark
              ? const [
                  Color(0xFF6B778E),
                  Color(0xFF2D3545),
                  Color(0xFF1D232F),
                  Color(0xFF4C576D),
                ]
              : const [
                  Color(0xFFFFFFFF),
                  Color(0xFFD5DCE8),
                  Color(0xFFB3BDCE),
                  Color(0xFFE7EDF6),
                ],
        ).createShader(capRect.outerRect),
    );
    canvas.drawRRect(
      capRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = Colors.white.withValues(alpha: isDark ? 0.35 : 0.8),
    );

    // Tactile grip grooves + glowing center index stripe
    for (final dy in const [-4.5, 4.5]) {
      canvas.drawLine(
        Offset(trackCenterX - 7, knobY + dy),
        Offset(trackCenterX + 7, knobY + dy),
        Paint()
          ..strokeWidth = 1.0
          ..color = Colors.black.withValues(alpha: 0.55),
      );
    }
    canvas.drawLine(
      Offset(trackCenterX - 8.5, knobY),
      Offset(trackCenterX + 8.5, knobY),
      Paint()
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..color = enabled ? activeColor : const Color(0xFF7B8599),
    );
  }

  @override
  bool shouldRepaint(covariant _FaderPainter oldDelegate) {
    return oldDelegate.gainDb != gainDb ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.enabled != enabled ||
        oldDelegate.isDark != isDark;
  }
}

/// Hardware toggle switch / illuminated push rocker button for DSP modes.
class MechanicalHardwareSwitch extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isOn;
  final Color activeColor;
  final VoidCallback onTap;

  const MechanicalHardwareSwitch({
    super.key,
    required this.label,
    required this.icon,
    required this.isOn,
    required this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: isOn
                  ? [
                      activeColor.withValues(alpha: isDark ? 0.28 : 0.22),
                      activeColor.withValues(alpha: isDark ? 0.14 : 0.10),
                    ]
                  : (isDark
                        ? const [Color(0xFF232B3A), Color(0xFF141923)]
                        : const [Color(0xFFF3F6FB), Color(0xFFD5DEE9)]),
            ),
            border: Border.all(
              color: isOn
                  ? activeColor
                  : (isDark
                        ? const Color(0xFF343F54)
                        : const Color(0xFFA7B3C7)),
              width: isOn ? 1.3 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: isOn
                    ? activeColor.withValues(alpha: 0.25)
                    : Colors.black.withValues(alpha: isDark ? 0.45 : 0.12),
                blurRadius: isOn ? 10 : 5,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Illuminated circular hardware LED bezel
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isOn
                      ? activeColor
                      : (isDark
                            ? const Color(0xFF283142)
                            : const Color(0xFF939FB3)),
                  boxShadow: isOn
                      ? [
                          BoxShadow(
                            color: activeColor.withValues(alpha: 0.85),
                            blurRadius: 6,
                          ),
                        ]
                      : null,
                ),
              ),
              const SizedBox(width: 7),
              Icon(
                icon,
                size: 14,
                color: isOn
                    ? activeColor
                    : (isDark
                          ? const Color(0xFFB3BED2)
                          : const Color(0xFF3E4A5E)),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.25,
                  color: isOn
                      ? (isDark ? Colors.white : const Color(0xFF101827))
                      : (isDark
                            ? const Color(0xFFB3BED2)
                            : const Color(0xFF334056)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shared hardware preset bank (metal momentary push buttons with LED stripe).
class MechanicalPresetStrip extends StatelessWidget {
  final String activePreset;
  final Color activeColor;
  final ValueChanged<String> onSelect;
  final bool scrollable;

  const MechanicalPresetStrip({
    super.key,
    required this.activePreset,
    required this.activeColor,
    required this.onSelect,
    this.scrollable = false,
  });

  Widget _buildButton(BuildContext context, String name) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selected = activePreset == name;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => onSelect(name),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: selected
                  ? [
                      activeColor.withValues(alpha: isDark ? 0.32 : 0.24),
                      activeColor.withValues(alpha: isDark ? 0.14 : 0.10),
                    ]
                  : (isDark
                        ? const [Color(0xFF212836), Color(0xFF131822)]
                        : const [Color(0xFFF3F6FB), Color(0xFFD7E0EC)]),
            ),
            border: Border.all(
              color: selected
                  ? activeColor
                  : (isDark
                        ? const Color(0xFF313B4F)
                        : const Color(0xFFA7B3C7)),
              width: selected ? 1.25 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 12,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(2),
                  color: selected
                      ? activeColor
                      : (isDark
                            ? const Color(0xFF2D3648)
                            : const Color(0xFF9AA7BC)),
                ),
              ),
              const SizedBox(width: 7),
              Text(
                name,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected
                      ? (isDark ? Colors.white : const Color(0xFF0F172A))
                      : (isDark
                            ? const Color(0xFFB5C1D6)
                            : const Color(0xFF374357)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (scrollable) {
      return SizedBox(
        height: 34,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          itemCount: kStudioEqPresets.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (ctx, i) => _buildButton(ctx, kStudioEqPresets[i]),
        ),
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: kStudioEqPresets.map((p) => _buildButton(context, p)).toList(),
    );
  }
}

/// Recessed OLED oscilloscope bezel displaying real-time EQ spline & spectrum bars.
class HardwareAnalyzerDisplay extends StatelessWidget {
  final List<EqualizerBand> bands;
  final bool isEnabled;
  final bool isPlaying;
  final double animPhase;
  final Color activeColor;
  final double height;

  const HardwareAnalyzerDisplay({
    super.key,
    required this.bands,
    required this.isEnabled,
    required this.isPlaying,
    required this.animPhase,
    required this.activeColor,
    this.height = 112,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFF05080E),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark
              ? const Color(0xFF2B3548)
              : const Color(0xFF8390A3),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.72),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Stack(
          children: [
            CustomPaint(
              size: Size.infinite,
              painter: _HardwareCurvePainter(
                bands: bands,
                isEnabled: isEnabled,
                isPlaying: isPlaying,
                animPhase: animPhase,
                activeColor: activeColor,
              ),
            ),
            Positioned(
              top: 7,
              left: 10,
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isEnabled ? activeColor : const Color(0xFF6B7280),
                      boxShadow: isEnabled
                          ? [
                              BoxShadow(
                                color: activeColor.withValues(alpha: 0.8),
                                blurRadius: 5,
                              ),
                            ]
                          : null,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    isEnabled ? 'DSP RESPONSE ANALYZER' : 'HARD BYPASS',
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0,
                      color: Color(0xFF93A3BE),
                    ),
                  ),
                ],
              ),
            ),
            const Positioned(
              top: 7,
              right: 10,
              child: Text(
                '±12 dB',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF65738C),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HardwareCurvePainter extends CustomPainter {
  final List<EqualizerBand> bands;
  final bool isEnabled;
  final bool isPlaying;
  final double animPhase;
  final Color activeColor;

  _HardwareCurvePainter({
    required this.bands,
    required this.isEnabled,
    required this.isPlaying,
    required this.animPhase,
    required this.activeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (bands.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final zeroY = h * 0.54;

    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 0.8;
    for (final frac in [0.20, 0.54, 0.86]) {
      canvas.drawLine(Offset(0, h * frac), Offset(w, h * frac), gridPaint);
    }
    for (int col = 1; col < 10; col++) {
      final vx = w * (col / 10.0);
      canvas.drawLine(Offset(vx, 0), Offset(vx, h), gridPaint);
    }

    if (isPlaying && isEnabled) {
      const barCount = 30;
      final bw = w / barCount;
      final barPaint = Paint()..color = activeColor.withValues(alpha: 0.10);
      for (int i = 0; i < barCount; i++) {
        final wave = math.sin((i / barCount * 4 * math.pi) + (animPhase * 2 * math.pi)).abs();
        final bh = (h * 0.56) * wave;
        canvas.drawRect(Rect.fromLTWH(i * bw + 1.5, h - bh, bw - 3, bh), barPaint);
      }
    }

    final points = <Offset>[];
    final padX = w * 0.045;
    final effW = w - padX * 2;
    for (int i = 0; i < bands.length; i++) {
      final x = padX + (i / (bands.length - 1)) * effW;
      final gain = isEnabled ? bands[i].gainDb : 0.0;
      final norm = (gain.clamp(-12.0, 12.0) + 12.0) / 24.0;
      final y = h * (0.86 - norm * 0.66);
      points.add(Offset(x, y));
    }

    final path = Path()
      ..moveTo(0, zeroY)
      ..lineTo(points.first.dx, points.first.dy);
    for (int i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      final midX = (p0.dx + p1.dx) * 0.5;
      path.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }
    path.lineTo(w, zeroY);

    final fillPath = Path.from(path)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    final glowColor = isEnabled ? activeColor : const Color(0xFF6B7280);
    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            glowColor.withValues(alpha: isEnabled ? 0.30 : 0.06),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = glowColor
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );

    for (final p in points) {
      if (isEnabled) {
        canvas.drawCircle(p, 5.5, Paint()..color = glowColor.withValues(alpha: 0.25));
      }
      canvas.drawCircle(p, 2.5, Paint()..color = glowColor);
    }
  }

  @override
  bool shouldRepaint(covariant _HardwareCurvePainter oldDelegate) =>
      oldDelegate.isEnabled != isEnabled ||
      oldDelegate.isPlaying != isPlaying ||
      oldDelegate.animPhase != animPhase ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.bands != bands;
}
