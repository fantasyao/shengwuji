library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme_extension.dart';

BoxDecoration neuRaisedDecoration(
  BuildContext context, {
  double radius = 18,
  double offset = 4,
  double blur = 8,
}) {
  final ext = AppThemeExtension.of(context);
  return BoxDecoration(
    color: ext.cardBackground,
    borderRadius: BorderRadius.circular(radius),
    boxShadow: [
      BoxShadow(
        color: ext.neuShadowDark,
        offset: Offset(offset, offset),
        blurRadius: blur,
      ),
      BoxShadow(
        color: ext.neuShadowLight,
        offset: Offset(-offset, -offset),
        blurRadius: blur,
      ),
    ],
  );
}

class NeuInset extends StatelessWidget {
  final Widget child;

  final double radius;

  final EdgeInsetsGeometry? padding;

  const NeuInset({
    super.key,
    required this.child,
    this.radius = 18,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        color: ext.cardBackground,
      ),
      child: CustomPaint(
        painter: _InsetShadowPainter(
          radius: radius,
          dark: ext.neuShadowDark.withValues(alpha: 0.9),
          light: ext.neuShadowLight.withValues(alpha: 0.9),
        ),
        child: padding == null
            ? child
            : Padding(padding: padding!, child: child),
      ),
    );
  }
}

class NeuVoiceFab extends StatelessWidget {
  final double size;

  final Widget child;

  final bool insetRing;

  const NeuVoiceFab({
    super.key,
    required this.size,
    required this.child,
    this.insetRing = false,
  });

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: ext.cardBackground,
        boxShadow: [
          BoxShadow(
            color: ext.neuShadowDark,
            offset: const Offset(4, 4),
            blurRadius: 8,
          ),
          BoxShadow(
            color: ext.neuShadowLight,
            offset: const Offset(-4, -4),
            blurRadius: 8,
          ),
        ],
      ),
      child: Center(
        child: insetRing
            ? SizedBox(
                width: size * 0.68,
                height: size * 0.68,
                child: NeuInset(
                  radius: size * 0.34,
                  child: Center(child: child),
                ),
              )
            : child,
      ),
    );
  }
}

class NeuSwitchTile extends StatelessWidget {
  final Widget title;

  final Widget? subtitle;

  final bool value;

  final ValueChanged<bool>? onChanged;

  const NeuSwitchTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          NeuSwitch(value: value, onChanged: onChanged),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title,
                if (subtitle != null) ...[const SizedBox(height: 2), subtitle!],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class NeuChoiceChip extends StatelessWidget {
  final Widget? avatar;

  final Widget label;

  final bool selected;

  final ValueChanged<bool>? onSelected;

  const NeuChoiceChip({
    super.key,
    this.avatar,
    required this.label,
    required this.selected,
    this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    final enabled = onSelected != null;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (avatar != null) ...[
            IconTheme.merge(
              data: IconThemeData(
                color: selected ? ext.primaryDark : ext.primary,
                size: 16,
              ),
              child: avatar!,
            ),
            const SizedBox(width: 6),
          ],
          DefaultTextStyle.merge(
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? ext.primaryDark : ext.textPrimary,
            ),
            child: label,
          ),
        ],
      ),
    );
    return GestureDetector(
      onTap: enabled ? () => onSelected!(!selected) : null,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.45,
        child: selected
            ? NeuInset(radius: 999, child: content)
            : Container(
                decoration: neuRaisedDecoration(context, radius: 999),
                child: content,
              ),
      ),
    );
  }
}

class NeuPressable extends StatefulWidget {
  final Widget child;

  final VoidCallback? onTap;

  final double radius;

  final EdgeInsetsGeometry? padding;

  const NeuPressable({
    super.key,
    required this.child,
    this.onTap,
    this.radius = 18,
    this.padding,
  });

  @override
  State<NeuPressable> createState() => _NeuPressableState();
}

class _NeuPressableState extends State<NeuPressable> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: Container(
        decoration: BoxDecoration(
          color: ext.cardBackground,
          borderRadius: BorderRadius.circular(widget.radius),
          boxShadow: _pressed
              ? const []
              : [
                  BoxShadow(
                    color: ext.neuShadowDark,
                    offset: const Offset(4, 4),
                    blurRadius: 8,
                  ),
                  BoxShadow(
                    color: ext.neuShadowLight,
                    offset: const Offset(-4, -4),
                    blurRadius: 8,
                  ),
                ],
        ),
        child: CustomPaint(
          painter: !_pressed
              ? null
              : _InsetShadowPainter(
                  radius: widget.radius,
                  dark: ext.neuShadowDark.withValues(alpha: 0.9),
                  light: ext.neuShadowLight.withValues(alpha: 0.9),
                ),
          child: widget.padding == null
              ? widget.child
              : Padding(padding: widget.padding!, child: widget.child),
        ),
      ),
    );
  }
}

class NeuCard extends StatelessWidget {
  final Widget child;

  final double radius;

  final EdgeInsetsGeometry? padding;

  const NeuCard({
    super.key,
    required this.child,
    this.radius = 18,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: neuRaisedDecoration(context, radius: radius),
      padding: padding,
      child: child,
    );
  }
}

class _InsetShadowPainter extends CustomPainter {
  _InsetShadowPainter({
    required this.radius,
    required this.dark,
    required this.light,
  });

  final double radius;

  final Color dark;

  final Color light;

  @override
  void paint(Canvas canvas, Size size) {
    final base = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    canvas.clipRRect(base);
    final w = size.width;
    final h = size.height;
    final r = radius.clamp(0.0, math.min(w, h) / 2);
    const band = 8.0;
    if (r <= band) {
      final rect = Offset.zero & size;
      _axisBand(
        canvas,
        rect,
        dark,
        light,
        vertical: true,
        extent: h,
        band: band,
      );
      _axisBand(
        canvas,
        rect,
        dark,
        light,
        vertical: false,
        extent: w,
        band: band,
      );
      return;
    }
    final vRect = Rect.fromLTWH(r, 0, w - 2 * r, h);
    canvas.save();
    canvas.clipRect(vRect);
    canvas.drawRect(
      vRect,
      Paint()
        ..shader = _axisGradient(
          dark,
          light,
          vertical: true,
          extent: h,
          band: band,
        ).createShader(vRect),
    );
    canvas.restore();
    final hRect = Rect.fromLTWH(0, r, w, h - 2 * r);
    canvas.save();
    canvas.clipRect(hRect);
    canvas.drawRect(
      hRect,
      Paint()
        ..shader = _axisGradient(
          dark,
          light,
          vertical: false,
          extent: w,
          band: band,
        ).createShader(hRect),
    );
    canvas.restore();
    _cornerBand(
      canvas,
      Offset(r, r),
      r,
      band,
      startAngle: -math.pi / 2,
      sweepAngle: -math.pi / 2,
      startColor: dark,
      endColor: dark,
    );
    _cornerBand(
      canvas,
      Offset(w - r, r),
      r,
      band,
      startAngle: -math.pi / 2,
      sweepAngle: math.pi / 2,
      startColor: dark,
      endColor: light,
    );
    _cornerBand(
      canvas,
      Offset(w - r, h - r),
      r,
      band,
      startAngle: 0,
      sweepAngle: math.pi / 2,
      startColor: light,
      endColor: light,
    );
    _cornerBand(
      canvas,
      Offset(r, h - r),
      r,
      band,
      startAngle: math.pi / 2,
      sweepAngle: math.pi / 2,
      startColor: light,
      endColor: dark,
    );
  }

  LinearGradient _axisGradient(
    Color dark,
    Color light, {
    required bool vertical,
    required double extent,
    required double band,
  }) {
    final b = (band / extent).clamp(0.0, 0.45);
    final transparentDark = dark.withValues(alpha: 0);
    final transparentLight = light.withValues(alpha: 0);
    return LinearGradient(
      begin: vertical ? Alignment.topCenter : Alignment.centerLeft,
      end: vertical ? Alignment.bottomCenter : Alignment.centerRight,
      colors: [
        dark,
        dark.withValues(alpha: dark.a * 0.45),
        transparentDark,
        transparentLight,
        light.withValues(alpha: light.a * 0.45),
        light,
      ],
      stops: [0.0, b * 0.4, b, 1 - b, 1 - b * 0.4, 1.0],
    );
  }

  void _axisBand(
    Canvas canvas,
    Rect rect,
    Color dark,
    Color light, {
    required bool vertical,
    required double extent,
    required double band,
  }) {
    canvas.drawRect(
      rect,
      Paint()
        ..shader = _axisGradient(
          dark,
          light,
          vertical: vertical,
          extent: extent,
          band: band,
        ).createShader(rect),
    );
  }

  void _cornerBand(
    Canvas canvas,
    Offset center,
    double r,
    double band, {
    required double startAngle,
    required double sweepAngle,
    required Color startColor,
    required Color endColor,
  }) {
    const slices = 12;
    final inner = (r - band) / r;
    final square = Rect.fromCircle(center: center, radius: r);
    for (var i = 0; i < slices; i++) {
      final color = Color.lerp(startColor, endColor, (i + 0.5) / slices)!;
      final wedge = Path()
        ..moveTo(center.dx, center.dy)
        ..arcTo(
          square,
          startAngle + sweepAngle * (i / slices),
          sweepAngle / slices,
          false,
        )
        ..close();
      canvas.save();
      canvas.clipPath(wedge);
      canvas.drawRect(
        square,
        Paint()
          ..shader = RadialGradient(
            center: Alignment.center,
            radius: 0.5,
            colors: [
              color.withValues(alpha: 0),
              color.withValues(alpha: color.a * 0.45),
              color,
            ],
            stops: [inner, inner + (1 - inner) * 0.4, 1.0],
          ).createShader(square),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_InsetShadowPainter oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.dark != dark ||
      oldDelegate.light != light;
}

class NeuSwitch extends StatelessWidget {
  final bool value;

  final ValueChanged<bool>? onChanged;

  const NeuSwitch({super.key, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    final bg = ext.cardBackground;
    final enabled = onChanged != null;
    final shadowDark = value
        ? const Color(0x73003C34)
        : ext.neuShadowDark.withValues(alpha: 0.9);
    final shadowLight = value
        ? const Color(0x59FFFFFF)
        : ext.neuShadowLight.withValues(alpha: 0.9);
    return GestureDetector(
      onTap: enabled ? () => onChanged!(!value) : null,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.45,
        child: SizedBox(
          width: 46,
          height: 26,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              color: value
                  ? null
                  : Color.alphaBlend(
                      ext.neuShadowDark.withValues(alpha: 0.18),
                      bg,
                    ),
              gradient: value
                  ? const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF00A896), Color(0xFF00806F)],
                    )
                  : null,
            ),
            child: CustomPaint(
              painter: _InsetShadowPainter(
                radius: 13,
                dark: shadowDark,
                light: shadowLight,
              ),
              child: AnimatedAlign(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 22,
                  height: 22,
                  margin: const EdgeInsets.all(2),
                  key: const Key('neu_switch_thumb'),
                  decoration: BoxDecoration(
                    color: bg,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0x47000000),
                        offset: const Offset(2, 2),
                        blurRadius: 2.5,
                      ),
                      BoxShadow(
                        color: ext.neuShadowLight,
                        offset: const Offset(-1, -1),
                        blurRadius: 1.5,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
