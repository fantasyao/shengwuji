import 'dart:math';

import 'correction_config.dart';
import 'domain_dictionary.dart';
import 'homophone_dictionary.dart';

class ContextWordHit {
  final String word;

  final double weight;

  const ContextWordHit(this.word, this.weight);

  @override
  String toString() => '$word(${weight.toStringAsFixed(2)})';
}

class CandidateScore {
  final String word;
  final double score;

  final List<String> reasons;

  const CandidateScore(this.word, this.score, this.reasons);

  @override
  String toString() => '$word=${score.toStringAsFixed(1)}';
}

class ContextScorer {
  ContextScorer._();

  static List<ContextWordHit> extractContextWords(
    String text,
    int excludeStart,
    int excludeEnd, {
    required DomainDictionary domain,
    Set<String> extraVocabulary = const {},
    HomophoneDictionary? homophones,
    int window = CorrectionConfig.contextWindowChars,
  }) {
    final lo = (excludeStart - window).clamp(0, text.length);
    final hi = (excludeEnd + window).clamp(0, text.length);
    if (lo >= hi) return const [];
    final lower = text.toLowerCase();

    var vocab = {...domain.vocabulary, ...extraVocabulary};
    if (homophones != null) {
      vocab = vocab.where((w) => !homophones.containsWord(w)).toSet();
    }
    final needles = vocab.where((w) => w.isNotEmpty).toList()
      ..sort((a, b) => b.length.compareTo(a.length));

    final occupied = List<bool>.filled(hi - lo, false);
    for (
      int i = (excludeStart - lo).clamp(0, occupied.length);
      i < (excludeEnd - lo).clamp(0, occupied.length);
      i++
    ) {
      occupied[i] = true;
    }

    final collected = <ContextWordHit>[];
    for (final needle in needles) {
      int idx = lower.indexOf(needle, lo);
      while (idx >= 0 && idx + needle.length <= hi) {
        var free = true;
        for (int k = idx - lo; k < idx - lo + needle.length; k++) {
          if (occupied[k]) {
            free = false;
            break;
          }
        }
        if (free) {
          for (int k = idx - lo; k < idx - lo + needle.length; k++) {
            occupied[k] = true;
          }
          final dist = idx + needle.length <= excludeStart
              ? excludeStart - (idx + needle.length)
              : (idx >= excludeEnd ? idx - excludeEnd : 0);
          final weight = (1.0 - 0.5 * dist / window).clamp(0.5, 1.0);
          collected.add(ContextWordHit(needle, weight));
        }
        idx = lower.indexOf(needle, idx + 1);
      }
    }

    final deduped = <String, ContextWordHit>{};
    for (final h in collected) {
      final old = deduped[h.word];
      if (old == null || h.weight > old.weight) deduped[h.word] = h;
    }
    return deduped.values.toList();
  }

  static List<CandidateScore> score({
    required String text,
    required int matchStart,
    required int matchEnd,
    required List<String> candidates,
    required DomainDictionary domain,
    Map<String, Map<String, int>> coStats = const {},
    Map<String, int> userFreq = const {},
    HomophoneDictionary? homophones,
    int window = CorrectionConfig.contextWindowChars,
  }) {
    final hits = extractContextWords(
      text,
      matchStart,
      matchEnd,
      domain: domain,
      extraVocabulary: {for (final ctx in coStats.values) ...ctx.keys},
      homophones: homophones,
      window: window,
    );

    final results = <CandidateScore>[];
    for (final cand in candidates) {
      final key = cand.toLowerCase();
      final entry = domain.lookup(cand);
      double s = 0;
      final reasons = <String>[];
      for (final hit in hits) {
        if (entry != null && entry.isRelated(hit.word)) {
          final v = CorrectionConfig.relatedHitScore * hit.weight;
          s += v;
          reasons.add('+${v.toStringAsFixed(1)} ${hit.word}∈related');
        }
        if (entry != null && entry.isConflict(hit.word)) {
          final v = CorrectionConfig.conflictPenaltyScore * hit.weight;
          s -= v;
          reasons.add('-${v.toStringAsFixed(1)} ${hit.word}∈conflict');
        }
        final count = coStats[key]?[hit.word] ?? 0;
        if (count > 0) {
          final v =
              min(count, CorrectionConfig.cooccurrenceCountCap) *
              CorrectionConfig.cooccurrenceScorePerCount *
              hit.weight;
          s += v;
          reasons.add('+${v.toStringAsFixed(1)} 共现${hit.word}×$count');
        }
      }
      final freq = userFreq[key] ?? 0;
      if (freq > 0) {
        final v = CorrectionConfig.userFrequencyWeight * log(1 + freq);
        s += v;
        reasons.add('+${v.toStringAsFixed(1)} 词频×$freq');
      }
      results.add(CandidateScore(cand, s, reasons));
    }
    return results;
  }
}
