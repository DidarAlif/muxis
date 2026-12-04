import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

/// Warm charcoal-bronze & amber-gold palette matching the Studio Console rack.
abstract final class StudioConsoleColors {
  static const Color cabinetTop = Color(0xFF1F1711);
  static const Color cabinetBottom = Color(0xFF0E0A08);
  static const Color recessTop = Color(0xFF130E0A);
  static const Color recessBottom = Color(0xFF090605);
  static const Color bronzeBorder = Color(0xFF6B4829);
  static const Color copperGlow = Color(0xFFD98A3C);
  static const Color amber = Color(0xFFF59E0B);
  static const Color amberBright = Color(0xFFFFBC58);
  static const Color buttonTop = Color(0xFF281F18);
  static const Color buttonBottom = Color(0xFF17110D);
  static const Color textPrimary = Color(0xFFF6EFE6);
  static const Color textMuted = Color(0xFFB39C84);
  static const Color meterRed = Color(0xFFDC2626);
}

String formatEqFreqLabel(int hz) {
  if (hz >= 1000) {
    final k = hz / 1000.0;
    return k == k.roundToDouble() ? '${k.toInt()}k' : '${k.toStringAsFixed(1)}k';
  }
  return '$hz';
}

/// Zero-slop polar rotary recognizer: passes raw global pointer coordinates so
/// knobs rotate 1:1 around their dial center in the exact pointer/finger direction.
class _DirectRotaryRecognizer extends OneSequenceGestureRecognizer {
  bool enabled;
  VoidCallback? onDragStart;
  void Function(Offset prevGlobal, Offset currGlobal)? onDragPoints;
  VoidCallback? onDragEnd;
  VoidCallback? onDoubleTap;

  int? _activePointer;
  Offset? _origin;
  Offset? _lastPos;
  bool _accepted = false;
  double _maxTravel = 0.0;
  DateTime? _lastTapAt;

  _DirectRotaryRecognizer({super.debugOwner, this.enabled = true});

  @override
  String get debugDescription => 'direct_polar_rotary_knob';

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      enabled && _activePointer == null && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _activePointer = event.pointer;
    _origin = event.position;
    _lastPos = event.position;
    _accepted = false;
    _maxTravel = 0.0;
    startTrackingPointer(event.pointer, event.transform);
  }

  @override
  void acceptGesture(int pointer) {
    if (pointer == _activePointer && !_accepted) {
      _accepted = true;
      onDragStart?.call();
    }
  }

  @override
  void rejectGesture(int pointer) {
    if (pointer == _activePointer) {
      if (_accepted) {
        _accepted = false;
        onDragEnd?.call();
      }
      _activePointer = null;
      _origin = null;
      _lastPos = null;
      stopTrackingPointer(pointer);
    }
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _activePointer) return;
    if (event is PointerMoveEvent && _origin != null && _lastPos != null) {
      final prev = _lastPos!;
      final curr = event.position;
      _lastPos = curr;
      _maxTravel = math.max(_maxTravel, (curr - _origin!).distance);
      if (!_accepted && _maxTravel >= 1.5) {
        _accepted = true;
        resolve(GestureDisposition.accepted);
        onDragStart?.call();
      }
      if (_accepted && curr != prev) {
        onDragPoints?.call(prev, curr);
      }
    } else if (event is PointerUpEvent) {
      final wasAccepted = _accepted;
      final tapped = !wasAccepted && _maxTravel < 6.0;
      _accepted = false;
      _activePointer = null;
      _origin = null;
      _lastPos = null;
      stopTrackingPointer(event.pointer);
      if (wasAccepted) {
        onDragEnd?.call();
      } else {
        if (tapped) {
          final now = DateTime.now();
          if (_lastTapAt != null &&
              now.difference(_lastTapAt!).inMilliseconds <= 320) {
            _lastTapAt = null;
            onDoubleTap?.call();
          } else {
            _lastTapAt = now;
          }
        }
        resolve(GestureDisposition.rejected);
      }
    } else if (event is PointerCancelEvent) {
      final wasAccepted = _accepted;
      _accepted = false;
      _activePointer = null;
      _origin = null;
      _lastPos = null;
      stopTrackingPointer(event.pointer);
      if (wasAccepted) {
        onDragEnd?.call();
      }
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}
}

/// Zero-slop vertical fader recognizer that yields horizontal swipes cleanly to
/// scrollable horizontal fader racks while owning vertical slides and taps immediately.
class _DirectVerticalFaderRecognizer extends OneSequenceGestureRecognizer {
  bool enabled;
  VoidCallback? onDragStart;
  ValueChanged<Offset>? onGlobalPosition;
  VoidCallback? onDragEnd;
  VoidCallback? onDoubleTap;

  int? _activePointer;
  Offset? _origin;
  bool _accepted = false;
  bool _rejected = false;
  double _maxTravel = 0.0;
  DateTime? _lastTapAt;

  _DirectVerticalFaderRecognizer({super.debugOwner, this.enabled = true});

  @override
  String get debugDescription => 'direct_vertical_fader';

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      enabled && _activePointer == null && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _activePointer = event.pointer;
    _origin = event.position;
    _accepted = false;
    _rejected = false;
    _maxTravel = 0.0;
    startTrackingPointer(event.pointer, event.transform);
  }

  @override
  void acceptGesture(int pointer) {
    if (pointer == _activePointer && !_accepted) {
      _accepted = true;
      onDragStart?.call();
    }
  }

  @override
  void rejectGesture(int pointer) {
    if (pointer == _activePointer) {
      if (_accepted) {
        _accepted = false;
        onDragEnd?.call();
      }
      _rejected = true;
      _activePointer = null;
      _origin = null;
      stopTrackingPointer(pointer);
    }
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _activePointer) return;
    if (event is PointerMoveEvent && _origin != null) {
      final dx = (event.position.dx - _origin!.dx).abs();
      final dy = (event.position.dy - _origin!.dy).abs();
      _maxTravel = math.max(_maxTravel, (event.position - _origin!).distance);
      if (!_accepted && !_rejected) {
        if (dx >= 6.0 && dx > dy * 1.35) {
          _rejected = true;
          _activePointer = null;
          _origin = null;
          resolve(GestureDisposition.rejected);
          stopTrackingPointer(event.pointer);
          return;
        }
        if (dy >= 2.0) {
          _accepted = true;
          resolve(GestureDisposition.accepted);
          onDragStart?.call();
          onGlobalPosition?.call(event.position);
        }
      } else if (_accepted) {
        onGlobalPosition?.call(event.position);
      }
    } else if (event is PointerUpEvent) {
      final wasAccepted = _accepted;
      final tapped = !wasAccepted && !_rejected && _maxTravel < 6.0;
      _accepted = false;
      _activePointer = null;
      _origin = null;
      stopTrackingPointer(event.pointer);
      if (wasAccepted) {
        onDragEnd?.call();
      } else {
        if (tapped) {
          final now = DateTime.now();
          if (_lastTapAt != null &&
              now.difference(_lastTapAt!).inMilliseconds <= 320) {
            _lastTapAt = null;
            onDoubleTap?.call();
          } else {
            _lastTapAt = now;
            onGlobalPosition?.call(event.position);
          }
        }
        resolve(GestureDisposition.rejected);
      }
    } else if (event is PointerCancelEvent) {
      final wasAccepted = _accepted;
      _accepted = false;
      _activePointer = null;
      _origin = null;
      stopTrackingPointer(event.pointer);
      if (wasAccepted) {
        onDragEnd?.call();
      }
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}
}

/// Golden multi-bar waveform emblem matching the Studio Console header mark.
class StudioWaveformMark extends StatelessWidget {
  final double size;
  final Color color;

  const StudioWaveformMark({
    super.key,
    this.size = 24,
    this.color = StudioConsoleColors.amberBright,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _StudioWaveformMarkPainter(color: color),
    );
  }
}

class _StudioWaveformMarkPainter extends CustomPainter {
  final Color color;
  _StudioWaveformMarkPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    const heights = [0.34, 0.62, 0.94, 0.72, 0.44];
    final barW = size.width / 8.5;
    final gap = (size.width - heights.length * barW) / (heights.length - 1);
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [const Color(0xFFFFE19D), color, const Color(0xFFB85E14)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    for (int i = 0; i < heights.length; i++) {
      final bh = size.height * heights[i];
      final x = i * (barW + gap);
      final top = (size.height - bh) / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, top, barW, bh),
          Radius.circular(barW / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StudioWaveformMarkPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Outer warm brushed dark-bronze aluminum cabinet container for the Studio Console.
class MechanicalChassisCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color accentColor;
  final double borderRadius;
  final bool recessed;

  const MechanicalChassisCard({
    super.key,
    required this.child,
    this.accentColor = StudioConsoleColors.amber,
    this.padding = const EdgeInsets.all(14),
    this.borderRadius = 20,
    this.recessed = false,
  });

  @override
  Widget build(BuildContext context) {
    final topColor = recessed
        ? StudioConsoleColors.recessTop
        : StudioConsoleColors.cabinetTop;
    final bottomColor = recessed
        ? StudioConsoleColors.recessBottom
        : StudioConsoleColors.cabinetBottom;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [topColor, bottomColor],
        ),
        border: Border.all(
          color: StudioConsoleColors.bronzeBorder.withValues(
            alpha: recessed ? 0.42 : 0.72,
          ),
          width: recessed ? 1.0 : 1.35,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.72),
            blurRadius: recessed ? 10 : 28,
            offset: Offset(0, recessed ? 3 : 12),
          ),
          if (!recessed)
            BoxShadow(
              color: accentColor.withValues(alpha: 0.14),
              blurRadius: 24,
              spreadRadius: -4,
            ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius - 1),
        child: Stack(
          children: [
            Positioned(
              top: 0,
              left: 22,
              right: 22,
              height: 1.4,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      StudioConsoleColors.copperGlow.withValues(alpha: 0.52),
                      const Color(0xFFFFD89B).withValues(alpha: 0.48),
                      StudioConsoleColors.copperGlow.withValues(alpha: 0.52),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            Padding(padding: padding, child: child),
          ],
        ),
      ),
    );
  }
}

/// Glowing warm orange-amber DSP ON / BYPASS capsule switch from console header.
class StudioPowerPill extends StatelessWidget {
  final bool isOn;
  final VoidCallback onTap;

  const StudioPowerPill({super.key, required this.isOn, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: isOn
                  ? const [Color(0xFFFFAD42), Color(0xFFD96A14)]
                  : const [Color(0xFF2A2019), Color(0xFF17110D)],
            ),
            border: Border.all(
              color: isOn
                  ? const Color(0xFFFFD58D)
                  : StudioConsoleColors.bronzeBorder.withValues(alpha: 0.55),
              width: 1.1,
            ),
            boxShadow: [
              if (isOn)
                BoxShadow(
                  color: const Color(0xFFFF9626).withValues(alpha: 0.46),
                  blurRadius: 16,
                  offset: const Offset(0, 2),
                ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isOn
                      ? const Color(0xFFFFF8E8)
                      : StudioConsoleColors.textMuted.withValues(alpha: 0.45),
                  boxShadow: isOn
                      ? [
                          const BoxShadow(
                            color: Color(0xFFFFFFFF),
                            blurRadius: 6,
                          ),
                        ]
                      : null,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                isOn ? 'DSP ON' : 'BYPASS',
                style: TextStyle(
                  fontSize: 11.5,
                  letterSpacing: 0.75,
                  fontWeight: FontWeight.w900,
                  color: isOn ? Colors.white : StudioConsoleColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Hardware analog VU meter bridge with 3 vintage cream-backlit needles + side trim modules.
class AnalogVuMeterBridge extends StatelessWidget {
  final List<EqualizerBand> bands;
  final bool isEnabled;
  final bool isPlaying;
  final double animPhase;
  final double bassBoost;
  final double trebleBoost;
  final double preampGainDb;
  final double height;
  final bool compact;

  const AnalogVuMeterBridge({
    super.key,
    required this.bands,
    required this.isEnabled,
    required this.isPlaying,
    required this.animPhase,
    this.bassBoost = 0.0,
    this.trebleBoost = 0.0,
    this.preampGainDb = 0.0,
    this.height = 104,
    this.compact = false,
  });

  double _computeNeedleLevel(double freqEnergy, double drive, double phaseShift) {
    if (!isEnabled) return 0.06;
    final preampFactor = ((preampGainDb + 6.0) / 12.0).clamp(0.0, 1.0);
    if (!isPlaying) {
      return (0.14 + freqEnergy * 0.24 + preampFactor * 0.14 + drive * 0.12)
          .clamp(0.08, 0.62);
    }
    final t = animPhase * math.pi * 2;
    final pulse = 0.5 +
        0.28 * math.sin(t * 2 + phaseShift) +
        0.16 * math.cos(t * 5 - phaseShift * 1.3) +
        0.06 * math.sin(t * 7 + phaseShift * 0.7);
    return (0.20 + pulse * (0.42 + freqEnergy * 0.22 + drive * 0.14) +
            preampFactor * 0.12)
        .clamp(0.08, 0.96);
  }

  double _bandAvg(int startIdx, int endIdx) {
    if (bands.isEmpty) return 0.5;
    double sum = 0;
    int count = 0;
    for (int i = startIdx; i <= endIdx && i < bands.length; i++) {
      sum += (bands[i].gainDb.clamp(-12.0, 12.0) + 12.0) / 24.0;
      count++;
    }
    return count == 0 ? 0.5 : sum / count;
  }

  @override
  Widget build(BuildContext context) {
    final lowEnergy = _bandAvg(0, 3);
    final midEnergy = _bandAvg(3, 6);
    final highEnergy = _bandAvg(6, 9);

    final leftVal = _computeNeedleLevel(lowEnergy, bassBoost, 0.0);
    final centerVal = _computeNeedleLevel(midEnergy, 0.35, 1.1);
    final rightVal = _computeNeedleLevel(highEnergy, trebleBoost, 2.25);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!compact) ...[
          _ConsoleSidePad(
            isEnabled: isEnabled,
            topLabel: 'L',
            midLabel: 'VU',
            botLabel: 'R',
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          flex: compact ? 11 : 14,
          child: SizedBox(
            height: height,
            child: _SingleAnalogVuMeter(
              level: leftVal,
              isEnabled: isEnabled,
              label: 'IN / LOW',
            ),
          ),
        ),
        SizedBox(width: compact ? 6 : 8),
        Expanded(
          flex: 10,
          child: SizedBox(
            height: height,
            child: _SingleAnalogVuMeter(
              level: centerVal,
              isEnabled: isEnabled,
              label: 'MASTER',
            ),
          ),
        ),
        SizedBox(width: compact ? 6 : 8),
        Expanded(
          flex: 10,
          child: SizedBox(
            height: height,
            child: _SingleAnalogVuMeter(
              level: rightVal,
              isEnabled: isEnabled,
              label: 'AIR / R',
            ),
          ),
        ),
        if (!compact) ...[
          const SizedBox(width: 8),
          _ConsoleSidePad(
            isEnabled: isEnabled,
            topLabel: '+',
            midLabel: '0',
            botLabel: '-',
          ),
        ],
      ],
    );
  }
}

class _ConsoleSidePad extends StatelessWidget {
  final bool isEnabled;
  final String topLabel;
  final String midLabel;
  final String botLabel;

  const _ConsoleSidePad({
    required this.isEnabled,
    required this.topLabel,
    required this.midLabel,
    required this.botLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 30,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF100B08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: StudioConsoleColors.bronzeBorder.withValues(alpha: 0.36),
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _microCap(topLabel, active: false),
          _microCap(midLabel, active: isEnabled),
          _microCap(botLabel, active: false),
        ],
      ),
    );
  }

  Widget _microCap(String txt, {required bool active}) {
    return Container(
      width: 20,
      height: 18,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        color: active ? const Color(0xFF312113) : const Color(0xFF1A1410),
        border: Border.all(
          color: active
              ? StudioConsoleColors.amber.withValues(alpha: 0.72)
              : const Color(0xFF392B1E),
        ),
      ),
      child: Text(
        txt,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 8.5,
          fontWeight: FontWeight.w900,
          color: active
              ? StudioConsoleColors.amberBright
              : StudioConsoleColors.textMuted,
        ),
      ),
    );
  }
}

class _SingleAnalogVuMeter extends StatelessWidget {
  final double level;
  final bool isEnabled;
  final String label;

  const _SingleAnalogVuMeter({
    required this.level,
    required this.isEnabled,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0A0705),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: const Color(0xFF3C2918), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.8),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
          if (isEnabled)
            BoxShadow(
              color: const Color(0xFFF5A63B).withValues(alpha: 0.16),
              blurRadius: 12,
            ),
        ],
      ),
      padding: const EdgeInsets.all(3),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: CustomPaint(
          painter: _VuDialPainter(
            level: level,
            isEnabled: isEnabled,
            label: label,
          ),
        ),
      ),
    );
  }
}

class _VuDialPainter extends CustomPainter {
  final double level;
  final bool isEnabled;
  final String label;

  _VuDialPainter({
    required this.level,
    required this.isEnabled,
    required this.label,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;

    // 1. Warm vintage cream-amber illuminated dial background
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, 0.15),
          radius: 0.92,
          colors: isEnabled
              ? const [
                  Color(0xFFFFECC2),
                  Color(0xFFF3C677),
                  Color(0xFFBA7C35),
                ]
              : const [
                  Color(0xFF473E34),
                  Color(0xFF302922),
                  Color(0xFF1D1814),
                ],
        ).createShader(rect),
    );

    // 2. Top inner bezel vignette
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.36),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.28),
          ],
          stops: const [0.0, 0.25, 1.0],
        ).createShader(rect),
    );

    // 3. Curved VU scale ticks + Red overload segment
    final pivot = Offset(w * 0.5, h * 1.12);
    final arcR = h * 0.84;
    const minRad = -math.pi * 0.5 - 0.68;
    const maxRad = -math.pi * 0.5 + 0.68;
    const redThreshold = 0.72;

    canvas.drawArc(
      Rect.fromCircle(center: pivot, radius: arcR),
      minRad,
      (maxRad - minRad) * redThreshold,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = isEnabled ? const Color(0xFF2B2016) : const Color(0xFF6B5D4F),
    );

    canvas.drawArc(
      Rect.fromCircle(center: pivot, radius: arcR),
      minRad + (maxRad - minRad) * redThreshold,
      (maxRad - minRad) * (1.0 - redThreshold),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..color = isEnabled
            ? StudioConsoleColors.meterRed
            : const Color(0xFF7B3B3B),
    );

    const tickCount = 15;
    for (int i = 0; i <= tickCount; i++) {
      final f = i / tickCount;
      final a = minRad + f * (maxRad - minRad);
      final isMajor = i % 3 == 0;
      final isRed = f >= redThreshold;
      final p1 = Offset(
        pivot.dx + math.cos(a) * (arcR - (isMajor ? 7.5 : 4.5)),
        pivot.dy + math.sin(a) * (arcR - (isMajor ? 7.5 : 4.5)),
      );
      final p2 = Offset(
        pivot.dx + math.cos(a) * (arcR + 1.5),
        pivot.dy + math.sin(a) * (arcR + 1.5),
      );
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..strokeWidth = isMajor ? 1.5 : 0.9
          ..color = isRed
              ? (isEnabled
                    ? StudioConsoleColors.meterRed
                    : const Color(0xFF7B3B3B))
              : (isEnabled ? const Color(0xFF241A12) : const Color(0xFF6B5D4F)),
      );
    }

    // 4. Miniature center dial glyph
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: math.max(7.0, h * 0.085),
          fontWeight: FontWeight.w900,
          letterSpacing: 0.7,
          color: (isEnabled ? const Color(0xFF3B2816) : const Color(0xFF847566))
              .withValues(alpha: 0.82),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset((w - tp.width) / 2, h * 0.56));

    // 5. Needle shadow + crisp dark-orange analog needle
    final clamped = level.clamp(0.0, 1.0);
    final needleAngle = minRad + clamped * (maxRad - minRad);
    final tip = Offset(
      pivot.dx + math.cos(needleAngle) * (arcR + 5),
      pivot.dy + math.sin(needleAngle) * (arcR + 5),
    );
    canvas.drawLine(
      pivot.translate(1.5, 1.5),
      tip.translate(1.5, 1.5),
      Paint()
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..color = Colors.black.withValues(alpha: 0.28),
    );
    canvas.drawLine(
      pivot,
      tip,
      Paint()
        ..strokeWidth = 1.9
        ..strokeCap = StrokeCap.round
        ..color = isEnabled ? const Color(0xFFB91C1C) : const Color(0xFF6F564A),
    );

    // 6. Bottom semicircular dark pivot hood
    canvas.drawCircle(
      Offset(w * 0.5, h * 1.04),
      h * 0.22,
      Paint()..color = const Color(0xFF15100C),
    );
  }

  @override
  bool shouldRepaint(covariant _VuDialPainter oldDelegate) =>
      oldDelegate.level != level ||
      oldDelegate.isEnabled != isEnabled ||
      oldDelegate.label != label;
}

/// Interactive brushed-metallic rotary knob that spins smoothly with the pointer
/// or finger angle around its dial center (with center linear fallback & wheel/reset).
class MechanicalRotaryKnob extends StatefulWidget {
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
    required this.onChanged,
    this.activeColor = StudioConsoleColors.amber,
    this.defaultValue = 0.0,
    this.enabled = true,
    this.bipolar = false,
    this.size = 66,
  });

  @override
  State<MechanicalRotaryKnob> createState() => _MechanicalRotaryKnobState();
}

class _MechanicalRotaryKnobState extends State<MechanicalRotaryKnob> {
  final GlobalKey _dialKey = GlobalKey();
  bool _isDragging = false;
  int _lastStepBucket = -1;
  double? _dragValue;

  double get _displayValue =>
      _isDragging && _dragValue != null ? _dragValue! : widget.value;

  double get _normalized =>
      ((_displayValue - widget.min) / (widget.max - widget.min)).clamp(0.0, 1.0);

  @override
  void didUpdateWidget(covariant MechanicalRotaryKnob oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isDragging) {
      _dragValue = widget.value;
    }
  }

  void _emitValue(double next) {
    final clamped = next.clamp(widget.min, widget.max);
    _dragValue = clamped;
    final bucket = (((clamped - widget.min) / (widget.max - widget.min)) * 24)
        .round();
    if (!kIsWeb && bucket != _lastStepBucket && _isDragging) {
      _lastStepBucket = bucket;
      HapticFeedback.selectionClick();
    }
    widget.onChanged(clamped);
  }

  void _handlePolarPoints(Offset prevGlobal, Offset currGlobal) {
    if (!widget.enabled) return;
    final span = widget.max - widget.min;
    final box = _dialKey.currentContext?.findRenderObject() as RenderBox?;
    double deltaNorm = 0.0;

    if (box != null && box.hasSize) {
      final center = box.size.center(Offset.zero);
      final prevRel = box.globalToLocal(prevGlobal) - center;
      final currRel = box.globalToLocal(currGlobal) - center;
      final rPrev = prevRel.distance;
      final rCurr = currRel.distance;

      // Polar angular rotation when orbiting outside the 9px center pivot
      if (rPrev >= 9.0 && rCurr >= 9.0) {
        double dTheta =
            math.atan2(currRel.dy, currRel.dx) - math.atan2(prevRel.dy, prevRel.dx);
        if (dTheta > math.pi) dTheta -= 2 * math.pi;
        if (dTheta < -math.pi) dTheta += 2 * math.pi;
        deltaNorm = dTheta / (math.pi * 1.5); // 270deg total sweep = 1:1 dial turn
      } else {
        final d = currGlobal - prevGlobal;
        deltaNorm = (-d.dy + d.dx * 0.72) / 135.0;
      }
    } else {
      final d = currGlobal - prevGlobal;
      deltaNorm = (-d.dy + d.dx * 0.72) / 135.0;
    }

    final current = _dragValue ?? widget.value;
    _emitValue(current + deltaNorm * span);
  }

  String get _formattedLiveValue {
    if (!_isDragging || _dragValue == null) return widget.valueText;
    final v = _dragValue!;
    if (widget.valueText.endsWith('%')) {
      return '${(v * 100).round()}%';
    }
    if (widget.valueText.endsWith('x')) {
      return '${v.toStringAsFixed(2)}x';
    }
    if (widget.valueText.endsWith(' dB')) {
      return '${v >= 0 ? '+' : ''}${v.toStringAsFixed(1)} dB';
    }
    if (widget.valueText.endsWith(' st')) {
      return '${v >= 0 ? '+' : ''}${v.toStringAsFixed(1)} st';
    }
    return widget.valueText;
  }

  @override
  Widget build(BuildContext context) {
    final effectiveColor = widget.enabled
        ? widget.activeColor
        : const Color(0xFF6B5D4F);
    final glowBoost = _isDragging
        ? 0.48
        : (widget.enabled ? (0.14 + 0.22 * _normalized) : 0.0);

    return Listener(
      onPointerSignal: (event) {
        if (!widget.enabled) return;
        if (event is PointerScrollEvent) {
          final step =
              (widget.max - widget.min) * (event.scrollDelta.dy > 0 ? -0.04 : 0.04);
          widget.onChanged((widget.value + step).clamp(widget.min, widget.max));
        }
      },
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: <Type, GestureRecognizerFactory>{
          _DirectRotaryRecognizer:
              GestureRecognizerFactoryWithHandlers<_DirectRotaryRecognizer>(
                () => _DirectRotaryRecognizer(
                  debugOwner: this,
                  enabled: widget.enabled,
                ),
                (instance) {
                  instance
                    ..enabled = widget.enabled
                    ..onDragStart = () {
                      if (!widget.enabled || !mounted) return;
                      setState(() {
                        _isDragging = true;
                        _dragValue = widget.value;
                      });
                    }
                    ..onDragPoints = _handlePolarPoints
                    ..onDragEnd = () {
                      if (mounted) {
                        setState(() {
                          _isDragging = false;
                          _dragValue = null;
                        });
                      }
                    }
                    ..onDoubleTap = () {
                      if (!widget.enabled) return;
                      if (!kIsWeb) HapticFeedback.lightImpact();
                      final def = widget.defaultValue.clamp(widget.min, widget.max);
                      setState(() => _dragValue = def);
                      widget.onChanged(def);
                    };
                },
              ),
        },
        child: Tooltip(
          message:
              '${widget.label} ($_formattedLiveValue) • Spin around dial or double-tap to reset',
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                    color: _isDragging
                        ? StudioConsoleColors.amberBright
                        : StudioConsoleColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  key: _dialKey,
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      if (glowBoost > 0.01)
                        BoxShadow(
                          color: widget.activeColor.withValues(alpha: glowBoost),
                          blurRadius: _isDragging ? 22 : 14,
                          spreadRadius: _isDragging ? 1.5 : 0,
                        ),
                    ],
                  ),
                  child: CustomPaint(
                    painter: _MechanicalKnobPainter(
                      normalized: _normalized,
                      activeColor: effectiveColor,
                      bipolar: widget.bipolar,
                      enabled: widget.enabled,
                      isDragging: _isDragging,
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _formattedLiveValue,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: widget.enabled
                        ? (_isDragging
                              ? StudioConsoleColors.amberBright
                              : const Color(0xFFD6AE7E))
                        : StudioConsoleColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MechanicalKnobPainter extends CustomPainter {
  final double normalized;
  final Color activeColor;
  final bool bipolar;
  final bool enabled;
  final bool isDragging;

  _MechanicalKnobPainter({
    required this.normalized,
    required this.activeColor,
    required this.bipolar,
    required this.enabled,
    required this.isDragging,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width * 0.48;
    final trackR = outerR - 2.6;
    final bodyR = outerR * 0.80;
    final capR = outerR * 0.67;

    const startDeg = 135.0;
    const sweepDeg = 270.0;
    const startRad = startDeg * math.pi / 180.0;
    const fullSweepRad = sweepDeg * math.pi / 180.0;
    final pointerAngle = (startDeg + normalized * sweepDeg) * math.pi / 180.0;

    // 1. Dark recessed halo ring track + warm illuminated amber arc
    final trackRect = Rect.fromCircle(center: center, radius: trackR);
    canvas.drawArc(
      trackRect,
      startRad,
      fullSweepRad,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF281D14),
    );

    if (enabled) {
      final arcStart = bipolar ? math.min(0.5, normalized) : 0.0;
      final arcEnd = bipolar ? math.max(0.5, normalized) : normalized;
      if ((arcEnd - arcStart).abs() > 0.006) {
        canvas.drawArc(
          trackRect,
          startRad + arcStart * fullSweepRad,
          (arcEnd - arcStart) * fullSweepRad,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = isDragging ? 4.0 : 3.2
            ..strokeCap = StrokeCap.round
            ..color = activeColor,
        );
      }
    }

    // 2. Subtle outer calibrated scale notches
    const ticks = 19;
    for (int i = 0; i < ticks; i++) {
      final f = i / (ticks - 1);
      final rad = startRad + f * fullSweepRad;
      final lit = enabled &&
          (bipolar
              ? ((normalized >= 0.5 && f >= 0.5 && f <= normalized + 0.03) ||
                    (normalized < 0.5 && f <= 0.5 && f >= normalized - 0.03))
              : (f <= normalized + 0.03));
      canvas.drawLine(
        Offset(
          center.dx + math.cos(rad) * (bodyR + 1.5),
          center.dy + math.sin(rad) * (bodyR + 1.5),
        ),
        Offset(
          center.dx + math.cos(rad) * (bodyR + (i % 9 == 0 ? 4.2 : 3.0)),
          center.dy + math.sin(rad) * (bodyR + (i % 9 == 0 ? 4.2 : 3.0)),
        ),
        Paint()
          ..strokeWidth = 1.2
          ..strokeCap = StrokeCap.round
          ..color = lit ? activeColor : const Color(0xFF473729),
      );
    }

    // 3. Recessed aluminum housing drop shadow + chrome knurled collar
    canvas.drawCircle(
      center.translate(0, 2.5),
      bodyR + 1.5,
      Paint()..color = Colors.black.withValues(alpha: 0.78),
    );
    canvas.drawCircle(
      center,
      bodyR,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: const [Color(0xFF545A63), Color(0xFF15171B)],
        ).createShader(Rect.fromCircle(center: center, radius: bodyR)),
    );

    // 4. Spinning machined cap + fluted SweepGradient rotating WITH the dial!
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(pointerAngle);
    final localRect = Rect.fromCircle(center: Offset.zero, radius: capR);
    canvas.drawCircle(
      Offset.zero,
      capR,
      Paint()
        ..shader = const SweepGradient(
          colors: [
            Color(0xFF2B2F36),
            Color(0xFF8C94A0),
            Color(0xFF1F2329),
            Color(0xFF717985),
            Color(0xFF1B1E23),
            Color(0xFF7D8591),
            Color(0xFF2B2F36),
          ],
        ).createShader(localRect),
    );
    // Machined knurling flutes that visibly spin on rotation
    const flutes = 16;
    for (int k = 0; k < flutes; k++) {
      final a = (k / flutes) * math.pi * 2;
      canvas.drawLine(
        Offset(math.cos(a) * (capR - 3.5), math.sin(a) * (capR - 3.5)),
        Offset(math.cos(a) * (bodyR - 0.3), math.sin(a) * (bodyR - 0.3)),
        Paint()
          ..strokeWidth = 1.3
          ..color = k.isEven
              ? Colors.black.withValues(alpha: 0.55)
              : Colors.white.withValues(alpha: 0.16),
      );
    }
    canvas.drawCircle(
      Offset.zero,
      capR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = isDragging
            ? activeColor
            : Colors.white.withValues(alpha: 0.32),
    );

    // Engraved amber pointer slot & glowing pip (rotates cleanly along +X in rotated frame)
    canvas.drawLine(
      Offset(capR * 0.25, 0),
      Offset(capR * 0.88, 0),
      Paint()
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round
        ..color = Colors.black.withValues(alpha: 0.72),
    );
    canvas.drawLine(
      Offset(capR * 0.25, 0),
      Offset(capR * 0.88, 0),
      Paint()
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..color = enabled ? activeColor : const Color(0xFF7C6F63),
    );
    if (enabled) {
      canvas.drawCircle(
        Offset(capR * 0.84, 0),
        2.3,
        Paint()..color = const Color(0xFFFFF4DC),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MechanicalKnobPainter oldDelegate) {
    return oldDelegate.normalized != normalized ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.bipolar != bipolar ||
        oldDelegate.enabled != enabled ||
        oldDelegate.isDragging != isDragging;
  }
}

/// Sleek vintage vertical amber channel fader matching the Studio Console rack.
class MechanicalChannelFader extends StatefulWidget {
  final String freqLabel;
  final double gainDb;
  final bool enabled;
  final Color activeColor;
  final double faderHeight;
  final ValueChanged<double> onChanged;

  const MechanicalChannelFader({
    super.key,
    required this.freqLabel,
    required this.gainDb,
    required this.enabled,
    required this.onChanged,
    this.activeColor = StudioConsoleColors.amber,
    this.faderHeight = 148,
  });

  @override
  State<MechanicalChannelFader> createState() => _MechanicalChannelFaderState();
}

class _MechanicalChannelFaderState extends State<MechanicalChannelFader> {
  final GlobalKey _trackKey = GlobalKey();
  bool _isDragging = false;
  double? _dragGain;

  double get _effectiveGain =>
      _isDragging && _dragGain != null ? _dragGain! : widget.gainDb;

  @override
  void didUpdateWidget(covariant MechanicalChannelFader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isDragging) {
      _dragGain = widget.gainDb;
    }
  }

  double _offsetToGain(double localY) {
    const inset = 13.0;
    final usable = (widget.faderHeight - inset * 2).clamp(20.0, 400.0);
    final norm = (1.0 - ((localY - inset) / usable)).clamp(0.0, 1.0);
    final raw = (norm * 24.0) - 12.0;
    final snapped = raw.abs() < 0.28 ? 0.0 : (raw * 2.0).round() / 2.0;
    return snapped.clamp(-12.0, 12.0);
  }

  void _updateFromGlobal(Offset globalPos) {
    if (!widget.enabled) return;
    final box = _trackKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final local = box.globalToLocal(globalPos);
    final nextGain = _offsetToGain(local.dy);
    if (_dragGain != nextGain) {
      setState(() => _dragGain = nextGain);
      widget.onChanged(nextGain);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentGain = _effectiveGain;
    final gainStr = currentGain >= 0
        ? '+${currentGain.toStringAsFixed(1)}'
        : currentGain.toStringAsFixed(1);

    return Listener(
      onPointerSignal: (event) {
        if (!widget.enabled) return;
        if (event is PointerScrollEvent) {
          final delta = event.scrollDelta.dy > 0 ? -0.5 : 0.5;
          widget.onChanged((widget.gainDb + delta).clamp(-12.0, 12.0));
        }
      },
      child: Tooltip(
        message: '${widget.freqLabel} Hz: $gainStr dB • Drag or double-tap for 0 dB',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              gainStr,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 9,
                fontWeight: FontWeight.w800,
                color: !widget.enabled
                    ? const Color(0xFF5D5045)
                    : (_isDragging || currentGain.abs() >= 0.3
                          ? StudioConsoleColors.amberBright
                          : StudioConsoleColors.textMuted),
              ),
            ),
            const SizedBox(height: 3),
            SizedBox(
              key: _trackKey,
              height: widget.faderHeight,
              width: 40,
              child: RawGestureDetector(
                behavior: HitTestBehavior.opaque,
                gestures: <Type, GestureRecognizerFactory>{
                  _DirectVerticalFaderRecognizer:
                      GestureRecognizerFactoryWithHandlers<
                        _DirectVerticalFaderRecognizer
                      >(
                        () => _DirectVerticalFaderRecognizer(
                          debugOwner: this,
                          enabled: widget.enabled,
                        ),
                        (instance) {
                          instance
                            ..enabled = widget.enabled
                            ..onDragStart = () {
                              if (!widget.enabled || !mounted) return;
                              setState(() {
                                _isDragging = true;
                                _dragGain = widget.gainDb;
                              });
                            }
                            ..onGlobalPosition = _updateFromGlobal
                            ..onDragEnd = () {
                              if (mounted) {
                                setState(() {
                                  _isDragging = false;
                                  _dragGain = null;
                                });
                              }
                            }
                            ..onDoubleTap = () {
                              if (!widget.enabled) return;
                              if (!kIsWeb) HapticFeedback.lightImpact();
                              setState(() => _dragGain = 0.0);
                              widget.onChanged(0.0);
                            };
                        },
                      ),
                },
                child: CustomPaint(
                  painter: _FaderPainter(
                    gainDb: currentGain,
                    activeColor: widget.activeColor,
                    enabled: widget.enabled,
                    isDragging: _isDragging,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              widget.freqLabel,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 9,
                fontWeight: FontWeight.w700,
                color: StudioConsoleColors.textMuted,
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
  final bool isDragging;

  _FaderPainter({
    required this.gainDb,
    required this.activeColor,
    required this.enabled,
    required this.isDragging,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 13.0;
    final trackX = size.width * 0.5;
    final topY = inset;
    final botY = size.height - inset;
    final usableH = botY - topY;
    final norm = ((gainDb + 12.0) / 24.0).clamp(0.0, 1.0);
    final capY = botY - norm * usableH;

    // 1. Etched dark console tick marks flanking the rail
    for (int step = 0; step <= 10; step++) {
      final y = topY + (usableH * step / 10.0);
      final isCenter = step == 5;
      final len = isCenter ? 6.5 : (step.isEven ? 4.5 : 2.5);
      final paint = Paint()
        ..strokeWidth = isCenter ? 1.3 : 0.85
        ..color = isCenter
            ? (enabled
                  ? StudioConsoleColors.amber.withValues(alpha: 0.72)
                  : const Color(0xFF473729))
            : const Color(0xFF3E3024);
      canvas.drawLine(Offset(trackX - 6 - len, y), Offset(trackX - 6, y), paint);
      canvas.drawLine(Offset(trackX + 6, y), Offset(trackX + 6 + len, y), paint);
    }

    // 2. Dark recessed vertical fader channel groove + warm amber illumination rail
    final groove = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(trackX, size.height / 2),
        width: 4.0,
        height: usableH + 8,
      ),
      const Radius.circular(2),
    );
    canvas.drawRRect(groove, Paint()..color = const Color(0xFF050403));

    // Glowing amber full rail below & up to cap (matching the warm illuminated fader slots)
    canvas.drawLine(
      Offset(trackX, topY - 2),
      Offset(trackX, botY + 2),
      Paint()
        ..strokeWidth = 1.6
        ..color = enabled
            ? activeColor.withValues(alpha: 0.36)
            : const Color(0xFF33271D),
    );
    if (enabled) {
      canvas.drawLine(
        Offset(trackX, botY),
        Offset(trackX, capY),
        Paint()
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round
          ..color = activeColor,
      );
    }

    // 3. Vintage machined brass/gold square fader cap
    final capRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(trackX, capY), width: 18, height: 22),
      const Radius.circular(3.5),
    );
    canvas.drawRRect(
      capRect.shift(const Offset(0, 2.5)),
      Paint()..color = Colors.black.withValues(alpha: 0.75),
    );
    canvas.drawRRect(
      capRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: enabled
              ? const [
                  Color(0xFFFFDFAA),
                  Color(0xFFE09F50),
                  Color(0xFF9C5D22),
                  Color(0xFFCC863B),
                ]
              : const [
                  Color(0xFF6B5D50),
                  Color(0xFF473E35),
                  Color(0xFF2D2721),
                  Color(0xFF4D4339),
                ],
        ).createShader(capRect.outerRect),
    );
    canvas.drawRRect(
      capRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isDragging ? 1.4 : 0.9
        ..color = isDragging
            ? const Color(0xFFFFE7BE)
            : Colors.black.withValues(alpha: 0.45),
    );
    canvas.drawLine(
      Offset(trackX - 5.5, capY),
      Offset(trackX + 5.5, capY),
      Paint()
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF24160A).withValues(alpha: 0.78),
    );
  }

  @override
  bool shouldRepaint(covariant _FaderPainter oldDelegate) =>
      oldDelegate.gainDb != gainDb ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.enabled != enabled ||
      oldDelegate.isDragging != isDragging;
}

/// Dark bronze console push-button (Presets v, Reverb, Vocal Cut, Reset).
class MechanicalHardwareSwitch extends StatelessWidget {
  final String label;
  final IconData? icon;
  final IconData? trailingIcon;
  final bool isOn;
  final Color activeColor;
  final VoidCallback onTap;

  const MechanicalHardwareSwitch({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.trailingIcon,
    this.isOn = false,
    this.activeColor = StudioConsoleColors.amber,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: isOn
                  ? [
                      activeColor.withValues(alpha: 0.34),
                      activeColor.withValues(alpha: 0.16),
                    ]
                  : const [
                      StudioConsoleColors.buttonTop,
                      StudioConsoleColors.buttonBottom,
                    ],
            ),
            border: Border.all(
              color: isOn
                  ? activeColor
                  : StudioConsoleColors.bronzeBorder.withValues(alpha: 0.48),
              width: isOn ? 1.25 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: isOn
                    ? activeColor.withValues(alpha: 0.25)
                    : Colors.black.withValues(alpha: 0.55),
                blurRadius: isOn ? 12 : 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 14,
                  color: isOn
                      ? StudioConsoleColors.amberBright
                      : StudioConsoleColors.textMuted,
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isOn
                        ? Colors.white
                        : StudioConsoleColors.textPrimary,
                  ),
                ),
              ),
              if (trailingIcon != null) ...[
                const SizedBox(width: 4),
                Icon(
                  trailingIcon,
                  size: 16,
                  color: StudioConsoleColors.textMuted,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Tactile preset selector menu for the Studio Console `Presets v` button.
Future<void> showStudioPresetPicker({
  required BuildContext context,
  required String activePreset,
  required bool isSlowedAndReverb,
  required ValueChanged<String> onSelectPreset,
  required VoidCallback onToggleSlowedAndReverb,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            StudioConsoleColors.cabinetTop,
            StudioConsoleColors.cabinetBottom,
          ],
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        border: Border.all(
          color: StudioConsoleColors.bronzeBorder.withValues(alpha: 0.72),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        16,
        14,
        16,
        20 + MediaQuery.paddingOf(ctx).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: StudioConsoleColors.bronzeBorder,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'ACOUSTIC CONSOLE PRESETS',
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.0,
              color: StudioConsoleColors.amberBright,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in kStudioEqPresets)
                MechanicalHardwareSwitch(
                  label: p,
                  isOn: activePreset == p,
                  onTap: () {
                    onSelectPreset(p);
                    Navigator.of(ctx).pop();
                  },
                ),
              MechanicalHardwareSwitch(
                label: 'Slowed + Reverb',
                icon: Icons.waves_rounded,
                isOn: isSlowedAndReverb,
                onTap: () {
                  onToggleSlowedAndReverb();
                  Navigator.of(ctx).pop();
                },
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
