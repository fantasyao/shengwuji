import 'app_logger.dart';
import 'dart:io';
import 'dart:async';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hotword/phoneme.dart';
import 'hotword/phoneme_corrector.dart';
import 'utils/cloud_sync_data_version.dart';

class TextProcessor {
  final Map<RegExp, String> _ruleMap = {};
  final Map<String, String> _hotwordMap = {};

  final List<PhonemeEntry> _phonemeEntries = [];
  PhonemeCorrector? _corrector;
  bool _phonemeEnabled = true;
  double _phonemeThreshold = PhonemeHotwordConfig.defaultThreshold;

  List<PhonemeMatch> lastPhonemeSimilars = const [];

  Future<File> get _localFile async {
    final directory = await getApplicationDocumentsDirectory();
    return File('${directory.path}/user_hotwords.txt');
  }

  Future<void> loadConfigs() async {
    _ruleMap.clear();
    _hotwordMap.clear();

    try {
      final rulesContent = await rootBundle.loadString('assets/rules.txt');
      _parseRules(rulesContent);

      String hotwordsContent;
      final localFile = await _localFile;

      if (await localFile.exists()) {
        hotwordsContent = await localFile.readAsString();
      } else {
        hotwordsContent = await rootBundle.loadString('assets/hotwords.txt');
        await localFile.writeAsString(hotwordsContent);
      }
      _parseHotwords(hotwordsContent);
    } catch (e) {
      log("加载配置出错: $e");
    }
    await _rebuildPhonemeCorrector();
  }

  Future<String> getLocalContent() async {
    final file = await _localFile;
    if (await file.exists()) {
      return await file.readAsString();
    }
    return await rootBundle.loadString('assets/hotwords.txt');
  }

  Future<void> saveContent(String content) async {
    final file = await _localFile;
    await file.writeAsString(content);
    _parseHotwords(content);
    log('热词已保存: ${content.length} 字符, ${_hotwordMap.length} 条规则生效');
    unawaited(CloudSyncDataVersion.bump());
    await _rebuildPhonemeCorrector();
  }

  Future<bool> appendHotwordPair(String target, String alias) async {
    target = target.trim();
    alias = alias.trim();
    if (target.isEmpty || alias.isEmpty) return false;
    final exists = _phonemeEntries.any(
      (e) => e.target == target && e.aliases.contains(alias),
    );
    if (exists) return false;
    final file = await _localFile;
    final content = await getLocalContent();
    final newLine = '$target | $alias';
    final newContent = (content.isEmpty || content.endsWith('\n'))
        ? '$content$newLine\n'
        : '$content\n$newLine\n';
    await file.writeAsString(newContent);
    _parseHotwords(newContent);
    log('音素热词已追加: $newLine');
    unawaited(CloudSyncDataVersion.bump());
    await _rebuildPhonemeCorrector();
    return true;
  }

  void _parseRules(String content) {
    for (var line in content.split('\n')) {
      final parts = line.trim().split(' === ');
      if (parts.length == 2) {
        _ruleMap[RegExp(parts[0], caseSensitive: false)] = parts[1];
      }
    }
  }

  void _parseHotwords(String content) {
    _hotwordMap.clear();
    _phonemeEntries.clear();
    _phonemeEntries.addAll(
      parseHotwordEntries(
        content,
        onLiteralPair: (wrong, right) => _hotwordMap[wrong] = right,
      ),
    );
  }

  Future<void> reloadPhonemeConfig() => _rebuildPhonemeCorrector();

  Future<void> _rebuildPhonemeCorrector() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _phonemeEnabled =
          prefs.getBool(PhonemeHotwordConfig.enabledPrefKey) ?? true;
      _phonemeThreshold = PhonemeHotwordConfig.normalizeThreshold(
        prefs.getDouble(PhonemeHotwordConfig.thresholdPrefKey) ??
            PhonemeHotwordConfig.defaultThreshold,
      );
      await PinyinDict.ensureLoaded();
      final corrector = PhonemeCorrector(threshold: _phonemeThreshold);
      corrector.updateHotwords(_phonemeEntries);
      _corrector = corrector;
      log(
        '音素热词: ${_phonemeEnabled ? '开启' : '关闭'}, '
        '阈值 $_phonemeThreshold, ${_phonemeEntries.length} 条',
      );
    } catch (e) {
      _corrector = null;
      log('音素热词初始化失败（仅字面替换生效）: $e');
    }
  }

  String process(String text, {bool removeSpaces = true}) {
    if (text.isEmpty) return text;
    lastPhonemeSimilars = const [];

    String result = removeSpaces ? text.replaceAll(RegExp(r'\s+'), '') : text;

    _ruleMap.forEach((reg, repl) => result = result.replaceAll(reg, repl));
    _hotwordMap.forEach(
      (wrong, correct) => result = result.replaceAll(wrong, correct),
    );

    final corrector = _corrector;
    if (_phonemeEnabled && corrector != null && corrector.hotwords.isNotEmpty) {
      final phonemeResult = corrector.correct(result);
      if (phonemeResult.matches.isNotEmpty) {
        log('音素热词替换: ${phonemeResult.matches.join('、')}');
      }
      if (phonemeResult.similars.isNotEmpty) {
        log('音素热词相似(仅提示): ${phonemeResult.similars.join('、')}');
      }
      lastPhonemeSimilars = phonemeResult.similars;
      result = phonemeResult.text;
    }

    return result;
  }
}
