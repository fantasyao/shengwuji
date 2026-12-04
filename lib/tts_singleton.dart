import 'app_logger.dart';
import 'dart:async';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:audioplayers/audioplayers.dart';

import 'tts_service.dart';

const String _kBundledTtsDirName = 'bundled_tts_v2';

const String _kModelFileName = 'zh_CN-huayan-x_low.onnx';
const String _kTokensFileName = 'tokens.txt';
const String _kEspeakDataDirName = 'espeak-ng-data';

class TtsSingleton {
  static final TtsSingleton instance = TtsSingleton._();
  TtsSingleton._();

  TtsService _service = TtsService();

  bool _isInitializing = false;
  bool _hasEverInitialized = false;
  String? _bundledTtsDir;

  Completer<void>? _speakLock;

  Completer<bool>? _initInFlight;

  bool get isReady => _service.isReady;

  bool get isInitializing => _isInitializing;

  bool get hasEverInitialized => _hasEverInitialized;

  Future<String> _getBundledTtsDir() async {
    final appDocDir = await getApplicationDocumentsDirectory();
    return p.join(appDocDir.path, _kBundledTtsDirName);
  }

  static Future<void> preloadModelPath() async {
    if (instance._bundledTtsDir != null) return;
    try {
      final dir = await instance._getBundledTtsDir();
      final modelOk = File(p.join(dir, _kModelFileName)).existsSync();
      final tokensOk = File(p.join(dir, _kTokensFileName)).existsSync();
      final dataDirOk = Directory(
        p.join(dir, _kEspeakDataDirName),
      ).existsSync();
      if (modelOk && tokensOk && dataDirOk) {
        instance._bundledTtsDir = dir;
        log("📍 [TTS] preloadModelPath: 内置模型已就绪, dir=$dir");
      } else {
        log(
          "📍 [TTS] preloadModelPath: 内置模型不完整("
          "model=$modelOk, tokens=$tokensOk, dataDir=$dataDirOk)，"
          "等待 initialize 时拷贝",
        );
      }
    } catch (e) {
      debugPrint("⚠️ [TTS] preloadModelPath 失败: $e");
    }
  }

  Future<String> _ensureBundledTts() async {
    final bundledDir = await _getBundledTtsDir();

    final modelFile = File(p.join(bundledDir, _kModelFileName));
    final tokensFile = File(p.join(bundledDir, _kTokensFileName));
    final dataDir = Directory(p.join(bundledDir, _kEspeakDataDirName));

    if (modelFile.existsSync() &&
        tokensFile.existsSync() &&
        dataDir.existsSync()) {
      final modelSize = await modelFile.length();
      log(
        "📍 [TTS] 模型已存在于本地: $bundledDir "
        "(${(modelSize / 1024 / 1024).toStringAsFixed(1)}MB)",
      );
      await _flattenLangToVoices(bundledDir);
      _logEspeakDataDiagnosis(bundledDir);
      return bundledDir;
    }

    final dir = Directory(bundledDir);
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }

    log("📦 [TTS] 首次启动，从 assets/tts-model/ 拷贝到本地...");
    final copySw = Stopwatch()..start();

    final onnxData = await rootBundle.load('assets/tts-model/$_kModelFileName');
    await modelFile.writeAsBytes(
      onnxData.buffer.asUint8List(
        onnxData.offsetInBytes,
        onnxData.lengthInBytes,
      ),
    );

    final tokensData = await rootBundle.load(
      'assets/tts-model/$_kTokensFileName',
    );
    await tokensFile.writeAsBytes(
      tokensData.buffer.asUint8List(
        tokensData.offsetInBytes,
        tokensData.lengthInBytes,
      ),
    );

    final zipData = await rootBundle.load(
      'assets/tts-model/espeak-ng-data.zip',
    );
    final bytes = zipData.buffer.asUint8List(
      zipData.offsetInBytes,
      zipData.lengthInBytes,
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    int fileCount = 0;
    for (final file in archive) {
      final outPath = p.join(bundledDir, file.name);
      if (file.isFile) {
        final outFile = File(outPath);
        await outFile.parent.create(recursive: true);
        await outFile.writeAsBytes(file.content as List<int>);
        fileCount++;
      } else {
        await Directory(outPath).create(recursive: true);
      }
    }

    copySw.stop();
    final modelSize = await modelFile.length();
    log(
      "⏱️ [TTS] 拷贝完成 耗时: ${copySw.elapsedMilliseconds}ms, "
      "模型大小: ${(modelSize / 1024 / 1024).toStringAsFixed(1)}MB, "
      "文件数: $fileCount",
    );
    log("📦 [TTS] 拷贝完成: $bundledDir");

    await _flattenLangToVoices(bundledDir);
    _logEspeakDataDiagnosis(bundledDir);
    return bundledDir;
  }

  Future<void> _flattenLangToVoices(String bundledDir) async {
    final langDir = Directory(p.join(bundledDir, 'espeak-ng-data/lang'));
    final voicesDir = Directory(p.join(bundledDir, 'espeak-ng-data/voices'));
    if (langDir.existsSync() && voicesDir.existsSync()) {
      int copied = 0;
      for (final familyDir in langDir.listSync().whereType<Directory>()) {
        for (final entity in familyDir.listSync()) {
          if (entity is! File) continue;
          final voiceName = p.basename(entity.path);
          final targetPath = p.join(voicesDir.path, voiceName);
          if (!File(targetPath).existsSync()) {
            await entity.copy(targetPath);
            copied++;
          }
        }
      }
      log("📋 [TTS] 已铺平 lang/*/voices → voices/ ($copied 个文件)");
    } else {
      log("⚠️ [TTS] lang 或 voices 目录缺失，无法铺平");
    }
  }

  void _logEspeakDataDiagnosis(String bundledDir) {
    final espeakDir = Directory(p.join(bundledDir, 'espeak-ng-data'));
    if (espeakDir.existsSync()) {
      final topFiles = espeakDir
          .listSync()
          .whereType<File>()
          .map((f) {
            final size = f.lengthSync();
            return '${p.basename(f.path)}(${(size / 1024).toStringAsFixed(1)}KB)';
          })
          .join(', ');
      log("📋 [TTS] espeak-ng-data 顶层文件: $topFiles");
      final cmnVoice = File(p.join(bundledDir, 'espeak-ng-data/lang/sit/cmn'));
      log(
        "📋 [TTS] lang/sit/cmn 存在=${cmnVoice.existsSync()} "
        "大小=${cmnVoice.existsSync() ? cmnVoice.lengthSync() : 0}B",
      );
      final cmnInVoices = File(p.join(bundledDir, 'espeak-ng-data/voices/cmn'));
      log(
        "📋 [TTS] voices/cmn 存在=${cmnInVoices.existsSync()} "
        "大小=${cmnInVoices.existsSync() ? cmnInVoices.lengthSync() : 0}B",
      );
    } else {
      log("⚠️ [TTS] espeak-ng-data/ 目录不存在！");
    }
  }

  Future<bool> initialize() async {
    if (_service.isReady) return true;
    final inFlight = _initInFlight;
    if (inFlight != null) return inFlight.future;

    final completer = Completer<bool>();
    _initInFlight = completer;
    _isInitializing = true;
    try {
      completer.complete(await _initializeNow());
    } catch (e) {
      debugPrint("❌ [TTS] 初始化失败: $e");
      completer.complete(false);
    } finally {
      _isInitializing = false;
      _initInFlight = null;
    }
    return completer.future;
  }

  Future<bool> _initializeNow() async {
    final base = _bundledTtsDir ??= await _ensureBundledTts();

    final modelPath = p.join(base, _kModelFileName);
    final tokensPath = p.join(base, _kTokensFileName);
    final dataDirPath = p.join(base, _kEspeakDataDirName);

    if (!File(modelPath).existsSync() || !File(tokensPath).existsSync()) {
      debugPrint("⚠️ [TTS] 模型文件不存在: $modelPath 或 $tokensPath");
      return false;
    }
    if (!Directory(dataDirPath).existsSync()) {
      debugPrint("⚠️ [TTS] espeak-ng-data 目录不存在: $dataDirPath");
      return false;
    }

    log("🚀 [TTS] 初始化 OfflineTts（worker isolate）, model=$modelPath");
    final initSw = Stopwatch()..start();
    final ok = await _service.initialize(
      modelPath: modelPath,
      tokensPath: tokensPath,
      dataDirPath: dataDirPath,
    );
    initSw.stop();
    log("⏱️ [TTS] OfflineTts 创建耗时: ${initSw.elapsedMilliseconds}ms");
    if (ok) {
      log("✅ [TTS] 初始化成功");
      _hasEverInitialized = true;
    }
    return ok;
  }

  Future<void> speak(String text) async {
    if (!_service.isReady) return;
    if (_speakLock != null) return;

    _speakLock = Completer<void>();
    try {
      final tmpDir = await getTemporaryDirectory();
      final wavPath = p.join(
        tmpDir.path,
        'tts_${DateTime.now().microsecondsSinceEpoch}.wav',
      );

      final bool generated;
      try {
        generated = await _service.generateToWav(text, wavPath);
      } catch (e, st) {
        log('❌ [TTS] generate 失败（worker 错误/超时/崩溃）: $e\n$st');
        return;
      }
      if (!generated) {
        log("⚠️ [TTS] generate 返回空音频，跳过播放");
        await _deleteTempWav(wavPath);
        return;
      }

      final player = AudioPlayer();
      await player.setAudioContext(
        AudioContextConfig(
          focus: AudioContextConfigFocus.mixWithOthers,
        ).build(),
      );
      await player.play(DeviceFileSource(wavPath));

      await player.onPlayerComplete.first;

      await player.release();
      await _deleteTempWav(wavPath);
    } finally {
      _speakLock!.complete();
      _speakLock = null;
    }
  }

  Future<void> _deleteTempWav(String path) async {
    try {
      await File(path).delete();
    } catch (e) {
      debugPrint("⚠️ [TTS] 删除临时 WAV 失败: $e");
    }
  }

  Future<void> dispose() async {
    await _service.dispose();
    _service = TtsService();
    _bundledTtsDir = null;
    _isInitializing = false;
    log("🧹 [TTS] 已释放");
  }
}
