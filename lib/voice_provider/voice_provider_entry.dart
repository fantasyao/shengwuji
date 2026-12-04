library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

import '../app_logger.dart';
import '../correction/context_corrector.dart';
import '../recognizer_singleton.dart';
import '../text_processor.dart';
import '../vad_singleton.dart';

const MethodChannel _channel = MethodChannel('shengwuji/voice_provider');

Future<void> voiceProviderMain() async {
  AppLogger.setEngine('voice_provider');
  WidgetsFlutterBinding.ensureInitialized();
  sherpa_onnx.initBindings();
  log('🎙️ [voiceProviderMain] provider 引擎入口已执行');
  await VoiceProviderHost.instance.start();
}

class VoiceProviderHost {
  VoiceProviderHost._();

  static final VoiceProviderHost instance = VoiceProviderHost._();

  final TextProcessor _processor = TextProcessor();

  bool _pipelineReady = false;
  bool _sessionActive = false;

  bool _cancelled = false;

  Future<void> _chain = Future.value();

  Future<void> start() async {
    _channel.setMethodCallHandler(_handle);
    try {
      await RecognizerSingleton.preloadModelPath();
      final ok = await RecognizerSingleton.instance.initialize();
      if (!ok) {
        log('❌ [voiceProviderMain] 模型加载失败');
        await _channel.invokeMethod('error', {
          'code': 2,
          'message': 'model load failed',
        });
        return;
      }
      await VadSingleton.instance.initialize();
      await _processor.loadConfigs();
      unawaited(ContextCorrector.instance.ensureLoaded());
      _pipelineReady = true;
      log('✅ [voiceProviderMain] 管线就绪，上报 ready');
      await _channel.invokeMethod('ready');
    } catch (e) {
      log('❌ [voiceProviderMain] 初始化异常: $e');
      await _channel.invokeMethod('error', {'code': 0, 'message': '$e'});
    }
  }

  Future<dynamic> _handle(MethodCall call) async {
    switch (call.method) {
      case 'startSession':
        _cancelled = false;
        _sessionActive = true;
        VadSingleton.instance.vad?.clear();
        log('🎙️ [voiceProvider] startSession params=${call.arguments}');
        return null;
      case 'feed':
        _onPcm(call.arguments as Uint8List);
        return null;
      case 'endStream':
        await _endStream();
        return null;
      case 'cancel':
        log('🎙️ [voiceProvider] cancel');
        _cancelled = true;
        _sessionActive = false;
        VadSingleton.instance.vad?.clear();
        return null;
      default:
        throw MissingPluginException('unknown method: ${call.method}');
    }
  }

  void _onPcm(Uint8List bytes) {
    if (!_sessionActive || !_pipelineReady) return;
    final vad = VadSingleton.instance.vad;
    if (vad == null) return;
    final samples = _convertBytesToFloat32(bytes);
    vad.acceptWaveform(samples);
    _drainSegments();
  }

  void _drainSegments() {
    final vad = VadSingleton.instance.vad;
    if (vad == null) return;
    while (!vad.isEmpty()) {
      final seg = vad.front();
      vad.pop();
      final samples = seg.samples;
      if (samples.isEmpty) continue;
      _chain = _chain.then((_) => _transcribeOne(samples));
    }
  }

  Future<void> _transcribeOne(Float32List samples) async {
    if (_cancelled) return;
    try {
      final text = await RecognizerSingleton.instance.transcribe(samples);
      if (_cancelled || text.trim().isEmpty) return;
      var corrected = _processor.process(text, removeSpaces: false);
      try {
        final ctxResult = await ContextCorrector.instance.correct(corrected);
        if (ctxResult.changed) corrected = ctxResult.text;
      } catch (e) {
        log('⚠️ [voiceProvider] 上下文纠错失败(保留热词结果): $e');
      }
      if (corrected.trim().isEmpty) return;
      log('🎙️ [voiceProvider] segment final: $corrected');
      await _channel.invokeMethod('segmentFinal', corrected);
    } catch (e) {
      log('❌ [voiceProvider] 单段识别失败: $e');
    }
  }

  Future<void> _endStream() async {
    log('🎙️ [voiceProvider] endStream');
    _sessionActive = false;
    if (!_pipelineReady) return;
    VadSingleton.instance.vad?.flush();
    _drainSegments();
    final pending = _chain;
    await pending;
    if (_cancelled) return;
    try {
      await _channel.invokeMethod('sessionEnded');
    } catch (e) {
      log('❌ [voiceProvider] sessionEnded 上报失败: $e');
    }
  }

  Float32List _convertBytesToFloat32(Uint8List bytes) {
    final int sampleCount = bytes.lengthInBytes ~/ 2;
    final float32Data = Float32List(sampleCount);
    final byteData = ByteData.sublistView(bytes);
    for (int i = 0; i < sampleCount; i++) {
      final int sample = byteData.getInt16(i * 2, Endian.little);
      float32Data[i] = sample / 32768.0;
    }
    return float32Data;
  }
}
