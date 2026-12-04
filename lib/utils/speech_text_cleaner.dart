library;

final RegExp _richTag = RegExp(r'<\|[^|>]*\|>');

final RegExp _foreignScript = RegExp(
  r'[\u0400-\u04FF\u0590-\u06FF\u0900-\u0DFF\u0E00-\u0E7F\u1000-\u109F\u1780-\u17FF\u3040-\u30FF\uAC00-\uD7AF]',
);

const String _strongMark = '！？!?';
const String _fullStopMark = '。';
const String _semiMark = '；;：:';
const String _weakMark = '，、,';
const String _numericMark = '.．,，:：';

bool _isNoSpeech(String text) => text.toLowerCase().contains('<|nospeech|>');

bool _isWhitespace(String c) =>
    c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\u3000';

bool _isDigit(String c) {
  final u = c.codeUnitAt(0);
  return u >= 0x30 && u <= 0x39;
}

bool _isAsciiLetter(String c) {
  final u = c.codeUnitAt(0);
  return (u >= 0x41 && u <= 0x5A) || (u >= 0x61 && u <= 0x7A);
}

bool _isCjk(String c) {
  final u = c.codeUnitAt(0);
  return (u >= 0x3040 && u <= 0x30FF) ||
      (u >= 0x3400 && u <= 0x4DBF) ||
      (u >= 0x4E00 && u <= 0x9FFF) ||
      (u >= 0xF900 && u <= 0xFAFF);
}

bool _isMark(String c) =>
    _strongMark.contains(c) ||
    c == _fullStopMark ||
    _semiMark.contains(c) ||
    _weakMark.contains(c);

int _markRank(String c) {
  if (_strongMark.contains(c)) return 4;
  if (c == _fullStopMark) return 3;
  if (_semiMark.contains(c)) return 2;
  return 1;
}

bool _isAsciiMark(String c) => ',.;:!?'.contains(c);

bool _isNumericMark(String text, int i) {
  final c = text[i];
  if (!_numericMark.contains(c)) return false;
  if (i == 0 || i + 1 >= text.length) return false;
  return _isDigit(text[i - 1]) && _isDigit(text[i + 1]);
}

bool _isSpokenRune(int r) {
  if ((r >= 0x30 && r <= 0x39) ||
      (r >= 0x41 && r <= 0x5A) ||
      (r >= 0x61 && r <= 0x7A)) {
    return true;
  }
  if (r >= 0x00C0 && r <= 0x024F) return true;
  if (r >= 0x3040 && r <= 0x30FF) return true;
  if (r >= 0x3400 && r <= 0x4DBF) return true;
  if (r >= 0x4E00 && r <= 0x9FFF) return true;
  if (r >= 0xF900 && r <= 0xFAFF) return true;
  return false;
}

int _spokenUnitCount(String text) {
  var n = 0;
  for (final r in text.runes) {
    if (_isSpokenRune(r)) n++;
  }
  return n;
}

String cleanSpeechText(String raw) {
  if (raw.isEmpty) return '';
  if (_isNoSpeech(raw)) return '';
  var text = raw.replaceAll(_richTag, '');
  text = _joinCjkTokenSpaces(text);
  text = _collapsePunctuation(text);
  return text.trim();
}

String joinSpeechSegments(Iterable<String> segments) {
  final out = StringBuffer();
  String? last;
  for (final raw in segments) {
    var next = cleanSpeechText(raw);
    if (next.isEmpty) continue;
    final prevLast = last;
    if (prevLast != null) {
      while (next.isNotEmpty && _isMark(prevLast) && _isMark(next[0])) {
        next = next.substring(1);
      }
      if (next.isEmpty) continue;
      final first = next[0];
      final wordLike = _isAsciiLetter(first) || _isDigit(first);
      if (wordLike &&
          ((_isAsciiLetter(prevLast) || _isDigit(prevLast)) ||
              _isAsciiMark(prevLast))) {
        out.write(' ');
      }
    }
    out.write(next);
    last = next[next.length - 1];
  }
  return out.toString();
}

bool onlineResultDegraded(String localText, String onlineText) {
  final local = cleanSpeechText(localText);
  final online = cleanSpeechText(onlineText);
  if (online.isEmpty) return local.isNotEmpty;
  if (_foreignScript.hasMatch(online) && !_foreignScript.hasMatch(local)) {
    return true;
  }
  final localUnits = _spokenUnitCount(local);
  final onlineUnits = _spokenUnitCount(online);
  return localUnits >= 4 && onlineUnits * 2 < localUnits;
}

String _joinCjkTokenSpaces(String text) {
  final out = StringBuffer();
  String? lastOut;
  var i = 0;
  while (i < text.length) {
    final c = text[i];
    if (!_isWhitespace(c)) {
      out.write(c);
      lastOut = c;
      i++;
      continue;
    }
    var j = i + 1;
    while (j < text.length && _isWhitespace(text[j])) {
      j++;
    }
    final blanks = text.substring(i, j);
    final hasNewline = blanks.contains('\n') || blanks.contains('\r');
    final right = j < text.length ? text[j] : null;
    final drop =
        !hasNewline &&
        lastOut != null &&
        right != null &&
        ((_isCjk(lastOut) && (_isCjk(right) || _isDigit(right))) ||
            (_isDigit(lastOut) && _isCjk(right)));
    if (!drop) {
      out.write(hasNewline ? '\n' : ' ');
      lastOut = hasNewline ? '\n' : ' ';
    }
    i = j;
  }
  return out.toString();
}

String _collapsePunctuation(String text) {
  final out = StringBuffer();
  var i = 0;
  while (i < text.length) {
    final c = text[i];
    if (!_isMark(c) || _isNumericMark(text, i)) {
      out.write(c);
      i++;
      continue;
    }
    var best = c;
    var j = i + 1;
    while (j < text.length && _isMark(text[j]) && !_isNumericMark(text, j)) {
      if (_markRank(text[j]) > _markRank(best)) best = text[j];
      j++;
    }
    out.write(best);
    i = j;
  }
  return out.toString();
}
