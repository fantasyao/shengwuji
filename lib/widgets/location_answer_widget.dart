import 'package:flutter/material.dart';
import '../theme/app_theme_extension.dart';

class LocationAnswerWidget extends StatelessWidget {
  final String itemName;

  final List<Map<String, dynamic>> matches;

  final VoidCallback? onViewMore;

  const LocationAnswerWidget({
    super.key,
    required this.itemName,
    required this.matches,
    this.onViewMore,
  });

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);

    if (matches.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: ext.scaffoldBackground,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            const Text('❓', style: TextStyle(fontSize: 14)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '没找到「$itemName」',
                style: TextStyle(fontSize: 14, color: ext.textHint),
              ),
            ),
          ],
        ),
      );
    }

    final firstMatch = matches.first;
    final location = firstMatch['location']?.toString() ?? '';
    final extraCount = matches.length - 1;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: ext.positiveAccent,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(Icons.location_on, size: 16, color: ext.positiveText),
          const SizedBox(width: 4),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: TextStyle(fontSize: 14, color: ext.positiveText),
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
          if (extraCount > 0)
            GestureDetector(
              onTap: onViewMore,
              child: Container(
                margin: const EdgeInsets.only(left: 6),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: ext.positiveText.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '+$extraCount',
                  style: TextStyle(
                    fontSize: 12,
                    color: ext.positiveText,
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
