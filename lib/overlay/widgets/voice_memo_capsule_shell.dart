import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../overlay_constants.dart';

class VoiceMemoCapsuleShell extends StatelessWidget {
  final bool dockLeft;

  final VoiceMemoCapsuleStyle capsuleStyle;

  final Widget child;

  const VoiceMemoCapsuleShell({
    super.key,
    required this.dockLeft,
    required this.capsuleStyle,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _VoiceMemoCapsulePainter(
        dockLeft: dockLeft,
        capsuleStyle: capsuleStyle,
      ),
      child: child,
    );
  }
}

Path buildVoiceMemoCapsulePath(Size size, {required bool dockLeft}) {
  final radius = size.height / 2;
  final halfBase = OverlayConstants.voiceMemoTailHalfBase;
  final reach = OverlayConstants.voiceMemoTailReach;
  final centerY = size.height / 2;
  final inset = radius - math.sqrt(radius * radius - halfBase * halfBase);
  final pill = Path()
    ..addRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
    );
  final tail = Path();
  if (dockLeft) {
    tail
      ..moveTo(inset, centerY + halfBase)
      ..lineTo(-reach, centerY)
      ..lineTo(inset, centerY - halfBase)
      ..close();
  } else {
    final baseX = size.width - inset;
    tail
      ..moveTo(baseX, centerY + halfBase)
      ..lineTo(size.width + reach, centerY)
      ..lineTo(baseX, centerY - halfBase)
      ..close();
  }
  return Path.combine(PathOperation.union, pill, tail);
}

class _VoiceMemoCapsulePainter extends CustomPainter {
  final bool dockLeft;

  final VoiceMemoCapsuleStyle capsuleStyle;

  const _VoiceMemoCapsulePainter({
    required this.dockLeft,
    required this.capsuleStyle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final path = buildVoiceMemoCapsulePath(size, dockLeft: dockLeft);
    canvas.save();
    canvas.translate(dockLeft ? 2 : -2, 0);
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.restore();
    canvas.drawPath(
      path,
      Paint()
        ..color = capsuleStyle.backgroundColor
        ..style = PaintingStyle.fill,
    );
    final borderColor = capsuleStyle.borderColor;
    if (borderColor != null) {
      canvas.drawPath(
        path,
        Paint()
          ..color = borderColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = capsuleStyle.borderWidth
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VoiceMemoCapsulePainter oldDelegate) =>
      oldDelegate.dockLeft != dockLeft ||
      oldDelegate.capsuleStyle != capsuleStyle;
}
