import 'dart:io' show Directory, File;

import 'package:dart_jieba/dart_jieba.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' show getDatabasesPath;

import '../app_logger.dart';
import '../db_helper.dart';
import '../utils/correction_learner.dart';
import 'context_learner.dart';
import 'context_scorer.dart';
import 'correction_config.dart';
import 'domain_dictionary.dart';
import 'homophone_dictionary.dart';
import 'pair_context.dart';

class AppliedCorrection {
  final String from;
  final String to;
  final int start;
  final int end;

  const AppliedCorrection({
    required this.from,
    required this.to,
    required this.start,
    required this.end,
  });

  @override
  String toString() => '「$from」→「$to」';
}

class CorrectionResult {
  final String text;
  final List<AppliedCorrection> applied;

  const CorrectionResult(this.text, this.applied);

  bool get changed => applied.isNotEmpty;
}

class CorrectionDeps {
  final HomophoneDictionary homophones;
  final DomainDictionary domain;
  final Map<String, Map<String, int>> coStats;
  final Map<String, int> userFreq;

  const CorrectionDeps({
    required this.homophones,
    required this.domain,
    this.coStats = const {},
    this.userFreq = const {},
  });
}

class ContextCorrector {
  ContextCorrector._();

  static final ContextCorrector instance = ContextCorrector._();

  HomophoneDictionary? _homophones;
  DomainDictionary? _domain;
  Map<String, Map<String, int>> _coStats = {};
  Map<String, int> _userFreq = {};
  Future<void>? _loading;

  bool get isLoaded => _homophones != null && _domain != null;

  Future<void> ensureLoaded() {
    if (isLoaded) return Future.value();
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  Future<void> _load() async {
    try {
      _homophones = HomophoneDictionary.fromJsonString(
        await rootBundle.loadString('assets/homophones.json'),
      );
      _domain = DomainDictionary.fromJsonString(
        await rootBundle.loadString('assets/domain_words.json'),
      );
    } catch (e) {
      log('[ContextCorrector] 词库加载失败，上下文纠错停用: $e');
    }
    try {
      _coStats = await DbHelper().getAllCorrectionContextStats();
      _userFreq = await DbHelper().getAllUserWords();
    } catch (e) {
      log('[ContextCorrector] 共现统计加载失败（仅用静态词表）: $e');
    }
    await _loadSegmenter();
  }

  Future<void> _loadSegmenter() async {
    if (CorrectionLearner.wordSegmenter != null) return;
    try {
      String baseDir;
      try {
        baseDir = await getDatabasesPath();
      } catch (_) {
        baseDir = Directory.systemTemp.path;
      }
      final dictFile = File('$baseDir/jieba_dict.dgz');
      if (!dictFile.existsSync()) {
        final bytes = await rootBundle.load('assets/jieba_dict.dgz');
        await dictFile.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      }
      final seg = await JiebaSegmenter.load(dictPath: dictFile.path);
      CorrectionLearner.wordSegmenter = (text) => seg.cut(text);
      log('[ContextCorrector] jieba 分词器已就绪（取词补全到完整词）');
    } catch (e) {
      log('[ContextCorrector] jieba 初始化失败，取词回退固定吸收: $e');
    }
  }

  bool isHomophonePair(CorrectionPair pair) {
    final h = _homophones;
    return h != null &&
        pair.correct.isNotEmpty &&
        h.isSameGroup(pair.error, pair.correct);
  }

  Future<CorrectionResult> correct(String text) async {
    if (text.isEmpty) return CorrectionResult(text, const []);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool(CorrectionConfig.enabledPrefKey) ?? true)) {
        return CorrectionResult(text, const []);
      }
    } catch (_) {}
    await ensureLoaded();
    final h = _homophones;
    final d = _domain;
    if (h == null || d == null) return CorrectionResult(text, const []);
    final result = correctWith(
      text,
      CorrectionDeps(
        homophones: h,
        domain: d,
        coStats: _coStats,
        userFreq: _userFreq,
      ),
    );
    if (result.changed) {
      log('[ContextCorrector] 上下文纠错: ${result.applied.join('、')}');
    }
    return result;
  }

  static CorrectionResult correctWith(String text, CorrectionDeps deps) {
    if (text.isEmpty) return CorrectionResult(text, const []);
    final matches = deps.homophones.findMatches(text);
    if (matches.isEmpty) return CorrectionResult(text, const []);

    final buffer = StringBuffer();
    final applied = <AppliedCorrection>[];
    var cursor = 0;
    for (final m in matches) {
      if (m.start < cursor) continue;
      final scores = ContextScorer.score(
        text: text,
        matchStart: m.start,
        matchEnd: m.end,
        candidates: m.candidates,
        domain: deps.domain,
        coStats: deps.coStats,
        userFreq: deps.userFreq,
        homophones: deps.homophones,
      );
      if (scores.isEmpty) continue;
      final sorted = [...scores]..sort((a, b) => b.score.compareTo(a.score));
      final top = sorted.first;
      final runnerUp = sorted.length > 1 ? sorted[1].score : 0.0;
      final margin = top.score - runnerUp;
      final original = text.substring(m.start, m.end);
      final winnerIsOriginal = top.word.toLowerCase() == original.toLowerCase();
      if (!winnerIsOriginal &&
          top.score >= CorrectionConfig.minScore &&
          margin >= CorrectionConfig.minMargin) {
        buffer.write(text.substring(cursor, m.start));
        buffer.write(top.word);
        cursor = m.end;
        applied.add(
          AppliedCorrection(
            from: original,
            to: top.word,
            start: m.start,
            end: m.end,
          ),
        );
        log(
          '[ContextCorrector] 「$original」→「${top.word}」'
          '(${top.score.toStringAsFixed(1)} vs 次高${runnerUp.toStringAsFixed(1)})'
          ' 依据: ${top.reasons.join(' ')}',
        );
      }
    }
    buffer.write(text.substring(cursor));
    return CorrectionResult(buffer.toString(), applied);
  }

  Future<void> learnFromEdit(String original, String edited) async {
    if (original.isEmpty || edited.isEmpty || original == edited) return;
    try {
      await ensureLoaded();
      final h = _homophones;
      final d = _domain;
      if (h == null || d == null) {
        final all = CorrectionLearner.extractAll(original, edited);
        final pairs = [...all.primary, ...all.shortCore];
        if (pairs.isNotEmpty) {
          await DbHelper().learnCorrectionPairs(pairs);
          await _learnPairContexts(original, pairs);
        }
        return;
      }
      final outcome = ContextLearner.split(
        original,
        edited,
        homophones: h,
        domain: d,
        extraVocabulary: {for (final ctx in _coStats.values) ...ctx.keys},
      );
      if (outcome.regularPairs.isNotEmpty) {
        await DbHelper().learnCorrectionPairs(outcome.regularPairs);
        await _learnPairContexts(original, outcome.regularPairs);
      }
      if (outcome.statBumps.isNotEmpty || outcome.userWordBumps.isNotEmpty) {
        await DbHelper().applyContextLearning(
          outcome.statBumps,
          outcome.userWordBumps,
        );
        for (final b in outcome.statBumps) {
          final src = b.source.toLowerCase();
          final row = _coStats[src] ??= {};
          row[b.context] = (row[b.context] ?? 0) + b.delta;
        }
        for (final w in outcome.userWordBumps) {
          final key = w.toLowerCase();
          _userFreq[key] = (_userFreq[key] ?? 0) + 1;
        }
        log(
          '[ContextCorrector] 编辑学习: 同音词共现 +${outcome.statBumps.length} 条'
          '（${outcome.statBumps.take(3).join('、')}）'
          ' 词频 ${outcome.userWordBumps.toSet().join('、')}',
        );
      }
      if (outcome.regularPairs.isNotEmpty) {
        log(
          '学习修正对 ${outcome.regularPairs.length} 条: '
          '${outcome.regularPairs.join('、')}',
        );
      }
    } catch (e) {
      log('[ContextCorrector] 编辑学习失败: $e');
    }
  }

  Future<void> _learnPairContexts(
    String original,
    List<CorrectionPair> pairs,
  ) async {
    final records = PairContextGate.extract(original, pairs);
    if (records.isEmpty) return;
    await DbHelper().learnPairContexts(records);
  }
}
