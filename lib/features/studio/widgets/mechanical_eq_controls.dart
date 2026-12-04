import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/audio/dsp/audio_telemetry.dart';
import '../../../core/audio/dsp/equalizer_node.dart';
import '../../../core/audio/dsp/vocal_remover.dart';

const List<String> kStudioEqPresets = kBuiltInStudioPresets;

/// Warm charcoal-bronze & amber-gold palette matching Design #11 – Studio Console.
abstract final class StudioConsoleColors {
  static const Color cabinetTop = Color(0xFF1D1510);
  static const Color cabinetBottom = Color(0xFF0C0806);
  static const Color recessTop = Color(0xFF140F0B);
  static const Color recessBottom = Color(0xFF080605);
  static const Color graphiteTop = Color(0xFF231D19);
  static const Color graphiteBottom = Color(0xFF14100D);
  static const Color bronzeBorder = Color(0xFF6B4829);
  static const Color copperGlow = Color(0xFFD98A3C);
  static const Color amber = Color(0xFFF59E0B);
  static const Color amberBright = Color(0xFFFFBC58);
  static const Color buttonTop = Color(0xFF281F18);
  static const Color buttonBottom = Color(0xFF16100C);
  static const Color textPrimary = Color(0xFFF6EFE6);
  static const Color textMuted = Color(0xFFB39C84);
  static const Color meterGreen = Color(0xFF15803D);
  static const Color meterYellow = Color(0xFFD97706);
  static const Color meterRed = Color(0xFFDC2626);
}

String formatEqFreqLabel(int hz) {
  if (hz >= 1000) {
    final k = hz / 1000.0;
    return k == k.roundToDouble() ? '${k.toInt()}k' : '${k.toStringAsFixed(1)}k';
  }
  return '$hz';
}

/// Zero-slop polar rotary recognizer: passes raw global pointer positions so
/// knobs spin 1:1 around their center in the pointer/finger movement direction.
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

/// Zero-slop vertical fader recognizer yielding sideways rack swipes while
/// claiming vertical drags and direct taps immediately.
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

class StudioWaveformMark extends StatelessWidget {
  final double size;
  const StudioWaveformMark({super.key, this.size = 24});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(size: Size.square(size), painter: _WaveformMarkPainter());
  }
}

class _WaveformMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const heights = [0.34, 0.62, 0.94, 0.72, 0.44];
    final barW = size.width / 8.5;
    final gap = (size.width - heights.length * barW) / (heights.length - 1);
    final paint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFFFFE19D),
          StudioConsoleColors.amberBright,
          Color(0xFFB85E14),
        ],
      ).createShader(Offset.zero & size);
    for (int i = 0; i < heights.length; i++) {
      final bh = size.height * heights[i];
      final x = i * (barW + gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, (size.height - bh) / 2, barW, bh),
          Radius.circular(barW / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformMarkPainter oldDelegate) => false;
}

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
    this.borderRadius = 16,
    this.recessed = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: recessed
              ? const [
                  StudioConsoleColors.recessTop,
                  StudioConsoleColors.recessBottom,
                ]
              : const [
                  StudioConsoleColors.cabinetTop,
                  StudioConsoleColors.cabinetBottom,
                ],
        ),
        border: Border.all(
          color: StudioConsoleColors.bronzeBorder.withValues(
            alpha: recessed ? 0.44 : 0.72,
          ),
          width: recessed ? 1.0 : 1.35,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: recessed ? 0.65 : 0.8),
            blurRadius: recessed ? 8 : 26,
            offset: Offset(0, recessed ? 2 : 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius - 1),
        child: Stack(
          children: [
            Positioned(
              top: 0,
              left: 20,
              right: 20,
              height: 1.2,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      StudioConsoleColors.copperGlow.withValues(alpha: 0.45),
                      const Color(0xFFFFD89B).withValues(alpha: 0.42),
                      StudioConsoleColors.copperGlow.withValues(alpha: 0.45),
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

class StudioPowerPill extends StatelessWidget {
  final bool isOn;
  final VoidCallback onTap;

  const StudioPowerPill({super.key, required this.isOn, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: isOn
          ? 'DSP Processing Active — Tap to Hard Bypass'
          : 'DSP Bypassed — Tap to Enable Processing',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6.5),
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
                    color: const Color(0xFFFF9626).withValues(alpha: 0.44),
                    blurRadius: 14,
                    offset: const Offset(0, 2),
                  ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7.5,
                  height: 7.5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isOn
                        ? const Color(0xFFFFF8E8)
                        : StudioConsoleColors.textMuted.withValues(alpha: 0.45),
                    boxShadow: isOn
                        ? const [BoxShadow(color: Colors.white, blurRadius: 5)]
                        : null,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  isOn ? 'DSP ON' : 'BYPASS',
                  style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 0.75,
                    fontWeight: FontWeight.w900,
                    color: isOn ? Colors.white : StudioConsoleColors.textMuted,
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

/// Stereo Left & Right Channel Analog VU Meters driven strictly by real audio telemetry.
/// Never invents synthetic/random levels when backend metering is inactive.
class StereoAnalogVuBridge extends StatelessWidget {
  final AudioTelemetryState telemetry;
  final bool isEnabled;
  final double height;
  final VoidCallback? onClearClip;

  const StereoAnalogVuBridge({
    super.key,
    required this.telemetry,
    required this.isEnabled,
    this.height = 96,
    this.onClearClip,
  });

  @override
  Widget build(BuildContext context) {
    final leftNorm = telemetry.hasLiveTelemetry
        ? AudioTelemetryState.dbToVuNormalized(telemetry.leftDb)
        : 0.0;
    final rightNorm = telemetry.hasLiveTelemetry
        ? AudioTelemetryState.dbToVuNormalized(telemetry.rightDb)
        : 0.0;
    final lPeakClip = telemetry.hasLiveTelemetry && telemetry.leftPeakDb >= -0.3;
    final rPeakClip = telemetry.hasLiveTelemetry && telemetry.rightPeakDb >= -0.3;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _AnimatedVuWindow(
                targetLevel: leftNorm,
                isEnabled: isEnabled,
                hasTelemetry: telemetry.hasLiveTelemetry,
                channelLabel: 'LEFT CH',
                peakClip: lPeakClip,
                dbReadout: telemetry.hasLiveTelemetry
                    ? '${telemetry.leftDb.toStringAsFixed(1)} dB'
                    : 'IDLE',
                height: height,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _AnimatedVuWindow(
                targetLevel: rightNorm,
                isEnabled: isEnabled,
                hasTelemetry: telemetry.hasLiveTelemetry,
                channelLabel: 'RIGHT CH',
                peakClip: rPeakClip,
                dbReadout: telemetry.hasLiveTelemetry
                    ? '${telemetry.rightDb.toStringAsFixed(1)} dB'
                    : 'IDLE',
                height: height,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Icon(
              telemetry.hasLiveTelemetry
                  ? Icons.sensors_rounded
                  : Icons.sensors_off_rounded,
              size: 13,
              color: telemetry.hasLiveTelemetry
                  ? StudioConsoleColors.amberBright
                  : StudioConsoleColors.textMuted,
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                telemetry.hasLiveTelemetry
                    ? 'IN ${telemetry.inputDb.toStringAsFixed(1)} dB  •  PK L ${telemetry.leftPeakDb.toStringAsFixed(1)} / R ${telemetry.rightPeakDb.toStringAsFixed(1)} dB'
                    : telemetry.statusLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: StudioConsoleColors.textMuted,
                ),
              ),
            ),
            if (telemetry.peakClipLatched) ...[
              const SizedBox(width: 6),
              InkWell(
                onTap: onClearClip,
                borderRadius: BorderRadius.circular(5),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: StudioConsoleColors.meterRed.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: StudioConsoleColors.meterRed),
                  ),
                  child: const Text(
                    'CLIP! TAP RESET',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 8.5,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFFFCA5A5),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _AnimatedVuWindow extends StatelessWidget {
  final double targetLevel;
  final bool isEnabled;
  final bool hasTelemetry;
  final String channelLabel;
  final bool peakClip;
  final String dbReadout;
  final double height;

  const _AnimatedVuWindow({
    required this.targetLevel,
    required this.isEnabled,
    required this.hasTelemetry,
    required this.channelLabel,
    required this.peakClip,
    required this.dbReadout,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: const Color(0xFF090705),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: const Color(0xFF422D1B), width: 1.4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.78),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
          if (isEnabled)
            BoxShadow(
              color: const Color(0xFFF5A63B).withValues(alpha: 0.14),
              blurRadius: 12,
            ),
        ],
      ),
      padding: const EdgeInsets.all(3),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Stack(
          fit: StackFit.expand,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween<double>(end: targetLevel),
              duration: const Duration(milliseconds: 95),
              curve: Curves.easeOutCubic,
              builder: (_, val, __) => CustomPaint(
                painter: _StereoVuDialPainter(
                  level: val,
                  isEnabled: isEnabled,
                  hasTelemetry: hasTelemetry,
                  channelLabel: channelLabel,
                  dbReadout: dbReadout,
                ),
              ),
            ),
            Positioned(
              top: 6,
              right: 7,
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: peakClip
                      ? StudioConsoleColors.meterRed
                      : const Color(0xFF3E2918),
                  boxShadow: peakClip
                      ? const [
                          BoxShadow(
                            color: StudioConsoleColors.meterRed,
                            blurRadius: 6,
                          ),
                        ]
                      : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StereoVuDialPainter extends CustomPainter {
  final double level;
  final bool isEnabled;
  final bool hasTelemetry;
  final String channelLabel;
  final String dbReadout;

  _StereoVuDialPainter({
    required this.level,
    required this.isEnabled,
    required this.hasTelemetry,
    required this.channelLabel,
    required this.dbReadout,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;

    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, 0.15),
          radius: 0.94,
          colors: isEnabled
              ? const [
                  Color(0xFFFFECC2),
                  Color(0xFFF3C677),
                  Color(0xFFB87933),
                ]
              : const [
                  Color(0xFF473E34),
                  Color(0xFF302922),
                  Color(0xFF1D1814),
                ],
        ).createShader(rect),
    );

    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.34),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.25),
          ],
          stops: const [0.0, 0.28, 1.0],
        ).createShader(rect),
    );

    final pivot = Offset(w * 0.5, h * 1.13);
    final arcR = h * 0.84;
    const minRad = -math.pi * 0.5 - 0.68;
    const maxRad = -math.pi * 0.5 + 0.68;
    const yellowStart = 0.65; // -5..-1 dB amber zone
    const redStart = 0.82; // 0..+3 dB red overload zone

    void drawBand(double f0, double f1, Color col, double sw) {
      canvas.drawArc(
        Rect.fromCircle(center: pivot, radius: arcR),
        minRad + f0 * (maxRad - minRad),
        (f1 - f0) * (maxRad - minRad),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = sw
          ..color = col,
      );
    }

    drawBand(0.0, yellowStart, StudioConsoleColors.meterGreen, 2.2);
    drawBand(yellowStart, redStart, StudioConsoleColors.meterYellow, 2.5);
    drawBand(redStart, 1.0, StudioConsoleColors.meterRed, 3.2);

    const marks = ['-20', '-10', '-5', '0', '+3'];
    const markPos = [0.0, 0.36, 0.65, 0.82, 1.0];
    for (int i = 0; i <= 14; i++) {
      final f = i / 14.0;
      final a = minRad + f * (maxRad - minRad);
      final isMajor = i % 2 == 0;
      final color = f >= redStart
          ? StudioConsoleColors.meterRed
          : (f >= yellowStart
                ? const Color(0xFF78350F)
                : const Color(0xFF1E1610));
      canvas.drawLine(
        Offset(
          pivot.dx + math.cos(a) * (arcR - (isMajor ? 7.0 : 4.0)),
          pivot.dy + math.sin(a) * (arcR - (isMajor ? 7.0 : 4.0)),
        ),
        Offset(
          pivot.dx + math.cos(a) * (arcR + 1.5),
          pivot.dy + math.sin(a) * (arcR + 1.5),
        ),
        Paint()
          ..strokeWidth = isMajor ? 1.4 : 0.85
          ..color = color,
      );
    }

    for (int m = 0; m < marks.length; m++) {
      final f = markPos[m];
      final a = minRad + f * (maxRad - minRad);
      final tp = TextPainter(
        text: TextSpan(
          text: marks[m],
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: math.max(6.8, h * 0.075),
            fontWeight: FontWeight.w900,
            color: f >= redStart
                ? StudioConsoleColors.meterRed
                : const Color(0xFF281C12),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final rText = arcR - 14.5;
      tp.paint(
        canvas,
        Offset(
          pivot.dx + math.cos(a) * rText - tp.width / 2,
          pivot.dy + math.sin(a) * rText - tp.height / 2,
        ),
      );
    }

    final tpChan = TextPainter(
      text: TextSpan(
        text: '$channelLabel  •  $dbReadout',
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: math.max(7.2, h * 0.082),
          fontWeight: FontWeight.w900,
          color: const Color(0xFF332315).withValues(alpha: 0.85),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tpChan.paint(canvas, Offset((w - tpChan.width) / 2, h * 0.62));

    final na = minRad + level.clamp(0.0, 1.0) * (maxRad - minRad);
    final tip = Offset(
      pivot.dx + math.cos(na) * (arcR + 5),
      pivot.dy + math.sin(na) * (arcR + 5),
    );
    canvas.drawLine(
      pivot.translate(1.5, 1.5),
      tip.translate(1.5, 1.5),
      Paint()
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..color = Colors.black.withValues(alpha: 0.25),
    );
    canvas.drawLine(
      pivot,
      tip,
      Paint()
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..color = hasTelemetry
            ? const Color(0xFFB91C1C)
            : const Color(0xFF4A3A2E),
    );

    canvas.drawCircle(
      Offset(w * 0.5, h * 1.04),
      h * 0.22,
      Paint()..color = const Color(0xFF15100C),
    );
  }

  @override
  bool shouldRepaint(covariant _StereoVuDialPainter oldDelegate) =>
      oldDelegate.level != level ||
      oldDelegate.isEnabled != isEnabled ||
      oldDelegate.hasTelemetry != hasTelemetry ||
      oldDelegate.dbReadout != dbReadout;
}

/// Real-Time DSP Response Analyzer: separates EQ Transfer Curve (and optional A/B ref curve)
/// cleanly from real audio FFT spectrum bars (`32 Hz .. 16 kHz`, `-12 dB .. +12 dB`).
class HardwareAnalyzerDisplay extends StatelessWidget {
  final List<EqualizerBand> bands;
  final DspSnapshot? comparisonSnapshot;
  final List<double> spectrumBins;
  final bool hasLiveFft;
  final bool isEnabled;
  final double height;
  final double preampDb;
  final double bassBoost;
  final double trebleBoost;

  const HardwareAnalyzerDisplay({
    super.key,
    required this.bands,
    required this.isEnabled,
    this.comparisonSnapshot,
    this.spectrumBins = const [],
    this.hasLiveFft = false,
    this.height = 112,
    this.preampDb = 0.0,
    this.bassBoost = 0.0,
    this.trebleBoost = 0.0,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFF0A0705),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: StudioConsoleColors.bronzeBorder.withValues(alpha: 0.58),
          width: 1.3,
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
                comparisonSnapshot: comparisonSnapshot,
                spectrumBins: spectrumBins,
                hasLiveFft: hasLiveFft,
                isEnabled: isEnabled,
                preampDb: preampDb,
                bassBoost: bassBoost,
                trebleBoost: trebleBoost,
              ),
            ),
            Positioned(
              top: 6,
              left: 9,
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isEnabled
                          ? StudioConsoleColors.amberBright
                          : StudioConsoleColors.textMuted,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    isEnabled
                        ? (hasLiveFft
                              ? 'EQ CURVE + LIVE FFT SPECTRUM'
                              : 'PARAMETRIC EQ RESPONSE')
                        : 'HARD BYPASS (0 dB)',
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: StudioConsoleColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const Positioned(
              top: 6,
              right: 9,
              child: Text(
                '32 Hz - 16 kHz  •  ±12 dB',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF7D6753),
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
  final DspSnapshot? comparisonSnapshot;
  final List<double> spectrumBins;
  final bool hasLiveFft;
  final bool isEnabled;
  final double preampDb;
  final double bassBoost;
  final double trebleBoost;

  _HardwareCurvePainter({
    required this.bands,
    required this.comparisonSnapshot,
    required this.spectrumBins,
    required this.hasLiveFft,
    required this.isEnabled,
    required this.preampDb,
    required this.bassBoost,
    required this.trebleBoost,
  });

  double _effectiveDbAt(int i, double baseGain) {
    if (!isEnabled) return 0.0;
    double d = baseGain;
    if (i <= 2) d += bassBoost * (2.6 - i * 0.7);
    if (i >= 7) d += trebleBoost * ((i - 6) * 0.85);
    return (d + preampDb * 0.25).clamp(-12.0, 12.0);
  }

  List<Offset> _buildPoints(Size size, List<double> gains, {bool withDrive = true}) {
    final padX = size.width * 0.04;
    final effW = size.width - padX * 2;
    return List<Offset>.generate(gains.length, (i) {
      final x = padX + (i / (gains.length - 1)) * effW;
      final g = withDrive ? _effectiveDbAt(i, gains[i]) : (isEnabled ? gains[i] : 0.0);
      final norm = (g.clamp(-12.0, 12.0) + 12.0) / 24.0;
      final y = size.height * (0.86 - norm * 0.64);
      return Offset(x, y);
    });
  }

  Path _splinePath(List<Offset> pts, Size size, double zeroY) {
    final p = Path()
      ..moveTo(0, zeroY)
      ..lineTo(pts.first.dx, pts.first.dy);
    for (int i = 0; i < pts.length - 1; i++) {
      final midX = (pts[i].dx + pts[i + 1].dx) * 0.5;
      p.cubicTo(midX, pts[i].dy, midX, pts[i + 1].dy, pts[i + 1].dx, pts[i + 1].dy);
    }
    p.lineTo(size.width, zeroY);
    return p;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (bands.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final zeroY = h * 0.54;

    final gridPaint = Paint()
      ..color = StudioConsoleColors.bronzeBorder.withValues(alpha: 0.20)
      ..strokeWidth = 0.8;
    for (final frac in [0.22, 0.54, 0.86]) {
      canvas.drawLine(
        Offset(0, h * frac),
        Offset(w, h * frac),
        frac == 0.54
            ? (Paint()
                ..color = StudioConsoleColors.amber.withValues(alpha: 0.30)
                ..strokeWidth = 1.0)
            : gridPaint,
      );
    }
    for (int i = 0; i < bands.length; i++) {
      final x = w * 0.04 + (i / (bands.length - 1)) * (w * 0.92);
      canvas.drawLine(Offset(x, h * 0.16), Offset(x, h * 0.92), gridPaint);
    }

    // Real FFT Audio Spectrum layer (only drawn from real backend FFT samples)
    if (hasLiveFft && spectrumBins.isNotEmpty) {
      final bw = w / spectrumBins.length;
      final fftPaint = Paint()
        ..color = const Color(0xFF2DD4BF).withValues(alpha: 0.28);
      for (int i = 0; i < spectrumBins.length; i++) {
        final mag = spectrumBins[i].clamp(0.0, 1.0);
        final bh = mag * (h * 0.72);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(i * bw + 1, h - bh - 2, math.max(1.5, bw - 2.5), bh),
            const Radius.circular(1.5),
          ),
          fftPaint,
        );
      }
    }

    // Optional A/B Comparison Ghost Reference Spline
    if (comparisonSnapshot != null &&
        comparisonSnapshot!.gainsDb.length == bands.length) {
      final refPts = _buildPoints(
        size,
        comparisonSnapshot!.gainsDb,
        withDrive: false,
      );
      canvas.drawPath(
        _splinePath(refPts, size, zeroY),
        Paint()
          ..color = StudioConsoleColors.textMuted.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
    }

    // Primary EQ Response Spline
    final pts = _buildPoints(
      size,
      bands.map((b) => b.gainDb).toList(growable: false),
    );
    final curvePath = _splinePath(pts, size, zeroY);
    final fillPath = Path.from(curvePath)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    final glowColor = isEnabled
        ? StudioConsoleColors.amberBright
        : const Color(0xFF6B5D4F);
    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            glowColor.withValues(alpha: isEnabled ? 0.28 : 0.06),
            Colors.transparent,
          ],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      curvePath,
      Paint()
        ..color = glowColor
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
    for (final pt in pts) {
      canvas.drawCircle(pt, 2.8, Paint()..color = glowColor);
    }
  }

  @override
  bool shouldRepaint(covariant _HardwareCurvePainter oldDelegate) =>
      oldDelegate.bands != bands ||
      oldDelegate.isEnabled != isEnabled ||
      oldDelegate.hasLiveFft != hasLiveFft ||
      oldDelegate.spectrumBins != spectrumBins ||
      oldDelegate.preampDb != preampDb ||
      oldDelegate.bassBoost != bassBoost ||
      oldDelegate.trebleBoost != trebleBoost ||
      oldDelegate.comparisonSnapshot != comparisonSnapshot;
}

class MechanicalRotaryKnob extends StatefulWidget {
  final String label;
  final String tooltip;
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
  final VoidCallback? onDragBegin;
  final VoidCallback? onDragEnd;

  const MechanicalRotaryKnob({
    super.key,
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.tooltip = '',
    this.activeColor = StudioConsoleColors.amber,
    this.defaultValue = 0.0,
    this.enabled = true,
    this.bipolar = false,
    this.size = 64,
    this.onDragBegin,
    this.onDragEnd,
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
      if (prevRel.distance >= 9.0 && currRel.distance >= 9.0) {
        double dTheta =
            math.atan2(currRel.dy, currRel.dx) - math.atan2(prevRel.dy, prevRel.dx);
        if (dTheta > math.pi) dTheta -= 2 * math.pi;
        if (dTheta < -math.pi) dTheta += 2 * math.pi;
        deltaNorm = dTheta / (math.pi * 1.5);
      } else {
        final d = currGlobal - prevGlobal;
        deltaNorm = (-d.dy + d.dx * 0.72) / 135.0;
      }
    } else {
      final d = currGlobal - prevGlobal;
      deltaNorm = (-d.dy + d.dx * 0.72) / 135.0;
    }

    _emitValue((_dragValue ?? widget.value) + deltaNorm * span);
  }

  String get _formattedLiveValue {
    if (!_isDragging || _dragValue == null) return widget.valueText;
    final v = _dragValue!;
    if (widget.valueText.endsWith('%')) return '${(v * 100).round()}%';
    if (widget.valueText.endsWith('x')) return '${v.toStringAsFixed(2)}x';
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
        ? 0.46
        : (widget.enabled ? (0.14 + 0.22 * _normalized) : 0.0);

    return Listener(
      onPointerSignal: (event) {
        if (!widget.enabled) return;
        if (event is PointerScrollEvent) {
          widget.onDragBegin?.call();
          final step =
              (widget.max - widget.min) * (event.scrollDelta.dy > 0 ? -0.04 : 0.04);
          widget.onChanged((widget.value + step).clamp(widget.min, widget.max));
          widget.onDragEnd?.call();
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
                      widget.onDragBegin?.call();
                      setState(() {
                        _isDragging = true;
                        _dragValue = widget.value;
                      });
                    }
                    ..onDragPoints = _handlePolarPoints
                    ..onDragEnd = () {
                      widget.onDragEnd?.call();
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
                      widget.onDragBegin?.call();
                      final def = widget.defaultValue.clamp(widget.min, widget.max);
                      setState(() => _dragValue = def);
                      widget.onChanged(def);
                      widget.onDragEnd?.call();
                    };
                },
              ),
        },
        child: Tooltip(
          message: widget.tooltip.isNotEmpty
              ? '${widget.label}: ${widget.tooltip} ($_formattedLiveValue • Spin dial or double-tap reset)'
              : '${widget.label} ($_formattedLiveValue)',
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: _isDragging
                        ? StudioConsoleColors.amberBright
                        : StudioConsoleColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 5),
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
                          blurRadius: _isDragging ? 20 : 12,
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
                const SizedBox(height: 4),
                Text(
                  _formattedLiveValue,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 9.8,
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
    final trackR = outerR - 2.4;
    final bodyR = outerR * 0.80;
    final capR = outerR * 0.67;

    const startDeg = 135.0;
    const sweepDeg = 270.0;
    const startRad = startDeg * math.pi / 180.0;
    const fullSweepRad = sweepDeg * math.pi / 180.0;
    final pointerAngle = (startDeg + normalized * sweepDeg) * math.pi / 180.0;

    final trackRect = Rect.fromCircle(center: center, radius: trackR);
    canvas.drawArc(
      trackRect,
      startRad,
      fullSweepRad,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8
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
            ..strokeWidth = isDragging ? 3.8 : 3.0
            ..strokeCap = StrokeCap.round
            ..color = activeColor,
        );
      }
    }

    canvas.drawCircle(
      center.translate(0, 2.2),
      bodyR + 1.4,
      Paint()..color = Colors.black.withValues(alpha: 0.78),
    );
    canvas.drawCircle(
      center,
      bodyR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF545A63), Color(0xFF15171B)],
        ).createShader(Rect.fromCircle(center: center, radius: bodyR)),
    );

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
    const flutes = 16;
    for (int k = 0; k < flutes; k++) {
      final a = (k / flutes) * math.pi * 2;
      canvas.drawLine(
        Offset(math.cos(a) * (capR - 3.0), math.sin(a) * (capR - 3.0)),
        Offset(math.cos(a) * (bodyR - 0.3), math.sin(a) * (bodyR - 0.3)),
        Paint()
          ..strokeWidth = 1.2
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
        ..strokeWidth = 1.0
        ..color = isDragging
            ? activeColor
            : Colors.white.withValues(alpha: 0.30),
    );

    canvas.drawLine(
      Offset(capR * 0.25, 0),
      Offset(capR * 0.88, 0),
      Paint()
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round
        ..color = Colors.black.withValues(alpha: 0.72),
    );
    canvas.drawLine(
      Offset(capR * 0.25, 0),
      Offset(capR * 0.88, 0),
      Paint()
        ..strokeWidth = 1.9
        ..strokeCap = StrokeCap.round
        ..color = enabled ? activeColor : const Color(0xFF7C6F63),
    );
    if (enabled) {
      canvas.drawCircle(
        Offset(capR * 0.84, 0),
        2.2,
        Paint()..color = const Color(0xFFFFF4DC),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MechanicalKnobPainter oldDelegate) =>
      oldDelegate.normalized != normalized ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.bipolar != bipolar ||
      oldDelegate.enabled != enabled ||
      oldDelegate.isDragging != isDragging;
}

class MechanicalChannelFader extends StatefulWidget {
  final String freqLabel;
  final double gainDb;
  final bool enabled;
  final Color activeColor;
  final double faderHeight;
  final ValueChanged<double> onChanged;
  final VoidCallback? onDragBegin;
  final VoidCallback? onDragEnd;

  const MechanicalChannelFader({
    super.key,
    required this.freqLabel,
    required this.gainDb,
    required this.enabled,
    required this.onChanged,
    this.activeColor = StudioConsoleColors.amber,
    this.faderHeight = 136,
    this.onDragBegin,
    this.onDragEnd,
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
    const inset = 12.0;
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
          widget.onDragBegin?.call();
          final delta = event.scrollDelta.dy > 0 ? -0.5 : 0.5;
          widget.onChanged((widget.gainDb + delta).clamp(-12.0, 12.0));
          widget.onDragEnd?.call();
        }
      },
      child: Focus(
        onKeyEvent: (_, ev) {
          if (!widget.enabled || ev is! KeyDownEvent) {
            return KeyEventResult.ignored;
          }
          if (ev.logicalKey == LogicalKeyboardKey.arrowUp) {
            widget.onChanged((widget.gainDb + 0.5).clamp(-12.0, 12.0));
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.arrowDown) {
            widget.onChanged((widget.gainDb - 0.5).clamp(-12.0, 12.0));
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.home) {
            widget.onChanged(0.0);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Tooltip(
          message:
              '${widget.freqLabel} Hz: $gainStr dB • Drag vertically or double-tap for 0.0 dB',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                gainStr,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 8.8,
                  fontWeight: FontWeight.w800,
                  color: !widget.enabled
                      ? const Color(0xFF5D5045)
                      : (_isDragging || currentGain.abs() >= 0.3
                            ? StudioConsoleColors.amberBright
                            : StudioConsoleColors.textMuted),
                ),
              ),
              const SizedBox(height: 2),
              SizedBox(
                key: _trackKey,
                height: widget.faderHeight,
                width: 38,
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
                                widget.onDragBegin?.call();
                                setState(() {
                                  _isDragging = true;
                                  _dragGain = widget.gainDb;
                                });
                              }
                              ..onGlobalPosition = _updateFromGlobal
                              ..onDragEnd = () {
                                widget.onDragEnd?.call();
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
                                widget.onDragBegin?.call();
                                setState(() => _dragGain = 0.0);
                                widget.onChanged(0.0);
                                widget.onDragEnd?.call();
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
              const SizedBox(height: 3),
              Text(
                widget.freqLabel,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 8.8,
                  fontWeight: FontWeight.w700,
                  color: StudioConsoleColors.textMuted,
                ),
              ),
            ],
          ),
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
    const inset = 12.0;
    final trackX = size.width * 0.5;
    final topY = inset;
    final botY = size.height - inset;
    final usableH = botY - topY;
    final norm = ((gainDb + 12.0) / 24.0).clamp(0.0, 1.0);
    final capY = botY - norm * usableH;

    for (int step = 0; step <= 10; step++) {
      final y = topY + (usableH * step / 10.0);
      final isCenter = step == 5;
      final len = isCenter ? 6.0 : (step.isEven ? 4.0 : 2.2);
      final p = Paint()
        ..strokeWidth = isCenter ? 1.3 : 0.85
        ..color = isCenter
            ? (enabled
                  ? StudioConsoleColors.amber.withValues(alpha: 0.72)
                  : const Color(0xFF473729))
            : const Color(0xFF3E3024);
      canvas.drawLine(Offset(trackX - 5.5 - len, y), Offset(trackX - 5.5, y), p);
      canvas.drawLine(Offset(trackX + 5.5, y), Offset(trackX + 5.5 + len, y), p);
    }

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(trackX, size.height / 2),
          width: 4.0,
          height: usableH + 8,
        ),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFF050403),
    );

    canvas.drawLine(
      Offset(trackX, topY - 2),
      Offset(trackX, botY + 2),
      Paint()
        ..strokeWidth = 1.5
        ..color = enabled
            ? activeColor.withValues(alpha: 0.34)
            : const Color(0xFF33271D),
    );
    if (enabled) {
      canvas.drawLine(
        Offset(trackX, botY),
        Offset(trackX, capY),
        Paint()
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round
          ..color = activeColor,
      );
    }

    final capRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(trackX, capY), width: 17, height: 21),
      const Radius.circular(3.5),
    );
    canvas.drawRRect(
      capRect.shift(const Offset(0, 2.2)),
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
      Offset(trackX - 5.0, capY),
      Offset(trackX + 5.0, capY),
      Paint()
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF24160A).withValues(alpha: 0.8),
    );
  }

  @override
  bool shouldRepaint(covariant _FaderPainter oldDelegate) =>
      oldDelegate.gainDb != gainDb ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.enabled != enabled ||
      oldDelegate.isDragging != isDragging;
}

class MechanicalHardwareSwitch extends StatelessWidget {
  final String label;
  final IconData? icon;
  final IconData? trailingIcon;
  final bool isOn;
  final bool isSupported;
  final Color activeColor;
  final String? tooltip;
  final VoidCallback onTap;

  const MechanicalHardwareSwitch({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.trailingIcon,
    this.isOn = false,
    this.isSupported = true,
    this.activeColor = StudioConsoleColors.amber,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final content = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Opacity(
          opacity: isSupported ? 1.0 : 0.56,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8.5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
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
                width: isOn ? 1.2 : 0.95,
              ),
              boxShadow: [
                BoxShadow(
                  color: isOn
                      ? activeColor.withValues(alpha: 0.22)
                      : Colors.black.withValues(alpha: 0.5),
                  blurRadius: isOn ? 10 : 5,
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
                    size: 13.5,
                    color: isOn
                        ? StudioConsoleColors.amberBright
                        : StudioConsoleColors.textMuted,
                  ),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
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
                    size: 15,
                    color: StudioConsoleColors.textMuted,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: content);
    }
    return content;
  }
}

/// Interactive Sound Bank Preset Drawer supporting all 9 built-in presets +
/// Create, Save, Rename, and Delete Custom Presets.
Future<void> showStudioPresetManager({
  required BuildContext context,
  required EqualizerState eq,
  required EqualizerNotifier eqNotifier,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _PresetManagerSheetContent(initialEq: eq),
  );
}

class _PresetManagerSheetContent extends StatefulWidget {
  final EqualizerState initialEq;
  const _PresetManagerSheetContent({required this.initialEq});

  @override
  State<_PresetManagerSheetContent> createState() =>
      _PresetManagerSheetContentState();
}

class _PresetManagerSheetContentState extends State<_PresetManagerSheetContent> {
  final TextEditingController _nameCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _promptSaveCustom(
    BuildContext context,
    EqualizerNotifier notifier, {
    StudioCustomPreset? renameTarget,
  }) async {
    _nameCtrl.text = renameTarget?.name ?? '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        backgroundColor: const Color(0xFF1A130E),
        title: Text(
          renameTarget == null ? 'Save Custom Preset' : 'Rename Custom Preset',
          style: const TextStyle(color: StudioConsoleColors.textPrimary),
        ),
        content: TextField(
          controller: _nameCtrl,
          autofocus: true,
          style: const TextStyle(color: StudioConsoleColors.textPrimary),
          decoration: const InputDecoration(
            hintText: 'e.g. Studio Warm Master',
            hintStyle: TextStyle(color: StudioConsoleColors.textMuted),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: StudioConsoleColors.amber,
            ),
            onPressed: () => Navigator.of(dCtx).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok == true && _nameCtrl.text.trim().isNotEmpty) {
      if (renameTarget != null) {
        notifier.renameCustomPreset(renameTarget.id, _nameCtrl.text.trim());
      } else {
        notifier.saveCustomPreset(_nameCtrl.text.trim());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (ctx, ref, _) {
        final eq = ref.watch(equalizerProvider);
        final eqNotifier = ref.read(equalizerProvider.notifier);

        return Container(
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
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'SOUND BANK PRESETS',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.0,
                        color: StudioConsoleColors.amberBright,
                      ),
                    ),
                    const Spacer(),
                    MechanicalHardwareSwitch(
                      label: '+ Save Current',
                      isOn: true,
                      onTap: () => _promptSaveCustom(ctx, eqNotifier),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final p in kStudioEqPresets)
                      MechanicalHardwareSwitch(
                        label: p,
                        isOn: eq.activePreset == p,
                        onTap: () {
                          eqNotifier.applyPreset(p);
                          Navigator.of(ctx).pop();
                        },
                      ),
                  ],
                ),
                if (eq.customPresets.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'USER CUSTOM PRESETS',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.9,
                      color: StudioConsoleColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final custom in eq.customPresets)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: MechanicalHardwareSwitch(
                              label: custom.name,
                              isOn: eq.activePreset == custom.name,
                              onTap: () {
                                eqNotifier.applyPreset(custom.name);
                                Navigator.of(ctx).pop();
                              },
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'Rename Custom Preset',
                            icon: const Icon(
                              Icons.edit_rounded,
                              size: 18,
                              color: StudioConsoleColors.textMuted,
                            ),
                            onPressed: () => _promptSaveCustom(
                              ctx,
                              eqNotifier,
                              renameTarget: custom,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Delete Custom Preset',
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: StudioConsoleColors.meterRed,
                            ),
                            onPressed: () =>
                                eqNotifier.deleteCustomPreset(custom.id),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Shared Mastering Utility & Advanced Engine Capabilities Drawer inside Console.
class StudioAdvancedDrawer extends StatelessWidget {
  final EqualizerState eq;
  final EqualizerNotifier eqNotifier;
  final AudioStudioState studio;
  final AudioStudioNotifier studioNotifier;
  final AudioTelemetryState telemetry;
  final Future<bool> Function() onEnableAndroidVuTap;

  const StudioAdvancedDrawer({
    super.key,
    required this.eq,
    required this.eqNotifier,
    required this.studio,
    required this.studioNotifier,
    required this.telemetry,
    required this.onEnableAndroidVuTap,
  });

  Widget _capRow(String label, StudioSupportLevel level, String detail) {
    final Color badgeColor;
    final String badgeText;
    switch (level) {
      case StudioSupportLevel.nativeHardware:
        badgeColor = const Color(0xFF22C55E);
        badgeText = 'REAL DSP';
        break;
      case StudioSupportLevel.scalarTrim:
        badgeColor = StudioConsoleColors.amberBright;
        badgeText = 'GAIN TRIM';
        break;
      case StudioSupportLevel.unsupported:
        badgeColor = StudioConsoleColors.textMuted;
        badgeText = 'ENGINE N/A';
        break;
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: badgeColor.withValues(alpha: 0.55)),
            ),
            child: Text(
              badgeText,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 8.5,
                fontWeight: FontWeight.w900,
                color: badgeColor,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: StudioConsoleColors.textPrimary,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 10,
                color: StudioConsoleColors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sliderRow({
    required String label,
    required String valueText,
    required double value,
    required double min,
    required double max,
    required ValueChanged<double> onChanged,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 118,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: StudioConsoleColors.textPrimary,
            ),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderThemeData(
              activeTrackColor: StudioConsoleColors.amber,
              inactiveTrackColor: const Color(0xFF281D14),
              thumbColor: StudioConsoleColors.amberBright,
              overlayColor: StudioConsoleColors.amber.withValues(alpha: 0.2),
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            ),
            child: Slider(
              value: value.clamp(min, max).toDouble(),
              min: min,
              max: max,
              onChanged: onChanged,
            ),
          ),
        ),
        SizedBox(
          width: 56,
          child: Text(
            valueText,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: StudioConsoleColors.amberBright,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final caps = telemetry.capabilities;
    return MechanicalChassisCard(
      recessed: true,
      borderRadius: 14,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'MASTERING PARAMETERS & ENGINE DIAGNOSTICS',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.85,
                  color: StudioConsoleColors.amberBright,
                ),
              ),
              const Spacer(),
              Text(
                caps.engineLabel,
                style: const TextStyle(
                  fontSize: 9.5,
                  color: StudioConsoleColors.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _sliderRow(
            label: 'Master Output',
            valueText:
                '${eq.masterGainDb >= 0 ? '+' : ''}${eq.masterGainDb.toStringAsFixed(1)} dB',
            value: eq.masterGainDb,
            min: -12.0,
            max: 6.0,
            onChanged: eqNotifier.setMasterGainDb,
          ),
          _sliderRow(
            label: 'Reverb Mix',
            valueText: '${(studio.reverbWetDryMix * 100).round()}%',
            value: studio.reverbWetDryMix,
            min: 0.0,
            max: 1.0,
            onChanged: studioNotifier.setReverbMix,
          ),
          _sliderRow(
            label: 'Room Size',
            valueText: '${(studio.reverbRoomSize * 100).round()}%',
            value: studio.reverbRoomSize,
            min: 0.2,
            max: 1.0,
            onChanged: studioNotifier.setReverbRoomSize,
          ),
          _sliderRow(
            label: 'Reverb Decay',
            valueText: '${studio.reverbDecay.toStringAsFixed(1)}s',
            value: studio.reverbDecay,
            min: 0.5,
            max: 8.0,
            onChanged: studioNotifier.setReverbDecay,
          ),
          _sliderRow(
            label: 'Slowed Depth',
            valueText: '${(studio.slowedIntensity * 100).round()}%',
            value: studio.slowedIntensity,
            min: 0.0,
            max: 1.0,
            onChanged: studioNotifier.setSlowedIntensity,
          ),
          _sliderRow(
            label: 'Vocal Cut Depth',
            valueText: '${(studio.vocalAttenuation * 100).round()}%',
            value: studio.vocalAttenuation,
            min: 0.0,
            max: 1.0,
            onChanged: studioNotifier.setVocalAttenuation,
          ),
          if (!kIsWeb &&
              defaultTargetPlatform == TargetPlatform.android &&
              !telemetry.visualizerPermissionEnabled) ...[
            const SizedBox(height: 6),
            MechanicalHardwareSwitch(
              label: 'Enable Live Hardware VU + FFT Meter Tap (Android Session)',
              icon: Icons.sensors_rounded,
              isOn: true,
              onTap: onEnableAndroidVuTap,
            ),
          ],
          const Divider(height: 16, color: Color(0xFF2D2118)),
          _capRow('10-Band EQ + Bass/Treble', caps.eqBandsSupport, 'Biquad / Hardware EQ'),
          _capRow('Pre-Amp & Master Output', caps.preampAndMasterSupport, 'Loudness / Gain Stage'),
          _capRow('Spatial Stereo Width', caps.spatialSupport, 'Win M-S / Virtualizer / Web'),
          _capRow('Spatial Reverb / Room', caps.reverbSupport, 'Win Freeverb / EnvReverb / Web IR'),
          _capRow('Karaoke Vocal Cut', caps.vocalCutSupport, 'Win WASAPI / Web M-S Cut'),
          _capRow('Independent Speed / Pitch', caps.independentPitchSupport, 'Time-Stretch vs Pitch'),
          _capRow('Live Stereo VU + FFT', caps.liveMeteringSupport, 'Real Session Samples'),
        ],
      ),
    );
  }
}
