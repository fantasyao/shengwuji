import 'dart:async';
import '../app_logger.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme_extension.dart';

enum SwipeDismissDirection { left, right }

class SwipeDismissCard extends StatefulWidget {
  final Widget child;
  final VoidCallback onDismissed;
  final IconData icon;
  final Color iconColor;
  final Color circleColor;

  final double dismissThreshold;

  final bool fullWidth;

  final Duration springDuration;
  final Curve springCurve;

  final Duration dismissDuration;
  final Curve dismissCurve;

  final bool showIcon;

  final bool enabled;

  final SwipeDismissDirection dismissDirection;

  final VoidCallback? onSwipeCollapse;

  final double onSwipeCollapseThreshold;

  final Future<bool> Function()? onDismissIntercept;

  const SwipeDismissCard({
    super.key,
    required this.child,
    required this.onDismissed,
    this.icon = Icons.archive,
    this.iconColor = Colors.grey,
    this.circleColor = Colors.grey,
    this.dismissThreshold = 0.50,
    this.fullWidth = true,
    this.springDuration = const Duration(milliseconds: 250),
    this.springCurve = Curves.easeOutCubic,
    this.dismissDuration = const Duration(milliseconds: 250),
    this.dismissCurve = Curves.easeIn,
    this.showIcon = true,
    this.enabled = true,
    this.dismissDirection = SwipeDismissDirection.left,
    this.onSwipeCollapse,
    this.onSwipeCollapseThreshold = 4.0,
    this.onDismissIntercept,
  });

  bool get _dismissesRight => dismissDirection == SwipeDismissDirection.right;

  @override
  State<SwipeDismissCard> createState() => _SwipeDismissCardState();
}

class _SwipeDismissCardState extends State<SwipeDismissCard>
    with SingleTickerProviderStateMixin {
  double _dragOffset = 0;
  bool _isDismissing = false;
  late AnimationController _springController;
  late Animation<double> _springAnimation;

  int _lastTime = 0;
  double _velocityX = 0;
  bool _dismissCompleted = false;

  bool _swipeCollapseArmed = false;

  int _dragSessionId = 0;

  double _dragCardWidth = 0;

  @override
  void initState() {
    super.initState();
    _springController = AnimationController(
      vsync: this,
      duration: widget.springDuration,
    );
    _springController.addListener(_onSpringUpdate);
  }

  @override
  void dispose() {
    _springController.dispose();
    super.dispose();
  }

  void _onSpringUpdate() {
    setState(() {
      _dragOffset = _springAnimation.value;
    });
  }

  double get _effectiveCardWidth {
    if (_dragCardWidth > 0) return _dragCardWidth;
    return MediaQuery.of(context).size.width;
  }

  double get _progress {
    if (!mounted) return 0;
    final threshold = _effectiveCardWidth * widget.dismissThreshold;
    return (_dragOffset.abs() / threshold).clamp(0.0, 1.0);
  }

  Color _lerpIconColor(double progress, Color baseColor, Color dangerColor) {
    if (progress < 0.6) return baseColor;
    final t = ((progress - 0.6) / 0.4).clamp(0.0, 1.0);
    return Color.lerp(baseColor, dangerColor, t)!;
  }

  double _measureCardWidth() {
    if (!mounted) return 0;
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize && box.size.width > 0) {
      return box.size.width;
    }
    return 0;
  }

  void _onHorizontalDragStart(DragStartDetails details) {
    if (_isDismissing) return;
    _dragSessionId++;
    _dismissCompleted = false;
    _swipeCollapseArmed = false;
    _dragCardWidth = _measureCardWidth();
    _springController.stop();
    _lastTime =
        details.sourceTimeStamp?.inMilliseconds ??
        DateTime.now().millisecondsSinceEpoch;
    _velocityX = 0;
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    if (_isDismissing) return;

    final delta = details.delta.dx;
    final now =
        details.sourceTimeStamp?.inMilliseconds ??
        DateTime.now().millisecondsSinceEpoch;

    if (now > _lastTime) {
      _velocityX = delta / (now - _lastTime) * 1000;
    }

    _lastTime = now;

    if (widget.onSwipeCollapse != null) {
      final bool armsForward = widget._dismissesRight
          ? delta < -widget.onSwipeCollapseThreshold
          : delta > widget.onSwipeCollapseThreshold;
      if (armsForward) _swipeCollapseArmed = true;
    }

    final cardWidth = _effectiveCardWidth;
    final maxDrag = widget.fullWidth ? cardWidth * 0.6 : cardWidth + 48;

    setState(() {
      _dragOffset += delta;
      if (widget._dismissesRight) {
        if (_dragOffset < 0) _dragOffset = 0;
        if (_dragOffset > maxDrag) _dragOffset = maxDrag;
      } else {
        if (_dragOffset > 0) _dragOffset = 0;
        if (_dragOffset < -maxDrag) _dragOffset = -maxDrag;
      }
    });
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    if (_isDismissing) return;

    final cardWidth = _effectiveCardWidth;
    final threshold = cardWidth * widget.dismissThreshold;
    final bool flungAway = widget._dismissesRight
        ? _velocityX > 300
        : _velocityX < -300;
    final shouldDismiss = _dragOffset.abs() >= threshold || flungAway;

    log(
      '[SwipeDismissCard] dragEnd: offset=${_dragOffset.toStringAsFixed(1)}, '
      'threshold=${threshold.toStringAsFixed(1)}, '
      'velocity=${_velocityX.toStringAsFixed(1)}, '
      'shouldDismiss=$shouldDismiss',
    );

    if (_swipeCollapseArmed && widget.onSwipeCollapse != null) {
      _swipeCollapseArmed = false;
      widget.onSwipeCollapse!();
    }

    if (!shouldDismiss || widget.onDismissIntercept == null) {
      if (shouldDismiss) {
        _dismiss();
      } else {
        _springBack();
      }
      return;
    }
    unawaited(_resolveDismissIntercept(_dragSessionId));
  }

  Future<void> _resolveDismissIntercept(int session) async {
    bool blocked;
    try {
      blocked = await widget.onDismissIntercept!();
    } catch (e) {
      print('⚠️ [SwipeDismissCard] 划走拦截判定异常（按放行处理）: $e');
      blocked = false;
    }
    if (!mounted || session != _dragSessionId) return;
    log('[SwipeDismissCard] intercept blocked=$blocked');
    if (blocked) {
      _springBack();
    } else {
      _dismiss();
    }
  }

  void _onHorizontalDragCancel() {
    _swipeCollapseArmed = false;
    if (_isDismissing || _dragOffset == 0) return;
    _springBack();
  }

  void _springBack() {
    _springAnimation = Tween<double>(begin: _dragOffset, end: 0).animate(
      CurvedAnimation(parent: _springController, curve: widget.springCurve),
    );
    _springController
      ..duration = widget.springDuration
      ..value = 0
      ..forward();
  }

  void _dismiss() {
    _isDismissing = true;
    final cardWidth = _effectiveCardWidth;

    log('[SwipeDismissCard] dismiss started');

    final double end = widget._dismissesRight
        ? (widget.fullWidth ? cardWidth : cardWidth + 48)
        : (widget.fullWidth ? -cardWidth : -(cardWidth + 48));
    _springAnimation = Tween<double>(begin: _dragOffset, end: end).animate(
      CurvedAnimation(parent: _springController, curve: widget.dismissCurve),
    );
    _springController
      ..duration = widget.dismissDuration
      ..value = 0;

    _springController.forward().then((_) {
      log(
        '[SwipeDismissCard] dismiss animation done → 设置 _dismissCompleted=true → 调用 onDismissed',
      );
      if (mounted) {
        setState(() {
          _dismissCompleted = true;
        });
      }
      widget.onDismissed();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_dismissCompleted) {
      log(
        '[SwipeDismissCard] build: _dismissCompleted=true → SizedBox.shrink()',
      );
      return const SizedBox.shrink();
    }
    final progress = _progress;
    final dangerColor = AppThemeExtension.of(context).dangerAccent;

    return GestureDetector(
      onHorizontalDragStart: widget.enabled ? _onHorizontalDragStart : null,
      onHorizontalDragUpdate: widget.enabled ? _onHorizontalDragUpdate : null,
      onHorizontalDragEnd: widget.enabled ? _onHorizontalDragEnd : null,
      onHorizontalDragCancel: widget.enabled ? _onHorizontalDragCancel : null,
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          if (widget.showIcon && _dragOffset.abs() > 5)
            Positioned(
              right: !widget._dismissesRight
                  ? (widget.fullWidth ? 24 : 4)
                  : null,
              left: widget._dismissesRight ? 4 : null,
              top: 0,
              bottom: 0,
              width: 44,
              child: CustomPaint(
                painter: _CircleProgressPainter(
                  progress: progress,
                  color: widget.circleColor,
                  strokeWidth: 2.5,
                ),
                size: const Size(44, 44),
                child: Center(
                  child: Icon(
                    widget.icon,
                    size: 22,
                    color: _lerpIconColor(
                      progress,
                      widget.iconColor,
                      dangerColor,
                    ),
                  ),
                ),
              ),
            ),
          Transform.translate(
            offset: Offset(_dragOffset, 0),
            child: widget.fullWidth
                ? SizedBox(
                    width: MediaQuery.of(context).size.width,
                    child: widget.child,
                  )
                : widget.child,
          ),
        ],
      ),
    );
  }
}

class _CircleProgressPainter extends CustomPainter {
  final double progress;
  final Color color;
  final double strokeWidth;

  _CircleProgressPainter({
    required this.progress,
    required this.color,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - strokeWidth) / 2;

    final bgPaint = Paint()
      ..color = color.withValues(alpha: 0.15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, bgPaint);

    if (progress > 0) {
      final fgPaint = Paint()
        ..color = color.withValues(alpha: 0.3 + progress * 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;

      final startAngle = -math.pi / 2;
      final sweepAngle = 2 * math.pi * progress;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        sweepAngle,
        false,
        fgPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_CircleProgressPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
