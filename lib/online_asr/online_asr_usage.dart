library;

import 'package:shared_preferences/shared_preferences.dart';

import 'online_asr_config.dart';

// ignore_for_file: avoid_print

class OnlineAsrUsage {
  const OnlineAsrUsage({this.count = 0, this.seconds = 0});

  final int count;

  final int seconds;
}

class OnlineAsrUsageStore {
  OnlineAsrUsageStore._();

  static String _monthTag(DateTime at) =>
      '${at.year}${at.month.toString().padLeft(2, '0')}';

  static String _countKey(DateTime at, OnlineAsrProvider provider) =>
      'online_asr_usage_${_monthTag(at)}_${provider.id}_count';

  static String _secondsKey(DateTime at, OnlineAsrProvider provider) =>
      'online_asr_usage_${_monthTag(at)}_${provider.id}_seconds';

  static Future<OnlineAsrUsage> load(
    OnlineAsrProvider provider, {
    DateTime? now,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final at = now ?? DateTime.now();
    return OnlineAsrUsage(
      count: prefs.getInt(_countKey(at, provider)) ?? 0,
      seconds: prefs.getInt(_secondsKey(at, provider)) ?? 0,
    );
  }

  static Future<void> record(
    OnlineAsrProvider provider, {
    required double audioSeconds,
    DateTime? now,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final at = now ?? DateTime.now();
      final countKey = _countKey(at, provider);
      final secondsKey = _secondsKey(at, provider);
      final addSeconds = audioSeconds <= 0 ? 1 : audioSeconds.ceil();
      await prefs.setInt(countKey, (prefs.getInt(countKey) ?? 0) + 1);
      await prefs.setInt(
        secondsKey,
        (prefs.getInt(secondsKey) ?? 0) + addSeconds,
      );
    } catch (e) {
      print('⚠️ [OnlineAsr] 用量统计写入失败(不影响识别): $e');
    }
  }
}
