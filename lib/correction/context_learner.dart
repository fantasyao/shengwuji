import '../utils/correction_learner.dart';
import 'context_scorer.dart';
import 'domain_dictionary.dart';
import 'homophone_dictionary.dart';

class ContextStatBump {
  final String source;

  final String context;
  final int delta;

  const ContextStatBump(this.source, this.context, {this.delta = 1});

  @override
  String toString() => '$source×$context';
}

class ContextLearnOutcome {
  final List<CorrectionPair> regularPairs;

  final List<ContextStatBump> statBumps;

  final List<String> userWordBumps;

  const ContextLearnOutcome({
    this.regularPairs = const [],
    this.statBumps = const [],
    this.userWordBumps = const [],
  });
}

class ContextLearner {
  ContextLearner._();

  static ContextLearnOutcome split(
    String original,
    String edited, {
    required HomophoneDictionary homophones,
    required DomainDictionary domain,
    Set<String> extraVocabulary = const {},
  }) {
    final extracted = CorrectionLearner.extractAll(original, edited);
    final pairs = [...extracted.primary, ...extracted.shortCore];
    final regular = <CorrectionPair>[];
    final bumps = <ContextStatBump>[];
    final userWords = <String>[];
    for (final p in pairs) {
      final isHomophoneFix =
          p.correct.isNotEmpty && homophones.isSameGroup(p.error, p.correct);
      if (!isHomophoneFix) {
        regular.add(p);
        continue;
      }
      final target = p.correct;
      userWords.add(target);
      final idx = edited.indexOf(target);
      if (idx < 0) continue;
      final hits = ContextScorer.extractContextWords(
        edited,
        idx,
        idx + target.length,
        domain: domain,
        extraVocabulary: extraVocabulary,
        homophones: homophones,
      );
      for (final h in hits) {
        bumps.add(ContextStatBump(target, h.word));
      }
    }
    return ContextLearnOutcome(
      regularPairs: regular,
      statBumps: bumps,
      userWordBumps: userWords,
    );
  }
}
