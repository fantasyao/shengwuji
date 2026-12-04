import 'package:flutter/services.dart' show TextEditingValue, TextSelection;

final RegExp checklistLineRegex = RegExp(r'^- \[([ xX])] (.*)$');

const String checklistPrefixUnchecked = '- [ ] ';
const String checklistPrefixChecked = '- [x] ';

bool hasChecklistLine(String content) {
  for (final line in content.split('\n')) {
    if (checklistLineRegex.hasMatch(line)) return true;
  }
  return false;
}

int uncheckedChecklistCount(String content) {
  var count = 0;
  for (final line in content.split('\n')) {
    final match = checklistLineRegex.firstMatch(line);
    if (match != null && match.group(1)!.toLowerCase() != 'x') count++;
  }
  return count;
}

(String, int) insertChecklistAtCursor(String text, int cursor) {
  final c = cursor.clamp(0, text.length);
  final lineStart = c == 0 ? 0 : text.lastIndexOf('\n', c - 1) + 1;
  var lineEnd = text.indexOf('\n', lineStart);
  if (lineEnd < 0) lineEnd = text.length;
  final line = text.substring(lineStart, lineEnd);
  if (line.startsWith(checklistPrefixUnchecked) ||
      line.startsWith(checklistPrefixChecked)) {
    return (text, c);
  }
  final newText = text.replaceRange(
    lineStart,
    lineStart,
    checklistPrefixUnchecked,
  );
  return (newText, c + checklistPrefixUnchecked.length);
}

(String, int)? handleEnterInChecklist(String oldText, int enterIndex) {
  if (enterIndex < 0 || enterIndex > oldText.length) return null;
  final lineStart = oldText.lastIndexOf('\n', enterIndex - 1) + 1;
  final prevLine = oldText.substring(lineStart, enterIndex);
  final match = checklistLineRegex.firstMatch(prevLine);
  if (match == null) return null;
  final itemText = match.group(2) ?? '';
  if (itemText.trim().isEmpty) {
    final newText = oldText.replaceRange(lineStart, enterIndex, '');
    return (newText, lineStart);
  }
  final newText = oldText.replaceRange(
    enterIndex,
    enterIndex,
    '\n$checklistPrefixUnchecked',
  );
  return (newText, enterIndex + 1 + checklistPrefixUnchecked.length);
}

String toggleChecklistLine(String content, int rawLineIndex) {
  final lines = content.split('\n');
  if (rawLineIndex < 0 || rawLineIndex >= lines.length) return content;
  final line = lines[rawLineIndex];
  if (line.startsWith(checklistPrefixUnchecked)) {
    lines[rawLineIndex] =
        checklistPrefixChecked +
        line.substring(checklistPrefixUnchecked.length);
  } else if (line.startsWith(checklistPrefixChecked)) {
    lines[rawLineIndex] =
        checklistPrefixUnchecked +
        line.substring(checklistPrefixChecked.length);
  }
  return lines.join('\n');
}

String removeEmptyChecklistLines(String content) {
  final emptyItem = RegExp(r'^- \[[xX ]]\s*$');
  return content
      .split('\n')
      .where((line) => !emptyItem.hasMatch(line.trim()))
      .join('\n');
}

TextEditingValue? checklistAdjustedValue(String oldText, String newText) {
  if (oldText == newText) return null;
  var prefix = 0;
  while (prefix < oldText.length &&
      prefix < newText.length &&
      oldText[prefix] == newText[prefix]) {
    prefix++;
  }
  var sufOld = oldText.length;
  var sufNew = newText.length;
  while (sufOld > prefix &&
      sufNew > prefix &&
      oldText[sufOld - 1] == newText[sufNew - 1]) {
    sufOld--;
    sufNew--;
  }
  if (sufOld != prefix || newText.substring(prefix, sufNew) != '\n') {
    return null;
  }
  final result = handleEnterInChecklist(oldText, prefix);
  if (result == null) return null;
  final (adjustedText, adjustedCursor) = result;
  return TextEditingValue(
    text: adjustedText,
    selection: TextSelection.collapsed(offset: adjustedCursor),
  );
}
