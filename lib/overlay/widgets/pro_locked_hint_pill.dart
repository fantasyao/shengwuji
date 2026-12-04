import 'package:flutter/material.dart';
import '../overlay_constants.dart';

class ProLockedHintPill extends StatelessWidget {
  final bool dockLeft;

  const ProLockedHintPill({super.key, required this.dockLeft});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: EdgeInsets.only(
          left: dockLeft ? OverlayConstants.voiceMemoEdgeMargin : 0,
          right: dockLeft ? 0 : OverlayConstants.voiceMemoEdgeMargin,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline, size: 14, color: Colors.white),
                SizedBox(width: 6),
                Text(
                  '暂未解锁，无法使用',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.2,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
            SizedBox(height: 2),
            Text(
              '悬浮窗是 Pro 功能，请在声物记设置页解锁',
              style: TextStyle(
                fontSize: 10,
                height: 1.2,
                color: Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
