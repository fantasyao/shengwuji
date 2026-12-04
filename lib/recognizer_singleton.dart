import 'app_logger.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;
import 'recognition_service.dart';
import 'startup_logger.dart';
import 'utils/speech_text_cleaner.dart';

const String _bundledModelDirName = 'bundled_model';

class RecognizerSingleton {
  static RecognizerSingleton? _instance;
  static bool _isInitializing = false;
  static bool _hasEverInitialized = false;
  static String? _currentModelPath;

  RecognitionService _service = RecognitionService();

  RecognizerSingleton._();

  static RecognizerSingleton get instance {
    _instance ??= RecognizerSingleton._();
    return _instance!;
  }

  @Deprecated('worker 模式下恒为 null，请改用 transcribe()')
  sherpa_onnx.OfflineRecognizer? get recognizer => null;

  bool get isInitializing => _isInitializing;

  bool get isReady => _service.isReady;

  bool get isServingLatestModel =>
      _service.isReady && _service.loadedModelDir == _currentModelPath;

  bool get hasEverInitialized => _hasEverInitialized;

  static Future<String> _getBundledModelDir() async {
    final appDocDir = await getApplicationDocumentsDirectory();
    return p.join(appDocDir.path, _bundledModelDirName);
  }

  static Future<String> _ensureBundledModel() async {
    final bundledDir = await _getBundledModelDir();
    final dir = Directory(bundledDir);

    final modelFile = File(p.join(bundledDir, 'model.int8.onnx'));
    final tokensFile = File(p.join(bundledDir, 'tokens.txt'));

    if (modelFile.existsSync() && tokensFile.existsSync()) {
      final modelSize = await modelFile.length();
      log(
        "📍 [Singleton] 内置模型已存在于本地: $bundledDir (${(modelSize / 1024 / 1024).toStringAsFixed(1)}MB)",
      );
      StartupLogger.log(
        "内置模型已存在(跳过拷贝)",
        0,
        extra: "${(modelSize / 1024 / 1024).toStringAsFixed(1)}MB",
      );
      return bundledDir;
    }

    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }

    debugPrint("📦 [Singleton] 首次启动，从 assets 拷贝内置模型到本地...");
    final copySw = Stopwatch()..start();

    final dynamic modelData;
    try {
      modelData = await rootBundle.load('assets/model.int8.onnx');
    } catch (e) {
      log('❌ [Singleton] assets/model.int8.onnx 不存在：$e');
      log(
        '❌ [Singleton] 开源仓库不含 229MB 模型，请从 GitHub Release 下载 model.int8.onnx 放到 assets/ 目录',
      );
      rethrow;
    }
    copySw.stop();
    log(
      "⏱️ [Singleton] rootBundle.load(model) 耗时: ${copySw.elapsedMilliseconds}ms",
    );
    StartupLogger.log("rootBundle.load(model)", copySw.elapsedMilliseconds);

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
      "⏱️ [Singleton] writeAsBytes(model) 耗时: ${copySw.elapsedMilliseconds}ms, 大小: ${(modelData.lengthInBytes / 1024 / 1024).toStringAsFixed(1)}MB",
    );
    StartupLogger.log(
      "writeAsBytes(model)",
      copySw.elapsedMilliseconds,
      extra: "${(modelData.lengthInBytes / 1024 / 1024).toStringAsFixed(1)}MB",
    );
    log("📦 [Singleton] model.int8.onnx 拷贝完成");

    final tokensData = await rootBundle.load('assets/tokens.txt');
    await tokensFile.writeAsBytes(
      tokensData.buffer.asUint8List(
        tokensData.offsetInBytes,
        tokensData.lengthInBytes,
      ),
    );
    log("📦 [Singleton] tokens.txt 拷贝完成");

    debugPrint("✅ [Singleton] 内置模型拷贝完成: $bundledDir");
    return bundledDir;
  }

  static Future<void> preloadModelPath() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final customPath = prefs.getString('custom_model_path');

      if (customPath != null && Directory(customPath).existsSync()) {
        _currentModelPath = customPath;
        log(
          "📍 [Singleton] preloadModelPath: 使用用户导入的模型, path=$_currentModelPath, hasModel=$hasModel",
        );
      } else {
        final bundledDir = await _ensureBundledModel();
        _currentModelPath = bundledDir;
        log(
          "📍 [Singleton] preloadModelPath: 使用内置模型, path=$_currentModelPath, hasModel=$hasModel",
        );
      }
    } catch (e) {
      debugPrint("⚠️ 预读模型路径失败: $e");
    }
  }

  static bool get hasModel {
    try {
      if (_currentModelPath == null) {
        return false;
      }

      final modelFile = File(p.join(_currentModelPath!, 'model.int8.onnx'));
      final tokensFile = File(p.join(_currentModelPath!, 'tokens.txt'));
      return modelFile.existsSync() && tokensFile.existsSync();
    } catch (e) {
      debugPrint("⚠️ 检查模型文件时出错: $e");
      return false;
    }
  }

  Future<bool> initialize() async {
    if (_service.isReady && _service.loadedModelDir == _currentModelPath) {
      return true;
    }

    if (_isInitializing) {
      int attempts = 0;
      while (_isInitializing && attempts < 300) {
        await Future.delayed(const Duration(milliseconds: 100));
        attempts++;
      }
      return _service.isReady;
    }

    _isInitializing = true;

    try {
      if (_currentModelPath == null) {
        await preloadModelPath();
      }

      final modelDir = _currentModelPath!;

      if (!Directory(modelDir).existsSync()) {
        debugPrint("⚠️ 模型路径不存在: $modelDir");
        _isInitializing = false;
        return false;
      }

      final modelPath = p.join(modelDir, 'model.int8.onnx');
      final tokensPath = p.join(modelDir, 'tokens.txt');

      if (!File(modelPath).existsSync() || !File(tokensPath).existsSync()) {
        debugPrint("⚠️ 模型文件不存在: $modelPath 或 $tokensPath");
        _isInitializing = false;
        return false;
      }

      if (_service.isReady && _service.loadedModelDir == modelDir) {
        _isInitializing = false;
        return true;
      }

      debugPrint("🔄 开始加载模型: $modelPath");

      final loadSw = Stopwatch()..start();
      final ok = await _service.initialize(modelDir);
      loadSw.stop();
      log("⏱️ [Singleton] 模型加载到内存 耗时: ${loadSw.elapsedMilliseconds}ms");
      StartupLogger.log("模型加载到内存", loadSw.elapsedMilliseconds);

      if (!ok) {
        debugPrint("❌ 模型加载失败(worker isolate)");
        _isInitializing = false;
        return false;
      }

      _hasEverInitialized = true;

      debugPrint("✅ 模型加载完成");
      _isInitializing = false;
      return true;
    } catch (e) {
      debugPrint("❌ 模型加载失败: $e");
      _isInitializing = false;
      return false;
    }
  }

  Future<String> transcribe(Float32List samples) async =>
      cleanSpeechText(await _service.transcribe(samples));

  Future<void> warmup() => _service.warmup();

  void dispose() {
    unawaited(_service.dispose());
    _service = RecognitionService();
    _currentModelPath = null;
    _isInitializing = false;
  }
}
