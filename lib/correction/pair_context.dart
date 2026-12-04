import '../utils/correction_learner.dart';

class PairContextRecord {
  final String error;

  final String correct;

  final String leftContext;

  final String rightContext;

  final int hitCount;

  const PairContextRecord({
    required this.error,
    required this.correct,
    this.leftContext = '',
    this.rightContext = '',
    this.hitCount = 1,
  });

  @override
  bool operator ==(Object other) =>
      other is PairContextRecord &&
      other.error == error &&
      other.correct == correct &&
      other.leftContext == leftContext &&
      other.rightContext == rightContext;

  @override
  int get hashCode => Object.hash(error, correct, leftContext, rightContext);

  @override
  String toString() => '「$error」@($leftContext|$rightContext)';
}

class PairContextGate {
  PairContextGate._();

  static const int contextChars = 4;

  static const int minSharedChars = 2;

  static const int tableCap = 2000;

  static String keyOf(String error, String correct) =>
      error + String.fromCharCode(1) + correct;

  static String keyOfPair(CorrectionPair p) => keyOf(p.error, p.correct);

  static Map<String, List<PairContextRecord>> groupByPair(
    Iterable<PairContextRecord> records,
  ) {
    final map = <String, List<PairContextRecord>>{};
    for (final r in records) {
      map.putIfAbsent(keyOf(r.error, r.correct), () => []).add(r);
    }
    return map;
  }

  static List<PairContextRecord> extract(
    String original,
    List<CorrectionPair> pairs,
  ) {
    if (original.isEmpty || pairs.isEmpty) return const [];
    final records = <PairContextRecord>[];
    final seen = <PairContextRecord>{};
    for (final p in pairs) {
      if (p.error.isEmpty) continue;
      int idx = original.indexOf(p.error);
      while (idx >= 0) {
        final left = _window(original, idx, left: true);
        final right = _window(original, idx + p.error.length, left: false);
        if (left.length >= minSharedChars || right.length >= minSharedChars) {
          final rec = PairContextRecord(
            error: p.error,
            correct: p.correct,
            leftContext: left,
            rightContext: right,
          );
          if (seen.add(rec)) records.add(rec);
        }
        idx = original.indexOf(p.error, idx + p.error.length);
      }
    }
    return records;
  }

  static bool shouldPrompt(
    String text,
    CorrectionPair pair,
    List<PairContextRecord> contexts,
  ) {
    if (pair.error.isEmpty) return false;
    final usable = contexts
        .where(
          (r) =>
              r.leftContext.length >= minSharedChars ||
              r.rightContext.length >= minSharedChars,
        )
        .toList();
    if (usable.isEmpty) return true;
    int idx = text.indexOf(pair.error);
    while (idx >= 0) {
      final left = _window(text, idx, left: true);
      final right = _window(text, idx + pair.error.length, left: false);
      for (final r in usable) {
        if (_commonSuffixLen(r.leftContext, left) >= minSharedChars ||
            _commonPrefixLen(r.rightContext, right) >= minSharedChars) {
          return true;
        }
      }
      idx = text.indexOf(pair.error, idx + pair.error.length);
    }
    return false;
  }

  static String _window(String text, int boundary, {required bool left}) {
    final clamped = boundary.clamp(0, text.length);
    final String raw;
    if (left) {
      final start = (clamped - contextChars * 2).clamp(0, text.length);
      raw = text.substring(start, clamped);
    } else {
      final end = (clamped + contextChars * 2).clamp(0, text.length);
      raw = text.substring(clamped, end);
    }
    final normalized = _normalize(raw);
    if (normalized.length <= contextChars) return normalized;
    return left
        ? normalized.substring(normalized.length - contextChars)
        : normalized.substring(0, contextChars);
  }

  static String _normalize(String s) {
    final buf = StringBuffer();
    for (final cu in s.codeUnits) {
      final isCJK =
          (cu >= 0x4E00 && cu <= 0x9FFF) || (cu >= 0x3400 && cu <= 0x4DBF);
      final isDigit = cu >= 0x30 && cu <= 0x39;
      final isUpper = cu >= 0x41 && cu <= 0x5A;
      final isLower = cu >= 0x61 && cu <= 0x7A;
      if (isCJK || isDigit || isLower) {
        buf.writeCharCode(cu);
      } else if (isUpper) {
        buf.writeCharCode(cu + 0x20);
      }
    }
    return buf.toString();
  }

  static int _commonSuffixLen(String a, String b) {
    var n = 0;
    while (n < a.length &&
        n < b.length &&
        a.codeUnitAt(a.length - 1 - n) == b.codeUnitAt(b.length - 1 - n)) {
      n++;
    }
    return n;
  }

  static int _commonPrefixLen(String a, String b) {
    var n = 0;
    while (n < a.length && n < b.length && a.codeUnitAt(n) == b.codeUnitAt(n)) {
      n++;
    }
    return n;
  }
}
