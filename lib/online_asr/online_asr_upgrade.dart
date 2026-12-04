library;

import 'dart:io';

import 'package:dio/dio.dart';

import '../correction/context_corrector.dart';
import '../db_helper.dart';
import '../list_extractor.dart';
import '../text_processor.dart';
import '../utils/speech_text_cleaner.dart';
import 'online_asr_config.dart';
import 'online_asr_usage.dart';
import 'online_transcriber.dart';

// ignore_for_file: avoid_print

class OnlineAsrUpgrade {
  OnlineAsrUpgrade({
    OnlineTranscriber? transcriber,
    Future<OnlineAsrConfig> Function()? configLoader,
  }) : _transcriber = transcriber ?? OnlineTranscriber(),
       _configLoader = configLoader ?? OnlineAsrConfig.load;

  static final OnlineAsrUpgrade instance = OnlineAsrUpgrade();

  void Function()? onContentReplaced;

  final OnlineTranscriber _transcriber;

  final Future<OnlineAsrConfig> Function() _configLoader;

  bool _queueRunning = false;

  Future<void> upgradeDiary({
    required int diaryId,
    String? wavPath,
    required String localText,
  }) async {
    try {
      if (localText.isEmpty) return;
      final cfg = await _configLoader();
      if (!cfg.isUsable) return;
      wavPath ??=
          (await DbHelper().getDiaryById(diaryId))?['audio_path'] as String?;
      if (wavPath == null || !File(wavPath).existsSync()) return;
      await DbHelper().markDiaryPendingOnline(diaryId, localText);
      await _attempt(diaryId, wavPath, localText, cfg);
    } catch (e) {
      print('🌐 [OnlineAsr] 升级流程异常(本地结果不受影响): $e');
    }
  }

  Future<void> processPendingQueue() async {
    if (_queueRunning) return;
    final cfg = await _configLoader();
    if (!cfg.isUsable) return;
    _queueRunning = true;
    try {
      final rows = await DbHelper().getDiariesPendingOnline();
      for (final row in rows) {
        final id = row['id'] as int;
        final content = row['content'] as String? ?? '';
        final localText = row['local_text'] as String? ?? '';
        final wavPath = row['audio_path'] as String?;
        if (localText.isEmpty ||
            content != localText ||
            wavPath == null ||
            !File(wavPath).existsSync()) {
          await DbHelper().clearDiaryPendingOnline(id);
          continue;
        }
        final ok = await _attempt(id, wavPath, localText, cfg);
        if (!ok) break;
      }
    } catch (e) {
      print('🌐 [OnlineAsr] 补跑队列异常: $e');
    } finally {
      _queueRunning = false;
    }
  }

  Future<bool> _attempt(
    int diaryId,
    String wavPath,
    String localText,
    OnlineAsrConfig cfg,
  ) async {
    try {
      final raw = await _transcriber.transcribeFile(
        wavPath,
        baseUrl: cfg.baseUrl,
        apiKey: cfg.apiKey,
        model: cfg.model,
        provider: cfg.provider,
        tencent: cfg.tencent,
      );
      await _recordUsage(wavPath, cfg);
      if (raw.trim().isEmpty) {
        await DbHelper().clearDiaryPendingOnline(diaryId);
        return true;
      }
      final processed = await postProcessOnlineText(raw);
      if (onlineResultDegraded(localText, processed)) {
        await DbHelper().clearDiaryPendingOnline(diaryId);
        print(
          '🌐 [OnlineAsr] 在线结果劣于本地，保留本地 id=$diaryId '
          '(本地${localText.length}字/在线${processed.length}字)',
        );
        return true;
      }
      final row = await DbHelper().getDiaryById(diaryId);
      if (row == null) return true;
      if ((row['content'] as String? ?? '') != localText) {
        await DbHelper().clearDiaryPendingOnline(diaryId);
        return true;
      }
      await DbHelper().applyDiaryOnlineResult(diaryId, processed);
      print('🌐 [OnlineAsr] 在线结果已替换 id=$diaryId 字数=${processed.length}');
      onContentReplaced?.call();
      return true;
    } on DioException catch (e) {
      await DbHelper().bumpDiaryOnlineAttempts(diaryId);
      print('🌐 [OnlineAsr] 在线转写失败(留补跑队列) id=$diaryId: ${e.message}');
      return false;
    } catch (e) {
      await DbHelper().bumpDiaryOnlineAttempts(diaryId);
      print('🌐 [OnlineAsr] 在线转写异常(留补跑队列) id=$diaryId: $e');
      return false;
    }
  }

  Future<void> _recordUsage(String wavPath, OnlineAsrConfig cfg) async {
    double seconds = 0;
    try {
      seconds = OnlineTranscriber.estimateWavSeconds(
        File(wavPath).lengthSync(),
      );
    } catch (_) {}
    await OnlineAsrUsageStore.record(cfg.provider, audioSeconds: seconds);
  }
}

Future<String> postProcessOnlineText(String raw) async {
  var text = cleanSpeechText(raw);
  try {
    final processor = TextProcessor();
    await processor.loadConfigs();
    text = processor.process(text, removeSpaces: false);
  } catch (e) {
    print('⚠️ [OnlineAsr] 热词纠错失败(用原始文本): $e');
  }
  try {
    final ctxResult = await ContextCorrector.instance.correct(text);
    text = ctxResult.text;
  } catch (e) {
    print('⚠️ [OnlineAsr] 上下文纠错失败(跳过): $e');
  }
  try {
    final listResult = ListExtractor().extract(text);
    if (listResult.isList) return listResult.toMarkdown();
  } catch (e) {
    print('⚠️ [OnlineAsr] 清单提取失败(按普通日记处理): $e');
  }
  return text;
}
