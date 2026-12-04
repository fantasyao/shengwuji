import 'dart:math' show sqrt;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shengwuji_app/app_logger.dart';
import 'package:shengwuji_app/vad_singleton.dart';

const String quickRecordAutoStopEnabledPrefKey =
    'quick_record_auto_stop_enabled';

const String quickRecordAutoStopSecondsPrefKey =
    'quick_record_auto_stop_seconds';

const List<int> quickRecordAutoStopSecondsChoices = [3, 5, 8];
const int quickRecordAutoStopDefaultSeconds = 3;

class QuickRecordAutoStopConfig {
  const QuickRecordAutoStopConfig({
    required this.enabled,
    required this.silenceSeconds,
  });

  final bool enabled;
  final int silenceSeconds;

  factory QuickRecordAutoStopConfig.fromPrefs(SharedPreferences prefs) {
    final enabled = prefs.getBool(quickRecordAutoStopEnabledPrefKey) ?? false;
    var seconds =
        prefs.getInt(quickRecordAutoStopSecondsPrefKey) ??
        quickRecordAutoStopDefaultSeconds;
    if (!quickRecordAutoStopSecondsChoices.contains(seconds)) {
      seconds = quickRecordAutoStopDefaultSeconds;
    }
    return QuickRecordAutoStopConfig(enabled: enabled, silenceSeconds: seconds);
  }
}

class SilenceTimer {
  SilenceTimer({
    required this.silenceSeconds,
    required this.onTimeout,
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now;

  final int silenceSeconds;
  final VoidCallback onTimeout;
  final DateTime Function() _now;

  DateTime? _lastSpeechAt;
  bool _hasSpoken = false;
  bool _fired = false;
  bool _lastFrameWasSpeech = false;

  bool get hasSpoken => _hasSpoken;

  void onSpeechFrame(bool isSpeech) {
    _lastFrameWasSpeech = isSpeech;
    if (_fired) return;
    if (isSpeech) {
      _hasSpoken = true;
      _lastSpeechAt = _now();
      return;
    }
    if (!_hasSpoken || _lastSpeechAt == null) return;
    final silence = _now().difference(_lastSpeechAt!);
    if (silence >= Duration(seconds: silenceSeconds)) {
      _fired = true;
      onTimeout();
    }
  }

  void reset() {
    _lastSpeechAt = null;
    _hasSpoken = false;
    _fired = false;
    _lastFrameWasSpeech = false;
  }

  bool get countingDown =>
      _hasSpoken && !_fired && _lastSpeechAt != null && !_lastFrameWasSpeech;

  int? get remainingSeconds {
    if (!countingDown || _lastSpeechAt == null) return null;
    final remainingMs =
        Duration(seconds: silenceSeconds).inMilliseconds -
        _now().difference(_lastSpeechAt!).inMilliseconds;
    if (remainingMs <= 0) return 0;
    return (remainingMs + 999) ~/ 1000;
  }
}

class QuickRecordSilenceDetector {
  QuickRecordSilenceDetector({
    required this.config,
    required this.onSilence,
    DateTime Function()? clock,
  }) : _timer = SilenceTimer(
         silenceSeconds: config.silenceSeconds,
         onTimeout: onSilence,
         clock: clock,
       );

  final QuickRecordAutoStopConfig config;

  final SilenceTimer _timer;

  int _diagChunkCounter = 0;

  final VoidCallback onSilence;

  int? get remainingSeconds => _timer.remainingSeconds;

  Future<bool> ensureInitialized() => VadSingleton.instance.initialize();

  void feedPcm16(Uint8List chunk) {
    final vad = VadSingleton.instance.vad;
    if (vad == null) return;
    final samples = pcm16BytesToFloat32(chunk);
    vad.acceptWaveform(samples);
    while (!vad.isEmpty()) {
      vad.pop();
    }
    _timer.onSpeechFrame(vad.isDetected());

    _diagChunkCounter++;
    if (_diagChunkCounter % 30 == 1) {
      double sumSq = 0;
      for (final s in samples) {
        sumSq += s * s;
      }
      final rms = samples.isNotEmpty ? sqrt(sumSq / samples.length) : 0.0;
      log(
        '🔍 [SilenceDetector] chunk#$_diagChunkCounter bytes=${chunk.length} '
        'offset=${chunk.offsetInBytes} '
        'rms=${rms.toStringAsFixed(4)} isDetected=${vad.isDetected()} '
        'hasSpoken=${_timer.hasSpoken} countingDown=${_timer.countingDown} '
        'remaining=${_timer.remainingSeconds}',
      );
    }
  }

  void dispose() {
    _timer.reset();
    VadSingleton.instance.dispose();
  }

  static Float32List pcm16BytesToFloat32(Uint8List bytes) {
    final int sampleCount = bytes.lengthInBytes ~/ 2;
    final float32Data = Float32List(sampleCount);
    final byteData = ByteData.sublistView(bytes);
    for (int i = 0; i < sampleCount; i++) {
      float32Data[i] = byteData.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return float32Data;
  }
}
