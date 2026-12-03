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

String formatEqFreqLabel(int hz) {
  if (hz >= 1000) {
    return '${(hz / 1000).toInt()}k';
  }
  return '$hz';
}

/// Zero-slop rotary drag recognizer with built-in double-tap detection so knobs
/// never wait on PanGestureRecognizer's 18px kPanSlop or fight parent scrollers.
class _DirectRotaryRecognizer extends OneSequenceGestureRecognizer {
  bool enabled;
  VoidCallback? onDragStart;
  ValueChanged<Offset>? onDragDelta;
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
  String get debugDescription => 'direct_rotary_knob';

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
      final delta = event.position - _lastPos!;
      _lastPos = event.position;
      _maxTravel = math.max(_maxTravel, (event.position - _origin!).distance);
      if (!_accepted && _maxTravel >= 1.5) {
        _accepted = true;
        resolve(GestureDisposition.accepted);
        onDragStart?.call();
      }
      if (_accepted && delta != Offset.zero) {
        onDragDelta?.call(delta);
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

/// Zero-slop vertical fader recognizer that yields horizontal swipes cleanly to the
/// 10-band horizontal rack while immediately owning vertical slides and taps.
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
        if (dy >= 2.5) {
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

/// Tactile brushed-aluminum CNC chassis panel with prismatic top rim highlight
/// and corner hex mounting screws.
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
        ? const Color(0xFF192131)
        : const Color(0xFFEEF2F8);
    final bottomSurface = isDark
        ? const Color(0xFF0A0E16)
        : const Color(0xFFD5DEE9);
    final outerBorder = isDark
        ? const Color(0xFF334059)
        : const Color(0xFFAAB6C9);
    final innerBevel = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.white.withValues(alpha: 0.78);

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
            color: Colors.black.withValues(alpha: isDark ? 0.56 : 0.15),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
          BoxShadow(
            color: accentColor.withValues(alpha: isDark ? 0.08 : 0.05),
            blurRadius: 20,
            spreadRadius: -3,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius - 1),
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: innerBevel, width: 0.85),
            borderRadius: BorderRadius.circular(borderRadius - 1),
          ),
          child: Stack(
            children: [
              // Subtle top prismatic edge highlight line
              Positioned(
                top: 0,
                left: 20,
                right: 20,
                height: 1.6,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        accentColor.withValues(alpha: isDark ? 0.55 : 0.42),
                        Colors.white.withValues(alpha: isDark ? 0.35 : 0.6),
                        accentColor.withValues(alpha: isDark ? 0.55 : 0.42),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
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
            ? [const Color(0xFF56637A), const Color(0xFF1A212D)]
            : [const Color(0xFFFFFFFF), const Color(0xFF8C98AB)],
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

/// Eye-catchy Hi-Fi CNC-machined rotary potentiometer with prismatic glow aura,
/// diamond-cut knurled rim, immediate responsive pan/rotary drag (won't be stolen by ListView),
/// scroll-wheel precision, haptic step feedback, and double-tap reset.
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
    required this.activeColor,
    required this.onChanged,
    this.defaultValue = 0.0,
    this.enabled = true,
    this.bipolar = false,
    this.size = 76,
  });

  @override
  State<MechanicalRotaryKnob> createState() => _MechanicalRotaryKnobState();
}

class _MechanicalRotaryKnobState extends State<MechanicalRotaryKnob> {
  bool _isDragging = false;
  int _lastStepBucket = -1;
  double? _dragValue;

  double get _displayValue => _isDragging && _dragValue != null
      ? _dragValue!
      : widget.value;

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
    final bucket = (((clamped - widget.min) / (widget.max - widget.min)) * 20)
        .round();
    if (!kIsWeb && bucket != _lastStepBucket && _isDragging) {
      _lastStepBucket = bucket;
      HapticFeedback.selectionClick();
    }
    widget.onChanged(clamped);
  }

  void _handleDragDelta(Offset delta) {
    if (!widget.enabled) return;
    final span = widget.max - widget.min;
    final dx = delta.dx;
    final dy = -delta.dy; // up is positive
    final double deltaUnits;
    if ((dx >= 0 && dy >= 0) || (dx <= 0 && dy <= 0)) {
      deltaUnits = dy + dx * 0.72;
    } else {
      deltaUnits = dy.abs() >= dx.abs() ? dy : dx;
    }
    final current = _dragValue ?? widget.value;
    _emitValue(current + deltaUnits * span / 115.0);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelColor = isDark
        ? const Color(0xFFC3CEE0)
        : const Color(0xFF3E4A60);
    final visorBg = isDark
        ? const Color(0xFF06090F)
        : const Color(0xFF141D2B);
    final effectiveColor = widget.enabled
        ? widget.activeColor
        : (isDark ? const Color(0xFF566074) : const Color(0xFF8390A3));
    final glowBoost = _isDragging
        ? 0.42
        : (widget.enabled ? (0.14 + 0.18 * _normalized) : 0.0);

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
                    ..onDragDelta = _handleDragDelta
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
          message: '${widget.label} (${widget.valueText}) • Drag or double-tap to reset',
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    letterSpacing: 1.05,
                    fontWeight: FontWeight.w800,
                    color: _isDragging ? widget.activeColor : labelColor,
                  ),
                ),
                const SizedBox(height: 6),
                AnimatedScale(
                  scale: _isDragging ? 1.05 : 1.0,
                  duration: const Duration(milliseconds: 110),
                  child: Container(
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
                        isDark: isDark,
                        bipolar: widget.bipolar,
                        enabled: widget.enabled,
                        isDragging: _isDragging,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 110),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: visorBg,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: effectiveColor.withValues(
                        alpha: _isDragging ? 0.9 : (widget.enabled ? 0.5 : 0.2),
                      ),
                      width: _isDragging ? 1.2 : 0.9,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: effectiveColor.withValues(
                          alpha: _isDragging ? 0.28 : 0.10,
                        ),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                  child: Text(
                    widget.valueText,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: widget.enabled
                          ? widget.activeColor
                          : const Color(0xFF7D889B),
                    ),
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
  final bool isDark;
  final bool bipolar;
  final bool enabled;
  final bool isDragging;

  _MechanicalKnobPainter({
    required this.normalized,
    required this.activeColor,
    required this.isDark,
    required this.bipolar,
    required this.enabled,
    required this.isDragging,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width * 0.48;
    final tickOuterR = outerR;
    final tickInnerR = outerR - 4.8;
    final bodyR = outerR * 0.77;
    final capR = outerR * 0.62;

    const startDeg = 135.0;
    const sweepDeg = 270.0;
    const totalTicks = 25;

    // 1. Background brushed track arc + prismatic illuminated progress arc
    final trackRect = Rect.fromCircle(center: center, radius: outerR - 2.4);
    const startRad = startDeg * math.pi / 180.0;
    const fullSweepRad = sweepDeg * math.pi / 180.0;
    canvas.drawArc(
      trackRect,
      startRad,
      fullSweepRad,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..color = isDark
            ? const Color(0xFF202939)
            : const Color(0xFFAAB7CA),
    );

    if (enabled) {
      final double arcStartFrac = bipolar ? math.min(0.5, normalized) : 0.0;
      final double arcEndFrac = bipolar ? math.max(0.5, normalized) : normalized;
      if ((arcEndFrac - arcStartFrac).abs() > 0.008) {
        canvas.drawArc(
          trackRect,
          startRad + arcStartFrac * fullSweepRad,
          (arcEndFrac - arcStartFrac) * fullSweepRad,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = isDragging ? 3.8 : 3.0
            ..strokeCap = StrokeCap.round
            ..color = activeColor,
        );
      }
    }

    // 2. Calibrated radial scale LED pips (25 steps)
    for (int i = 0; i < totalTicks; i++) {
      final frac = i / (totalTicks - 1);
      final rad = (startDeg + frac * sweepDeg) * math.pi / 180.0;
      final isMajor = i == 0 || i == 12 || i == 24;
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
        center.dx + math.cos(rad) * (isMajor ? tickInnerR - 2.0 : tickInnerR),
        center.dy + math.sin(rad) * (isMajor ? tickInnerR - 2.0 : tickInnerR),
      );
      final p2 = Offset(
        center.dx + math.cos(rad) * (isMajor ? tickOuterR + 0.8 : tickOuterR),
        center.dy + math.sin(rad) * (isMajor ? tickOuterR + 0.8 : tickOuterR),
      );
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = isMajor ? 2.2 : 1.3
          ..color = lit
              ? activeColor
              : (isDark ? const Color(0xFF334056) : const Color(0xFF8B99AF)),
      );
    }

    // 3. Recessed aluminum housing shadow & diamond-cut chrome bevel ring
    canvas.drawCircle(
      center.translate(0, 2.5),
      bodyR + 1.8,
      Paint()..color = Colors.black.withValues(alpha: isDark ? 0.78 : 0.36),
    );
    final skirtRect = Rect.fromCircle(center: center, radius: bodyR);
    canvas.drawCircle(
      center,
      bodyR,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFF4C5872), const Color(0xFF141A24)]
              : [const Color(0xFFC5CFDF), const Color(0xFF6B778D)],
        ).createShader(skirtRect),
    );

    // 4. Precision diamond knurling grooves around collar
    const knurlCount = 28;
    for (int k = 0; k < knurlCount; k++) {
      final kr = (k / knurlCount) * math.pi * 2;
      final kp1 = Offset(
        center.dx + math.cos(kr) * (bodyR - 2.8),
        center.dy + math.sin(kr) * (bodyR - 2.8),
      );
      final kp2 = Offset(
        center.dx + math.cos(kr) * (bodyR + 0.4),
        center.dy + math.sin(kr) * (bodyR + 0.4),
      );
      canvas.drawLine(
        kp1,
        kp2,
        Paint()
          ..strokeWidth = 1.25
          ..color = k.isEven
              ? Colors.black.withValues(alpha: 0.6)
              : Colors.white.withValues(alpha: isDark ? 0.20 : 0.42),
      );
    }

    // 5. Brushed anodized conical metal cap with concentric lathe shine
    final capRect = Rect.fromCircle(center: center, radius: capR);
    canvas.drawCircle(
      center,
      capR,
      Paint()
        ..shader = SweepGradient(
          colors: isDark
              ? const [
                  Color(0xFF283142),
                  Color(0xFF4B5972),
                  Color(0xFF1D2432),
                  Color(0xFF404D65),
                  Color(0xFF283142),
                ]
              : const [
                  Color(0xFFDCE4EF),
                  Color(0xFFFFFFFF),
                  Color(0xFFBFCAD9),
                  Color(0xFFF3F6FB),
                  Color(0xFFDCE4EF),
                ],
        ).createShader(capRect),
    );
    canvas.drawCircle(
      center,
      capR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = isDragging
            ? activeColor.withValues(alpha: 0.85)
            : Colors.white.withValues(alpha: isDark ? 0.28 : 0.78),
    );
    // Subtle inner lathe ring & glowing center core accent
    canvas.drawCircle(
      center,
      capR * 0.36,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = (enabled ? activeColor : Colors.grey).withValues(alpha: 0.25),
    );

    // 6. Luminous laser pointer line & glowing gem tip
    final pointerAngle = (startDeg + normalized * sweepDeg) * math.pi / 180.0;
    final innerDot = Offset(
      center.dx + math.cos(pointerAngle) * (capR * 0.24),
      center.dy + math.sin(pointerAngle) * (capR * 0.24),
    );
    final tipDot = Offset(
      center.dx + math.cos(pointerAngle) * (capR * 0.85),
      center.dy + math.sin(pointerAngle) * (capR * 0.85),
    );
    canvas.drawLine(
      innerDot,
      tipDot,
      Paint()
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round
        ..color = Colors.black.withValues(alpha: 0.7),
    );
    canvas.drawLine(
      innerDot,
      tipDot,
      Paint()
        ..strokeWidth = 1.9
        ..strokeCap = StrokeCap.round
        ..color = enabled ? activeColor : const Color(0xFF8390A3),
    );
    if (enabled) {
      canvas.drawCircle(
        tipDot,
        3.6,
        Paint()..color = activeColor.withValues(alpha: 0.42),
      );
      canvas.drawCircle(tipDot, 2.0, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(covariant _MechanicalKnobPainter oldDelegate) {
    return oldDelegate.normalized != normalized ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.isDark != isDark ||
        oldDelegate.bipolar != bipolar ||
        oldDelegate.enabled != enabled ||
        oldDelegate.isDragging != isDragging;
  }
}

/// Pro-console vertical linear fader strip with immediate eager vertical pan
/// (never stolen by BottomSheet / ListView), 9-segment VU ladder, and 3D aluminum cap.
class MechanicalChannelFader extends StatefulWidget {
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

  @override
  State<MechanicalChannelFader> createState() => _MechanicalChannelFaderState();
}

class _MechanicalChannelFaderState extends State<MechanicalChannelFader> {
  final GlobalKey _trackKey = GlobalKey();
  bool _isDragging = false;
  double? _dragGain;

  double get _effectiveGain => _isDragging && _dragGain != null
      ? _dragGain!
      : widget.gainDb;

  @override
  void didUpdateWidget(covariant MechanicalChannelFader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isDragging) {
      _dragGain = widget.gainDb;
    }
  }

  double _offsetToGain(double localY) {
    const inset = 14.0;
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final visorBg = isDark
        ? const Color(0xFF06090F)
        : const Color(0xFF151E2C);
    final currentGain = _effectiveGain;
    final formattedGain = currentGain >= 0
        ? '+${currentGain.toStringAsFixed(1)}'
        : currentGain.toStringAsFixed(1);
    final isHot = widget.enabled && currentGain.abs() >= 0.3;

    return Listener(
      onPointerSignal: (event) {
        if (!widget.enabled) return;
        if (event is PointerScrollEvent) {
          final delta = event.scrollDelta.dy > 0 ? -0.5 : 0.5;
          widget.onChanged((widget.gainDb + delta).clamp(-12.0, 12.0));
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
                ? [const Color(0xFF151B27), const Color(0xFF090C12)]
                : [const Color(0xFFE3EAF4), const Color(0xFFCFD8E6)],
          ),
          border: Border.all(
            color: _isDragging
                ? widget.activeColor.withValues(alpha: 0.65)
                : (isDark
                      ? Colors.white.withValues(alpha: 0.09)
                      : Colors.black.withValues(alpha: 0.14)),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 2.5),
              decoration: BoxDecoration(
                color: visorBg,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: isHot
                      ? widget.activeColor.withValues(alpha: 0.52)
                      : Colors.white.withValues(alpha: 0.1),
                  width: 0.85,
                ),
              ),
              child: Text(
                formattedGain,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  color: !widget.enabled
                      ? const Color(0xFF6B7487)
                      : (isHot ? widget.activeColor : const Color(0xFFB7C3D6)),
                ),
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              key: _trackKey,
              height: widget.faderHeight,
              width: 46,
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
                    isDark: isDark,
                    isDragging: _isDragging,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : Colors.black.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                widget.freqLabel,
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
  final bool isDragging;

  _FaderPainter({
    required this.gainDb,
    required this.activeColor,
    required this.enabled,
    required this.isDark,
    required this.isDragging,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 14.0;
    final trackCenterX = size.width * 0.43;
    final topY = inset;
    final botY = size.height - inset;
    final usableH = botY - topY;
    final zeroY = topY + usableH * 0.5;
    final norm = ((gainDb + 12.0) / 24.0).clamp(0.0, 1.0);
    final knobY = botY - norm * usableH;

    // 1. Etched dB calibration ruler ticks
    for (int step = 0; step <= 8; step++) {
      final y = topY + (usableH * step / 8.0);
      final isCenter = step == 4;
      final isMajor = step % 2 == 0;
      final len = isCenter ? 7.0 : (isMajor ? 5.0 : 3.0);
      final tickColor = isCenter
          ? (enabled ? const Color(0xFFFBBF24) : const Color(0xFF7B8599))
          : (isDark ? const Color(0xFF3E4A5F) : const Color(0xFF7B889D));
      final p = Paint()
        ..strokeWidth = isCenter ? 1.5 : 0.9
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
        width: 5.5,
        height: usableH + 8,
      ),
      const Radius.circular(2.75),
    );
    canvas.drawRRect(slotRect, Paint()..color = const Color(0xFF04060A));
    canvas.drawRRect(
      slotRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = Colors.white.withValues(alpha: isDark ? 0.14 : 0.4),
    );

    // 3. Glowing neon centerline inside slot from 0 dB
    if (enabled && (knobY - zeroY).abs() > 1.5) {
      final fillRect = Rect.fromLTRB(
        trackCenterX - 1.7,
        math.min(zeroY, knobY),
        trackCenterX + 1.7,
        math.max(zeroY, knobY),
      );
      canvas.drawRect(fillRect, Paint()..color = activeColor);
    }

    // 4. Right-side 9-segment prismatic LED VU ladder
    final ledX = size.width - 7.0;
    final activeLeds = enabled ? ((gainDb.abs() / 12.0) * 9).round().clamp(1, 9) : 0;
    for (int i = 0; i < 9; i++) {
      final ly = botY - (i / 8.0) * usableH;
      final isLit = i < activeLeds;
      final segColor = i >= 7
          ? const Color(0xFFFF4D8D)
          : (i >= 4 ? activeColor : const Color(0xFF34D399));
      final segRect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(ledX, ly), width: 5.5, height: 3.0),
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
      const Radius.circular(3.8),
    );
    canvas.drawRRect(
      capRect.shift(const Offset(0, 2)),
      Paint()..color = Colors.black.withValues(alpha: 0.65),
    );
    canvas.drawRRect(
      capRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isDark
              ? const [
                  Color(0xFF727E96),
                  Color(0xFF2D3545),
                  Color(0xFF1D232F),
                  Color(0xFF535F77),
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
        ..strokeWidth = isDragging ? 1.3 : 0.9
        ..color = isDragging
            ? activeColor
            : Colors.white.withValues(alpha: isDark ? 0.38 : 0.8),
    );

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
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..color = enabled ? activeColor : const Color(0xFF7B8599),
    );
  }

  @override
  bool shouldRepaint(covariant _FaderPainter oldDelegate) {
    return oldDelegate.gainDb != gainDb ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.enabled != enabled ||
        oldDelegate.isDark != isDark ||
        oldDelegate.isDragging != isDragging;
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
                      activeColor.withValues(alpha: isDark ? 0.30 : 0.22),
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
                    ? activeColor.withValues(alpha: 0.28)
                    : Colors.black.withValues(alpha: isDark ? 0.45 : 0.12),
                blurRadius: isOn ? 12 : 5,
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
                      ? activeColor
                      : (isDark
                            ? const Color(0xFF283142)
                            : const Color(0xFF939FB3)),
                  boxShadow: isOn
                      ? [
                          BoxShadow(
                            color: activeColor.withValues(alpha: 0.9),
                            blurRadius: 7,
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
                      activeColor.withValues(alpha: isDark ? 0.34 : 0.24),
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
                  boxShadow: selected
                      ? [
                          BoxShadow(
                            color: activeColor.withValues(alpha: 0.75),
                            blurRadius: 6,
                          ),
                        ]
                      : null,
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
      final barPaint = Paint()..color = activeColor.withValues(alpha: 0.12);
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
            glowColor.withValues(alpha: isEnabled ? 0.34 : 0.06),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = glowColor
        ..strokeWidth = 2.6
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );

    for (final p in points) {
      if (isEnabled) {
        canvas.drawCircle(p, 5.5, Paint()..color = glowColor.withValues(alpha: 0.28));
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
