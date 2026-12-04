import 'package:flutter/material.dart';
import '../theme/app_theme_extension.dart';

class ItemTransferWidget extends StatelessWidget {
  final String itemName;
  final String location;
  final VoidCallback onTransfer;
  final VoidCallback onDismiss;

  const ItemTransferWidget({
    super.key,
    required this.itemName,
    required this.location,
    required this.onTransfer,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: ext.warningAccent,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          const Text('📦', style: TextStyle(fontSize: 14)),
          const SizedBox(width: 6),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: TextStyle(fontSize: 14, color: ext.warningText),
                children: [
                  TextSpan(
                    text: itemName,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const TextSpan(text: ' → '),
                  TextSpan(text: location),
                ],
              ),
            ),
          ),
          GestureDetector(
            onTap: onDismiss,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Icon(Icons.close, size: 16, color: ext.warningText),
            ),
          ),
          GestureDetector(
            onTap: onTransfer,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: ext.warningText,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                '转存',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
