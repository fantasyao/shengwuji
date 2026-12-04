import 'app_logger.dart';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

const String _bundledVadDirName = 'bundled_model';

class VadSingleton {
  static final VadSingleton instance = VadSingleton._();
  VadSingleton._();

  sherpa_onnx.VoiceActivityDetector? _vad;
  String? _modelPath;

  bool get isReady => _vad != null;

  sherpa_onnx.VoiceActivityDetector? get vad => _vad;

  Future<String> _getBundledVadDir() async {
    final appDocDir = await getApplicationDocumentsDirectory();
    return p.join(appDocDir.path, _bundledVadDirName);
  }

  Future<String> _ensureModel() async {
    final bundledDir = await _getBundledVadDir();
    final dir = Directory(bundledDir);

    final modelFile = File(p.join(bundledDir, 'silero_vad.onnx'));

    if (modelFile.existsSync()) {
      final modelSize = await modelFile.length();
      log(
        "📍 [VAD] 模型已存在于本地: ${modelFile.path} (${(modelSize / 1024).toStringAsFixed(1)}KB)",
      );
      return modelFile.path;
    }

    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }

    log("📦 [VAD] 首次启动，从 assets 拷贝 silero_vad.onnx 到本地...");
    final copySw = Stopwatch()..start();

    final modelData = await rootBundle.load('assets/silero_vad.onnx');
    copySw.stop();
    log(
      "⏱️ [VAD] rootBundle.load(silero_vad) 耗时: ${copySw.elapsedMilliseconds}ms",
    );

    copySw.reset();
    copySw.start();
    await modelFile.writeAsBytes(
      modelData.buffer.asUint8List(
        modelData.offsetInBytes,
        modelData.lengthInBytes,
      ),
    );
    copySw.stop();
    log(
      "⏱️ [VAD] writeAsBytes(silero_vad) 耗时: ${copySw.elapsedMilliseconds}ms, 大小: ${(modelData.lengthInBytes / 1024).toStringAsFixed(1)}KB",
    );
    log("📦 [VAD] silero_vad.onnx 拷贝完成: ${modelFile.path}");
    return modelFile.path;
  }

  Future<bool> initialize() async {
    if (_vad != null) return true;

    try {
      final path = _modelPath ??= await _ensureModel();

      if (!File(path).existsSync()) {
        debugPrint("⚠️ [VAD] 模型文件不存在: $path");
        return false;
      }

      log("🚀 [VAD] 初始化 VoiceActivityDetector, model=$path");
      final initSw = Stopwatch()..start();

      await Future(() {
        _vad = sherpa_onnx.VoiceActivityDetector(
          config: sherpa_onnx.VadModelConfig(
            sileroVad: sherpa_onnx.SileroVadModelConfig(
              model: path,
              threshold: 0.5,
              minSilenceDuration: 0.6,
              minSpeechDuration: 0.3,
              windowSize: 512,
              maxSpeechDuration: 15.0,
            ),
            sampleRate: 16000,
            numThreads: 1,
            provider: 'cpu',
            debug: false,
          ),
          bufferSizeInSeconds: 30,
        );
      });
      initSw.stop();
      log(
        "⏱️ [VAD] VoiceActivityDetector 创建耗时: ${initSw.elapsedMilliseconds}ms",
      );
      log("✅ [VAD] 初始化成功");
      return true;
    } catch (e) {
      debugPrint("❌ [VAD] 初始化失败: $e");
      _vad = null;
      _modelPath = null;
      return false;
    }
  }

  void dispose() {
    if (_vad != null) {
      _vad!.flush();
      _vad!.free();
      _vad = null;
      log("🧹 [VAD] 已释放");
    }
  }
}
