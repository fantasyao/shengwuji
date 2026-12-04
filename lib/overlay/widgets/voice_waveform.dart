import 'dart:math' as math;

import 'package:flutter/material.dart';

class VoiceWaveform extends StatelessWidget {
  static const double barWidth = 3.0;

  static const double barGap = 3.0;

  static const double cursorWidth = 2.0;

  static const double cursorGap = 4.0;

  static const Color cursorColor = Color(0xFFFF6B6B);

  final List<double> levels;

  final bool dockLeft;

  const VoiceWaveform({super.key, required this.levels, this.dockLeft = false});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.infinite,
      painter: VoiceWaveformPainter(levels: levels, dockLeft: dockLeft),
    );
  }
}

class VoiceWaveformPainter extends CustomPainter {
  static const double _minBarHeight = 4.0;

  final List<double> levels;

  final bool dockLeft;

  const VoiceWaveformPainter({required this.levels, required this.dockLeft});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final pitch = VoiceWaveform.barWidth + VoiceWaveform.barGap;
    final reserveCursor =
        size.width >=
        VoiceWaveform.cursorWidth + VoiceWaveform.cursorGap + pitch;
    final cursorSpace = reserveCursor
        ? VoiceWaveform.cursorWidth + VoiceWaveform.cursorGap
        : 0.0;
    final usable = size.width - cursorSpace;
    final capacity = usable < VoiceWaveform.barWidth
        ? 0
        : ((usable - VoiceWaveform.barWidth) / pitch).floor() + 1;
    final count = math.min(levels.length, capacity);
    if (count <= 0) return;

    final barPaint = Paint()..style = PaintingStyle.fill;
    for (var k = 0; k < count; k++) {
      final level = levels[levels.length - 1 - k].clamp(0.0, 1.0);
      final barHeight = _minBarHeight + level * (size.height - _minBarHeight);
      final left = dockLeft
          ? cursorSpace + k * pitch
          : size.width - cursorSpace - (k + 1) * pitch + VoiceWaveform.barGap;
      final recency = count == 1 ? 1.0 : 1.0 - k / (count - 1);
      barPaint.color = Colors.white.withValues(alpha: 0.35 + 0.6 * recency);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            left,
            (size.height - barHeight) / 2,
            VoiceWaveform.barWidth,
            barHeight,
          ),
          const Radius.circular(VoiceWaveform.barWidth / 2),
        ),
        barPaint,
      );
    }

    if (!reserveCursor) return;
    final cursorHeight = size.height * 0.62;
    final cursorLeft = dockLeft ? 0.0 : size.width - VoiceWaveform.cursorWidth;
    final cursorPaint = Paint()..color = VoiceWaveform.cursorColor;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          cursorLeft,
          (size.height - cursorHeight) / 2,
          VoiceWaveform.cursorWidth,
          cursorHeight,
        ),
        const Radius.circular(VoiceWaveform.cursorWidth / 2),
      ),
      cursorPaint,
    );
  }

  @override
  bool shouldRepaint(covariant VoiceWaveformPainter oldDelegate) {
    if (oldDelegate.dockLeft != dockLeft) return true;
    if (oldDelegate.levels.length != levels.length) return true;
    for (var i = 0; i < levels.length; i++) {
      if ((oldDelegate.levels[i] - levels[i]).abs() > 0.001) return true;
    }
    return false;
  }
}
