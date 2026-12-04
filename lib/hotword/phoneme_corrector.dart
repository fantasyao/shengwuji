library;

import 'phoneme.dart';

const List<List<String>> kSimilarPhonemes = [
  ['an', 'ang'],
  ['en', 'eng'],
  ['in', 'ing'],
  ['ian', 'iang'],
  ['uan', 'uang'],
  ['z', 'zh'],
  ['c', 'ch'],
  ['s', 'sh'],
  ['l', 'n'],
  ['f', 'h'],
  ['ai', 'ei'],
  ['o', 'uo'],
  ['e', 'ie'],
  ['p', 't'],
  ['p', 'b'],
  ['t', 'd'],
  ['k', 'g'],
];

class PhonemeEntry {
  const PhonemeEntry({required this.target, required this.aliases});

  final String target;
  final List<String> aliases;
}

List<PhonemeEntry> parseHotwordEntries(
  String content, {
  void Function(String wrong, String right)? onLiteralPair,
}) {
  final entries = <PhonemeEntry>[];
  for (var line in content.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final eqParts = trimmed.split(' = ');
    if (eqParts.length == 2) {
      final wrong = eqParts[0].trim();
      final right = eqParts[1].trim();
      if (wrong.isNotEmpty && right.isNotEmpty) {
        onLiteralPair?.call(wrong, right);
        entries.add(PhonemeEntry(target: right, aliases: [wrong]));
      }
      continue;
    }
    if (trimmed.contains('|')) {
      final parts = trimmed
          .split('|')
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .toList();
      if (parts.length >= 2) {
        entries.add(PhonemeEntry(target: parts[0], aliases: parts.sublist(1)));
      }
      continue;
    }
    if (trimmed.contains(' = ')) continue;
    entries.add(PhonemeEntry(target: trimmed, aliases: const []));
  }
  return entries;
}

class PhonemeMatch {
  const PhonemeMatch({
    required this.original,
    required this.hotword,
    required this.score,
    required this.start,
    required this.end,
  });

  final String original;
  final String hotword;
  final double score;
  final int start;
  final int end;

  @override
  String toString() =>
      '「$original」→「$hotword」(${(score * 100).toStringAsFixed(0)}%)';
}

class PhonemeCorrectorResult {
  const PhonemeCorrectorResult({
    required this.text,
    required this.matches,
    required this.similars,
  });

  final String text;

  final List<PhonemeMatch> matches;

  final List<PhonemeMatch> similars;
}

class PhonemeCorrector {
  PhonemeCorrector({
    this.threshold = PhonemeHotwordConfig.defaultThreshold,
    double? similarThreshold,
  }) : similarThreshold =
           similarThreshold ?? threshold - PhonemeHotwordConfig.similarGap;

  final double threshold;

  final double similarThreshold;

  static const int minPhonemesForReplace = 4;

  final Map<String, List<List<Phoneme>>> hotwords = {};

  void updateHotwords(List<PhonemeEntry> entries) {
    hotwords.clear();
    for (final entry in entries) {
      final groups = <List<Phoneme>>[];
      for (final part in [entry.target, ...entry.aliases]) {
        final phons = getPhonemeInfo(part);
        if (phons.isNotEmpty) groups.add(phons);
      }
      if (groups.isNotEmpty) hotwords[entry.target] = groups;
    }
  }

  PhonemeCorrectorResult correct(String text) {
    if (text.isEmpty || hotwords.isEmpty) {
      return PhonemeCorrectorResult(
        text: text,
        matches: const [],
        similars: const [],
      );
    }
    final input = getPhonemeInfo(text);
    if (input.isEmpty) {
      return PhonemeCorrectorResult(
        text: text,
        matches: const [],
        similars: const [],
      );
    }

    final searchThreshold =
        (threshold < similarThreshold ? threshold : similarThreshold) - 0.1;

    final charMatches = <_CharMatch>[];
    final similarByKey = <String, PhonemeMatch>{};

    hotwords.forEach((target, groups) {
      PhonemeMatch? bestSimilar;
      for (final group in groups) {
        final found = searchConstrained(group, input, searchThreshold);
        if (found.isEmpty) continue;
        final allowReplace = group.length >= minPhonemesForReplace;
        for (final (score, phStart, phEnd) in found) {
          final charStart = input[phStart].charStart;
          final charEnd = input[phEnd - 1].charEnd;
          final original = text.substring(charStart, charEnd);
          if (allowReplace && score >= threshold) {
            charMatches.add(
              _CharMatch(
                start: charStart,
                end: charEnd,
                score: score,
                hotword: target,
              ),
            );
          }
          if (score >= similarThreshold && original != target) {
            final m = PhonemeMatch(
              original: original,
              hotword: target,
              score: score,
              start: charStart,
              end: charEnd,
            );
            final cur = bestSimilar;
            if (cur == null ||
                score > cur.score ||
                (score == cur.score && original.length > cur.original.length)) {
              bestSimilar = m;
            }
          }
        }
      }
      if (bestSimilar != null) similarByKey[target] = bestSimilar;
    });

    final replaced = _resolveAndReplace(text, charMatches);
    final similars = similarByKey.values.toList()
      ..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        if (byScore != 0) return byScore;
        return b.original.length.compareTo(a.original.length);
      });

    return PhonemeCorrectorResult(
      text: replaced.text,
      matches: replaced.matches,
      similars: similars,
    );
  }

  ({String text, List<PhonemeMatch> matches}) _resolveAndReplace(
    String text,
    List<_CharMatch> matches,
  ) {
    matches.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return (b.end - b.start).compareTo(a.end - a.start);
    });

    final finalMatches = <_CharMatch>[];
    final occupied = <_CharMatch>[];
    for (final m in matches) {
      var overlap = false;
      for (final r in occupied) {
        if (!(m.end <= r.start || m.start >= r.end)) {
          overlap = true;
          break;
        }
      }
      if (overlap) continue;
      finalMatches.add(m);
      occupied.add(m);
    }

    final buf = text.split('');
    final applied = <PhonemeMatch>[];
    final ordered = finalMatches.toList()
      ..sort((a, b) => b.start.compareTo(a.start));
    for (final m in ordered) {
      if (text.substring(m.start, m.end) == m.hotword) continue;
      buf.replaceRange(m.start, m.end, m.hotword.split(''));
      applied.add(
        PhonemeMatch(
          original: text.substring(m.start, m.end),
          hotword: m.hotword,
          score: m.score,
          start: m.start,
          end: m.end,
        ),
      );
    }
    applied.sort((a, b) => a.start.compareTo(b.start));
    return (text: buf.join(), matches: applied);
  }

  static List<(double, int, int)> searchConstrained(
    List<Phoneme> hw,
    List<Phoneme> input,
    double threshold,
  ) {
    final n = hw.length;
    final m = input.length;
    if (n == 0 || m == 0) return const [];

    final dp = List.generate(n + 1, (_) => List.filled(m + 1, double.infinity));
    final path = List.generate(n + 1, (_) => List.filled(m + 1, 0));

    for (var j = 0; j <= m; j++) {
      if (j == 0 || (j < m && input[j].isWordStart)) {
        dp[0][j] = 0;
        path[0][j] = j;
      }
    }

    final hwVals = hw.map((p) => p.value).toList();
    final hwLangs = hw.map((p) => p.lang).toList();
    final hwTones = hw.map((p) => p.isTone).toList();
    final inVals = input.map((p) => p.value).toList();
    final inLangs = input.map((p) => p.lang).toList();
    final inTones = input.map((p) => p.isTone).toList();

    final maxRowMin = n * (1.0 - threshold) + 2;

    for (var i = 1; i <= n; i++) {
      var rowMin = double.infinity;
      final hV = hwVals[i - 1];
      final hL = hwLangs[i - 1];
      final hP = hwTones[i - 1];
      for (var j = 1; j <= m; j++) {
        final iV = inVals[j - 1];
        final iL = inLangs[j - 1];
        var cost = 1.0;
        if (hL == iL) {
          if (hV == iV) {
            cost = 0;
          } else if (hL == 'zh') {
            if (hP) {
              cost = 0.5;
            } else if (_isSimilarPhoneme(hV, iV)) {
              cost = 0.5;
            }
          } else if (hL == 'en') {
            final lcs = lcsLength(hV, iV);
            final maxLen = hV.length > iV.length ? hV.length : iV.length;
            if (maxLen > 0) cost = 1.0 - lcs / maxLen;
          }
        }
        final dMatch = dp[i - 1][j - 1] + cost;
        final dDel = dp[i - 1][j] + 1.0;
        final dIns = dp[i][j - 1] + 1.0;
        if (dMatch <= dDel) {
          if (dMatch <= dIns) {
            dp[i][j] = dMatch;
            path[i][j] = path[i - 1][j - 1];
          } else {
            dp[i][j] = dIns;
            path[i][j] = path[i][j - 1];
          }
        } else {
          if (dDel <= dIns) {
            dp[i][j] = dDel;
            path[i][j] = path[i - 1][j];
          } else {
            dp[i][j] = dIns;
            path[i][j] = path[i][j - 1];
          }
        }
        if (dp[i][j] < rowMin) rowMin = dp[i][j];
      }
      if (rowMin > maxRowMin) break;
    }

    final byEnd = <int, (double, int, int)>{};
    for (var j = 1; j <= m; j++) {
      if (!input[j - 1].isWordEnd) continue;
      final dist = dp[n][j];
      if (dist.isInfinite || dist >= n * 0.8) continue;
      final score = 1.0 - dist / n;
      if (score < threshold) continue;
      final cur = byEnd[j];
      if (cur == null || score > cur.$1) {
        byEnd[j] = (score, path[n][j], j);
      }
    }
    final results = byEnd.values.toList()..sort((a, b) => b.$1.compareTo(a.$1));
    return results;
  }

  static bool _isSimilarPhoneme(String a, String b) {
    for (final group in kSimilarPhonemes) {
      if (group.contains(a) && group.contains(b)) return true;
    }
    return false;
  }
}

class _CharMatch {
  const _CharMatch({
    required this.start,
    required this.end,
    required this.score,
    required this.hotword,
  });

  final int start;
  final int end;
  final double score;
  final String hotword;
}

class PhonemeHotwordConfig {
  PhonemeHotwordConfig._();

  static const String enabledPrefKey = 'phoneme_hotword_enabled';
  static const String thresholdPrefKey = 'phoneme_hotword_threshold';

  static const double defaultThreshold = 0.85;

  static const double similarGap = 0.10;

  static const double minThreshold = 0.70;
  static const double maxThreshold = 0.95;

  static const int promotionHitThreshold = 3;

  static double normalizeThreshold(double v) =>
      v >= minThreshold && v <= maxThreshold ? v : defaultThreshold;
}
