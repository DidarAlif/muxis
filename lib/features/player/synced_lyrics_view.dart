import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/muxis_colors.dart';
import '../../shared/models/lyrics_line.dart';

/// Shared synchronized lyrics scroller that always keeps the currently playing
/// line centered in the vertical middle with previous lines above and upcoming
/// lines below.
class MuxisSyncedLyricsView extends StatefulWidget {
  final List<LyricsLine> lyrics;
  final Duration currentPosition;
  final bool isDark;
  final Color accent;
  final ValueChanged<Duration>? onSeek;
  final String? trackKey;
  final double activeFontSize;
  final double inactiveFontSize;
  final double horizontalPadding;

  const MuxisSyncedLyricsView({
    super.key,
    required this.lyrics,
    required this.currentPosition,
    required this.isDark,
    required this.accent,
    this.onSeek,
    this.trackKey,
    this.activeFontSize = 21.0,
    this.inactiveFontSize = 15.5,
    this.horizontalPadding = 8.0,
  });

  @override
  State<MuxisSyncedLyricsView> createState() => _MuxisSyncedLyricsViewState();
}

class _MuxisSyncedLyricsViewState extends State<MuxisSyncedLyricsView> {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _lineKeys = <int, GlobalKey>{};
  int _lastCenteredIdx = -2;
  double _lastViewportH = 0.0;

  @override
  void didUpdateWidget(covariant MuxisSyncedLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final trackChanged =
        oldWidget.trackKey != widget.trackKey ||
        oldWidget.lyrics.length != widget.lyrics.length;
    if (trackChanged) {
      _lineKeys.clear();
      _lastCenteredIdx = -2;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        _scrollController.jumpTo(0.0);
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  int _findActiveIndex(Duration position) {
    for (int i = 0; i < widget.lyrics.length; i++) {
      final line = widget.lyrics[i];
      if (position >= line.startTime &&
          (line.endTime == null || position < line.endTime!)) {
        return i;
      }
    }
    if (widget.lyrics.isNotEmpty && position >= widget.lyrics.last.startTime) {
      return widget.lyrics.length - 1;
    }
    return -1;
  }

  GlobalKey _keyFor(int index) {
    return _lineKeys.putIfAbsent(index, () => GlobalKey());
  }

  void _scheduleCenter(int activeIdx, double viewportH) {
    final sizeChanged = (viewportH - _lastViewportH).abs() > 16.0;
    if (activeIdx == _lastCenteredIdx && !sizeChanged) return;
    _lastCenteredIdx = activeIdx;
    _lastViewportH = viewportH;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      if (activeIdx < 0) {
        _scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 360),
          curve: Curves.easeOutCubic,
        );
        return;
      }
      final targetCtx = _lineKeys[activeIdx]?.currentContext;
      if (targetCtx != null) {
        Scrollable.ensureVisible(
          targetCtx,
          alignment: 0.5,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final activeIdx = _findActiveIndex(widget.currentPosition);
    final textPrimary = widget.isDark
        ? MuxisColors.textPrimaryDark
        : MuxisColors.textPrimaryLight;
    final baseText = widget.isDark ? Colors.white : MuxisColors.textMutedLight;
    final transBase = widget.isDark
        ? Colors.white
        : MuxisColors.textMutedLight;

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportH =
            constraints.maxHeight.isFinite && constraints.maxHeight > 0
            ? constraints.maxHeight
            : 340.0;
        final halfViewportPad = math.max(
          24.0,
          (viewportH * 0.5) - (widget.activeFontSize + 18.0),
        );

        _scheduleCenter(activeIdx, viewportH);

        return ShaderMask(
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
              stops: [0.0, 0.16, 0.84, 1.0],
            ).createShader(bounds);
          },
          blendMode: BlendMode.dstIn,
          child: SingleChildScrollView(
            controller: _scrollController,
            padding: EdgeInsets.symmetric(vertical: halfViewportPad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: List<Widget>.generate(widget.lyrics.length, (i) {
                final line = widget.lyrics[i];
                final isActive = i == activeIdx;
                final dist = activeIdx < 0 ? i : (i - activeIdx).abs();

                final double lineAlpha;
                if (isActive) {
                  lineAlpha = 1.0;
                } else if (dist == 1) {
                  lineAlpha = widget.isDark ? 0.68 : 0.78;
                } else if (dist == 2) {
                  lineAlpha = widget.isDark ? 0.44 : 0.55;
                } else {
                  lineAlpha = widget.isDark ? 0.26 : 0.38;
                }

                return Container(
                  key: _keyFor(i),
                  margin: EdgeInsets.symmetric(vertical: isActive ? 4.0 : 1.0),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: isActive
                        ? widget.accent.withValues(
                            alpha: widget.isDark ? 0.12 : 0.10,
                          )
                        : Colors.transparent,
                    border: isActive
                        ? Border.all(
                            color: widget.accent.withValues(
                              alpha: widget.isDark ? 0.26 : 0.22,
                            ),
                          )
                        : null,
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: widget.onSeek != null
                        ? () => widget.onSeek!(line.startTime)
                        : null,
                    child: AnimatedPadding(
                      duration: const Duration(milliseconds: 220),
                      padding: EdgeInsets.symmetric(
                        horizontal: widget.horizontalPadding,
                        vertical: isActive ? 12.0 : 8.0,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            width: isActive ? 3.5 : 0.0,
                            height: isActive ? 22.0 : 0.0,
                            margin: EdgeInsets.only(right: isActive ? 10.0 : 0),
                            decoration: BoxDecoration(
                              color: widget.accent,
                              borderRadius: BorderRadius.circular(4),
                              boxShadow: isActive
                                  ? [
                                      BoxShadow(
                                        color: widget.accent.withValues(
                                          alpha: 0.65,
                                        ),
                                        blurRadius: 10,
                                      ),
                                    ]
                                  : null,
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                AnimatedDefaultTextStyle(
                                  duration: const Duration(milliseconds: 220),
                                  style: TextStyle(
                                    fontSize: isActive
                                        ? widget.activeFontSize
                                        : (dist == 1
                                              ? widget.inactiveFontSize + 0.8
                                              : widget.inactiveFontSize),
                                    fontWeight: isActive
                                        ? FontWeight.w800
                                        : (dist == 1
                                              ? FontWeight.w600
                                              : FontWeight.w500),
                                    height: 1.35,
                                    color: isActive
                                        ? textPrimary
                                        : baseText.withValues(alpha: lineAlpha),
                                    shadows: isActive
                                        ? [
                                            Shadow(
                                              color: widget.accent.withValues(
                                                alpha: widget.isDark
                                                    ? 0.72
                                                    : 0.30,
                                              ),
                                              blurRadius: 14,
                                            ),
                                          ]
                                        : null,
                                  ),
                                  child: Text(line.text),
                                ),
                                if (line.translation != null) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    line.translation!,
                                    style: TextStyle(
                                      fontSize: widget.inactiveFontSize - 2.5,
                                      fontWeight: FontWeight.w500,
                                      color: isActive
                                          ? widget.accent
                                          : transBase.withValues(
                                              alpha: lineAlpha * 0.78,
                                            ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        );
      },
    );
  }
}
