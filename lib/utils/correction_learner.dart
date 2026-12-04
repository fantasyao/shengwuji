import 'dart:math';
import 'dart:typed_data';

class CorrectionPair {
  final String error;

  final String correct;

  final int hitCount;

  final String? createdAt;
  final String? lastUsedAt;

  const CorrectionPair({
    required this.error,
    required this.correct,
    this.hitCount = 1,
    this.createdAt,
    this.lastUsedAt,
  });

  @override
  bool operator ==(Object other) =>
      other is CorrectionPair &&
      other.error == error &&
      other.correct == correct;

  @override
  int get hashCode => Object.hash(error, correct);

  @override
  String toString() => '「$error」→「${correct.isEmpty ? '(删除)' : correct}」';
}

class CorrectionLearner {
  static const int _minErrorLength = 2;

  static const int _maxFragmentLength = 30;

  static const int _maxKeyLength = 8;

  static const int _maxDiffRegionLength = 500;

  static const double _minCommonRatio = 0.25;

  static const int _contextKeepCount = 2;

  static List<String> Function(String)? wordSegmenter;

  static ({List<CorrectionPair> primary, List<CorrectionPair> shortCore})
  extractAll(String original, String edited) {
    final primary = extract(original, edited);
    final seg = wordSegmenter;
    if (seg == null) return (primary: primary, shortCore: const []);
    List<CorrectionPair> shortCore;
    try {
      CorrectionLearner.wordSegmenter = null;
      shortCore = extract(original, edited);
    } finally {
      CorrectionLearner.wordSegmenter = seg;
    }
    final pset = {...primary};
    return (
      primary: primary,
      shortCore: shortCore.where((p) => !pset.contains(p)).toList(),
    );
  }

  static List<CorrectionPair> dedupeSubsumed(Iterable<CorrectionPair> pairs) {
    final list = pairs.toList();
    return list.where((p) {
      return !list.any(
        (q) =>
            q.error.length > p.error.length &&
            q.error.contains(p.error) &&
            q.correct.contains(p.correct),
      );
    }).toList();
  }

  static List<CorrectionPair> extract(String original, String edited) {
    if (original.isEmpty || edited.isEmpty || original == edited) {
      return const [];
    }

    final minLen = min(original.length, edited.length);
    int start = 0;
    while (start < minLen &&
        original.codeUnitAt(start) == edited.codeUnitAt(start)) {
      start++;
    }
    int endA = original.length;
    int endB = edited.length;
    while (endA > start &&
        endB > start &&
        original.codeUnitAt(endA - 1) == edited.codeUnitAt(endB - 1)) {
      endA--;
      endB--;
    }
    final midA = original.substring(start, endA);
    final midB = edited.substring(start, endB);

    if (midA.isEmpty) return const [];

    if (midB.isEmpty) {
      final pair = _pairFromFragments(midA, '');
      return pair == null ? const [] : [pair];
    }

    if (midA.length > _maxDiffRegionLength ||
        midB.length > _maxDiffRegionLength) {
      return const [];
    }

    final ops = _align(midA, midB);
    final extOps = <_Op>[];
    int headKeeps = 0;
    for (int k = max(0, start - _contextKeepCount); k < start; k++) {
      extOps.add(_Op(_OpType.keep, original[k], edited[k]));
      headKeeps++;
    }
    extOps.addAll(ops);
    for (
      int k = endA;
      k < min(original.length, endA + _contextKeepCount);
      k++
    ) {
      extOps.add(_Op(_OpType.keep, original[k], edited[k]));
    }

    final keeps = ops.where((op) => op.type == _OpType.keep).length;
    final totalCommon = keeps + start + (original.length - endA);
    if (totalCommon / max(original.length, edited.length) < _minCommonRatio) {
      return const [];
    }

    final pairs = <CorrectionPair>[];
    final seen = <CorrectionPair>{};
    final bodyEnd = headKeeps + ops.length;
    int offsetA = start;
    int offsetB = start;
    List<(int, int)>? segWords;
    int i = headKeeps;
    while (i < bodyEnd) {
      if (extOps[i].type == _OpType.keep) {
        i++;
        offsetA++;
        offsetB++;
        continue;
      }
      final aStart = offsetA;
      final bStart = offsetB;
      int j = i;
      while (j < bodyEnd && extOps[j].type != _OpType.keep) {
        j++;
        switch (extOps[j - 1].type) {
          case _OpType.delete:
            offsetA++;
          case _OpType.insert:
            offsetB++;
          default:
            offsetA++;
            offsetB++;
        }
      }
      final aEnd = offsetA;
      final bEnd = offsetB;
      var runA = original.substring(aStart, aEnd);
      var runB = edited.substring(bStart, bEnd);
      if (runA.isEmpty || (runB.isEmpty && !_isMeaningfulDeletion(runA))) {
        i = j;
        continue;
      }
      if (runB.isNotEmpty && wordSegmenter != null) {
        segWords ??= _segmentWords(original);
        final pair = _wordCompletePair(
          original,
          edited,
          segWords,
          aStart: aStart,
          aEnd: aEnd,
          bStart: bStart,
          bEnd: bEnd,
          i: i,
          j: j,
          extOps: extOps,
        );
        if (pair != null) {
          runA = pair.$1;
          runB = pair.$2;
        }
      }
      if (runA.length < _minErrorLength) {
        final isDeletion = runB.isEmpty;
        int lo2 = i;
        int hi2 = j;
        while (runA.length < _minErrorLength) {
          var grew = false;
          if (hi2 < extOps.length && extOps[hi2].type == _OpType.keep) {
            runA += extOps[hi2].a!;
            runB += extOps[hi2].b!;
            hi2++;
            grew = true;
          }
          if (isDeletion && runA.length >= _minErrorLength) break;
          if (lo2 > 0 && extOps[lo2 - 1].type == _OpType.keep) {
            lo2--;
            runA = '${extOps[lo2].a!}$runA';
            runB = '${extOps[lo2].b!}$runB';
            grew = true;
          }
          if (!grew) break;
        }
      }
      final pair = _pairFromFragments(runA, runB);
      if (pair != null && seen.add(pair)) {
        pairs.add(pair);
      }
      i = j;
    }
    return pairs;
  }

  static List<(int, int)> _segmentWords(String original) {
    try {
      final tokens = wordSegmenter!(original);
      if (tokens.join() != original) return const [];
      final words = <(int, int)>[];
      var off = 0;
      for (final t in tokens) {
        if (t.isNotEmpty && _isMeaningfulDeletion(t)) {
          words.add((off, off + t.length));
        }
        off += t.length;
      }
      return words;
    } catch (_) {
      return const [];
    }
  }

  static (String, String)? _wordCompletePair(
    String original,
    String edited,
    List<(int, int)> words, {
    required int aStart,
    required int aEnd,
    required int bStart,
    required int bEnd,
    required int i,
    required int j,
    required List<_Op> extOps,
  }) {
    if (words.isEmpty) return null;
    var sA = aStart;
    var eA = aEnd;
    for (final (ws, we) in words) {
      if (ws < aEnd && we > aStart) {
        sA = min(sA, ws);
        eA = max(eA, we);
      }
    }
    var leftKeep = 0;
    while (i - 1 - leftKeep >= 0 &&
        extOps[i - 1 - leftKeep].type == _OpType.keep) {
      leftKeep++;
    }
    var rightKeep = 0;
    while (j + rightKeep < extOps.length &&
        extOps[j + rightKeep].type == _OpType.keep) {
      rightKeep++;
    }
    final growL = min(aStart - sA, leftKeep);
    final growR = min(eA - aEnd, rightKeep);
    sA = aStart - growL;
    eA = aEnd + growR;
    var wordA = original.substring(sA, eA);
    var wordB = edited.substring(bStart - growL, bEnd + growR);
    if (wordB.length == 2 && wordB.codeUnitAt(0) == wordB.codeUnitAt(1)) {
      final right = _adjacentWord(words, eA, forward: true);
      final rightLen = right == null ? 0 : right.$2 - right.$1;
      if (right != null &&
          rightLen <= rightKeep - growR &&
          eA + rightLen - aStart <= _maxKeyLength) {
        wordA = original.substring(sA, eA + rightLen);
        wordB = edited.substring(bStart - growL, bEnd + growR + rightLen);
      } else {
        final left = _adjacentWord(words, sA, forward: false);
        final leftLen = left == null ? 0 : left.$2 - left.$1;
        if (left != null &&
            leftLen <= leftKeep - growL &&
            eA - left.$1 <= _maxKeyLength) {
          wordA = original.substring(left.$1, eA);
          wordB = edited.substring(bStart - growL - leftLen, bEnd + growR);
        }
      }
    }
    return (wordA, wordB);
  }

  static (int, int)? _adjacentWord(
    List<(int, int)> words,
    int boundary, {
    required bool forward,
  }) {
    for (final w in words) {
      if (forward ? w.$1 == boundary : w.$2 == boundary) return w;
    }
    return null;
  }

  static String applyCorrections(String text, Iterable<CorrectionPair> pairs) {
    final sorted = pairs.where((p) => p.error.isNotEmpty).toList()
      ..sort((x, y) => y.error.length.compareTo(x.error.length));
    var result = text;
    for (final p in sorted) {
      result = result.replaceAll(p.error, p.correct);
    }
    return result;
  }

  static String encodeCorrections(Iterable<CorrectionPair> pairs) {
    final buf = StringBuffer('# 声物记 错误-修正学习表（每行: 错误 = 修正）\n');
    for (final p in pairs) {
      if (p.error.isEmpty || p.error == p.correct) continue;
      buf.writeln('${p.error} = ${p.correct}');
    }
    return buf.toString();
  }

  static List<CorrectionPair> parseCorrections(String content) {
    final pairs = <CorrectionPair>[];
    final seen = <CorrectionPair>{};
    final pattern = RegExp(r'^\s*(.+?)\s*=\s*(.*)$');
    for (var line in content.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      final m = pattern.firstMatch(line);
      if (m == null) continue;
      final error = m.group(1)!.trim();
      final correct = m.group(2)!.trim();
      if (error.isEmpty || error == correct) continue;
      final pair = CorrectionPair(error: error, correct: correct);
      if (seen.add(pair)) {
        pairs.add(pair);
      }
    }
    return pairs;
  }

  static CorrectionPair? _pairFromFragments(String error, String correct) {
    if (error.isEmpty || error == correct) return null;
    if (error.length > _maxFragmentLength) return null;
    if (correct.length > _maxFragmentLength) return null;
    if (correct.isEmpty && !_isMeaningfulDeletion(error)) return null;
    return CorrectionPair(error: error, correct: correct);
  }

  static bool _isMeaningfulDeletion(String s) {
    for (final cu in s.codeUnits) {
      final isCJK =
          (cu >= 0x4E00 && cu <= 0x9FFF) || (cu >= 0x3400 && cu <= 0x4DBF);
      final isAlnum =
          (cu >= 0x30 && cu <= 0x39) ||
          (cu >= 0x41 && cu <= 0x5A) ||
          (cu >= 0x61 && cu <= 0x7A);
      if (isCJK || isAlnum) return true;
    }
    return false;
  }

  static List<_Op> _align(String a, String b) {
    final dp = List<Uint16List>.generate(
      a.length + 1,
      (_) => Uint16List(b.length + 1),
    );
    for (int i = a.length - 1; i >= 0; i--) {
      for (int j = b.length - 1; j >= 0; j--) {
        dp[i][j] = a.codeUnitAt(i) == b.codeUnitAt(j)
            ? dp[i + 1][j + 1] + 1
            : max(dp[i + 1][j], dp[i][j + 1]);
      }
    }
    final ops = <_Op>[];
    int i = 0;
    int j = 0;
    while (i < a.length && j < b.length) {
      if (a.codeUnitAt(i) == b.codeUnitAt(j)) {
        ops.add(_Op(_OpType.keep, a[i], b[j]));
        i++;
        j++;
      } else if (dp[i + 1][j + 1] >= dp[i + 1][j] &&
          dp[i + 1][j + 1] >= dp[i][j + 1]) {
        ops.add(_Op(_OpType.replace, a[i], b[j]));
        i++;
        j++;
      } else if (dp[i + 1][j] >= dp[i][j + 1]) {
        ops.add(_Op(_OpType.delete, a[i], null));
        i++;
      } else {
        ops.add(_Op(_OpType.insert, null, b[j]));
        j++;
      }
    }
    while (i < a.length) {
      ops.add(_Op(_OpType.delete, a[i], null));
      i++;
    }
    while (j < b.length) {
      ops.add(_Op(_OpType.insert, null, b[j]));
      j++;
    }
    return ops;
  }
}

class _Op {
  final _OpType type;
  final String? a;
  final String? b;
  const _Op(this.type, this.a, this.b);
}

enum _OpType { keep, replace, delete, insert }
