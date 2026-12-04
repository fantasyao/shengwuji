import 'package:flutter/material.dart';
import '../theme/app_theme_extension.dart';

class ChecklistWidget extends StatelessWidget {
  final String content;

  final Function(int lineIndex) onToggle;

  final TextStyle? textStyle;

  final int? maxItems;

  const ChecklistWidget({
    super.key,
    required this.content,
    required this.onToggle,
    this.textStyle,
    this.maxItems,
  });

  static final RegExp _checklistLineRegex = RegExp(r'^- \[([ xX])] (.+)$');

  static bool isChecklist(String content) {
    final lines = content.split('\n');
    for (final line in lines) {
      if (_checklistLineRegex.hasMatch(line.trim())) {
        return true;
      }
    }
    return false;
  }

  static int itemCount(String content) {
    return content.split('\n').length;
  }

  @override
  Widget build(BuildContext context) {
    final lines = content.split('\n');

    final ext = AppThemeExtension.of(context);

    final rows = <Widget>[];
    for (int i = 0; i < lines.length; i++) {
      final match = _checklistLineRegex.firstMatch(lines[i].trim());
      if (match == null) {
        final line = lines[i];
        rows.add(
          line.isEmpty
              ? const SizedBox(height: 6)
              : Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(
                    line,
                    style:
                        textStyle?.merge(TextStyle(color: ext.textPrimary)) ??
                        TextStyle(
                          fontSize: 15,
                          height: 1.4,
                          color: ext.textPrimary,
                        ),
                  ),
                ),
        );
        continue;
      }
      final checked = match.group(1)!.toLowerCase() == 'x';
      final text = match.group(2)!;
      rows.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onToggle(i),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  checked ? Icons.check_circle : Icons.radio_button_unchecked,
                  size: 20,
                  color: checked ? ext.primary : ext.textHint,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    text,
                    style:
                        textStyle?.merge(
                          TextStyle(
                            color: checked ? ext.textHint : ext.textPrimary,
                            decoration: checked
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ) ??
                        TextStyle(
                          fontSize: 15,
                          height: 1.4,
                          color: checked ? ext.textHint : ext.textPrimary,
                          decoration: checked
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: rows.take(maxItems ?? rows.length).toList(),
    );
  }
}
