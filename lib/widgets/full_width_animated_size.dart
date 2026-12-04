import 'package:flutter/material.dart';

class FullWidthAnimatedSize extends StatelessWidget {
  final Widget child;
  final Duration duration;
  final Curve curve;

  final Clip clipBehavior;

  const FullWidthAnimatedSize({
    super.key,
    required this.child,
    required this.duration,
    this.curve = Curves.easeInOut,
    this.clipBehavior = Clip.hardEdge,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: AnimatedSize(
        duration: duration,
        curve: curve,
        alignment: Alignment.topLeft,
        clipBehavior: clipBehavior,
        child: child,
      ),
    );
  }
}
