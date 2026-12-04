import 'package:flutter/material.dart';
import '../overlay_constants.dart';

class UndoDeletePill extends StatelessWidget {
  final VoidCallback onUndo;

  final int fontSizeStep;

  final bool dockLeft;

  const UndoDeletePill({
    super.key,
    required this.onUndo,
    required this.fontSizeStep,
    required this.dockLeft,
  });

  double _fs(double base) => OverlayConstants.fontScaled(base, fontSizeStep);

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: dockLeft ? Alignment.centerLeft : Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.only(left: 14, right: 14, top: 6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.delete_outline, size: _fs(14), color: Colors.white),
              const SizedBox(width: 6),
              Text(
                '已删除',
                style: TextStyle(
                  fontSize: _fs(12),
                  height: 1.2,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onUndo,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Text(
                    '撤销',
                    style: TextStyle(
                      fontSize: _fs(12),
                      height: 1.2,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      decoration: TextDecoration.underline,
                      decorationColor: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
