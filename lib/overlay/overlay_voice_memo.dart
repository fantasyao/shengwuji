// ignore_for_file: avoid_print

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shengwuji_app/app_logger.dart';
import 'package:shengwuji_app/correction/context_corrector.dart';
import 'package:shengwuji_app/db_helper.dart';
import 'package:shengwuji_app/online_asr/online_asr_upgrade.dart';
import 'package:shengwuji_app/overlay/accessibility_overlay.dart';
import 'package:shengwuji_app/overlay/overlay_constants.dart';
import 'package:shengwuji_app/recognizer_singleton.dart';
import 'package:shengwuji_app/text_processor.dart';
import 'package:shengwuji_app/utils/big_bang_search.dart';
import 'package:shengwuji_app/utils/diary_sync_bridge.dart';
import 'package:shengwuji_app/utils/quick_record_auto_stop.dart';
import 'package:shengwuji_app/utils/recording_input.dart';
import 'package:shengwuji_app/utils/search_command_detector.dart';
import 'package:shengwuji_app/utils/volume_gesture_config.dart';
import 'package:shengwuji_app/utils/wav_file.dart';

enum OverlayVoiceMemoState { idle, recording, transcribing }

class OverlayVoiceMemoController extends ChangeNotifier {
  OverlayVoiceMemoState _state = OverlayVoiceMemoState.idle;

  OverlayVoiceMemoState get state => _state;

  @visibleForTesting
  void setStateForTest(OverlayVoiceMemoState state) {
    _state = state;
    notifyListeners();
  }

  final AudioRecorder _recorder = AudioRecorder();

  StreamSubscription? _streamSub;

  final BytesBuilder _pcmBuffer = BytesBuilder(copy: false);

  final List<double> _waveLevels = <double>[];

  double _waveLevelSum = 0;

  int _waveLevelChunks = 0;

  List<double> get waveLevels => List<double>.unmodifiable(_waveLevels);

  @visibleForTesting
  void setWaveLevelsForTest(List<double> levels) {
    _waveLevels
      ..clear()
      ..addAll(levels);
  }

  DateTime? _startTime;

  int? _pendingDiaryId;

  int? _savedDiaryId;

  int? takeSavedDiaryId() {
    final id = _savedDiaryId;
    _savedDiaryId = null;
    return id;
  }

  @visibleForTesting
  void setSavedDiaryIdForTest(int? id) {
    _savedDiaryId = id;
  }

  final DbHelper _dbHelper = DbHelper();

  Timer? _tickTimer;

  Timer? _maxTimer;

  Timer? _workerIdleTimer;

  QuickRecordSilenceDetector? _autoStopDetector;

  int get sampleBytes => _pcmBuffer.length;

  double get elapsedSeconds {
    final start = _startTime;
    if (start == null) return 0;
    return DateTime.now().difference(start).inMilliseconds / 1000.0;
  }

  bool get showStopHint => _showStopHint;
  bool _showStopHint = false;

  bool singleClickStopEnabled = false;

  bool isPttSession = false;

  bool consumeExpandOnFinish = false;

  static bool shouldShowStopHint(int shownCount) =>
      shownCount < OverlayConstants.voiceMemoStopHintMaxShows;

  int? get silenceCountdownSeconds => _autoStopDetector?.remainingSeconds;

  @visibleForTesting
  void setShowStopHintForTest(bool value) {
    _showStopHint = value;
    notifyListeners();
  }

  @visibleForTesting
  void setElapsedForTest(double seconds) {
    _startTime = DateTime.now().subtract(
      Duration(milliseconds: (seconds * 1000).round()),
    );
  }

  Future<bool> start({bool ptt = false}) async {
    isPttSession = ptt;
    if (_state != OverlayVoiceMemoState.idle) {
      print('⚠️ [OverlayVoiceMemo] 非空闲态(${_state.name})收到 startVoiceMemo，忽略');
      return false;
    }
    _savedDiaryId = null;

    final micStatus = await Permission.microphone.status;
    if (!micStatus.isGranted) {
      print('🎤 [OverlayVoiceMemo] 麦克风权限未授予($micStatus)，语音速记无法启动');
      return false;
    }

    final SharedPreferences prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      await prefs.reload();
    } catch (e) {
      print('❌ [OverlayVoiceMemo] 读取互斥桥(is_recording)失败: $e');
      return false;
    }

    var hintShownCount = OverlayConstants.voiceMemoStopHintMaxShows;
    try {
      hintShownCount =
          prefs.getInt(OverlayConstants.voiceMemoStopHintCountPrefKey) ?? 0;
    } catch (e) {
      print('⚠️ [OverlayVoiceMemo] 读取停止提示计数失败(本次不展示): $e');
      hintShownCount = OverlayConstants.voiceMemoStopHintMaxShows;
    }
    _showStopHint = shouldShowStopHint(hintShownCount);
    if (_showStopHint) {
      print('💡 [OverlayVoiceMemo] 本次录音展示停止提示 (已展示 $hintShownCount 次)');
    }

    try {
      singleClickStopEnabled =
          prefs.getBool(kSingleClickStopRecordingKey) ?? false;
    } catch (e) {
      print('⚠️ [OverlayVoiceMemo] 读取单击结束录音开关失败(按关闭兜底): $e');
      singleClickStopEnabled = false;
    }

    var autoStopCfg = const QuickRecordAutoStopConfig(
      enabled: false,
      silenceSeconds: quickRecordAutoStopDefaultSeconds,
    );
    try {
      autoStopCfg = QuickRecordAutoStopConfig.fromPrefs(prefs);
      log(
        autoStopCfg.enabled
            ? '🔇 [OverlayVoiceMemo] 说完自动停止已启用（静音 ${autoStopCfg.silenceSeconds}s）'
            : '🔇 [OverlayVoiceMemo] 说完自动停止开关为关闭，本次不启用',
      );
    } catch (e) {
      print('⚠️ [OverlayVoiceMemo] 读取说完自动停止配置失败(本次不启用): $e');
    }

    if (prefs.getBool('is_recording') == true) {
      print('🎤 [OverlayVoiceMemo] is_recording=true（主 App 录音中），互斥让位');
      return false;
    }

    try {
      await prefs.setBool('is_recording', true);
    } catch (e) {
      print('❌ [OverlayVoiceMemo] 写入互斥桥(is_recording=true)失败: $e');
      return false;
    }

    _pcmBuffer.clear();
    _resetWaveLevels();
    _waveLevels.addAll(
      List<double>.filled(
        OverlayConstants.voiceMemoWaveSeedBars,
        OverlayConstants.voiceMemoWaveFloor,
      ),
    );
    final Stream<Uint8List> stream;
    try {
      stream = await _recorder.startStream(
        await buildRecordingConfig(
          recorder: _recorder,
          channel: AccessibilityOverlay.channel,
        ),
      );
    } catch (e) {
      print('❌ [OverlayVoiceMemo] startStream 失败: $e');
      await _clearRecordingFlag();
      return false;
    }
    _streamSub = stream.listen(
      (data) {
        _pcmBuffer.add(data);
        _accumulateWaveLevel(data);
        _autoStopDetector?.feedPcm16(data);
      },
      onError: (Object e) {
        print('❌ [OverlayVoiceMemo] 录音流出错: $e');
        fail('录音流出错: $e');
      },
    );

    try {
      await AccessibilityOverlay.muteMedia();
    } catch (e) {
      print('⚠️ [OverlayVoiceMemo] 静音媒体失败(不影响录音): $e');
    }

    if (autoStopCfg.enabled) {
      _autoStopDetector = QuickRecordSilenceDetector(
        config: autoStopCfg,
        onSilence: () {
          log(
            '🔇 [OverlayVoiceMemo] 静音超 ${autoStopCfg.silenceSeconds}s（说过话后），自动停止并转写',
          );
          stop(manualStop: false);
        },
      );
      unawaited(
        _autoStopDetector!
            .ensureInitialized()
            .then((ok) {
              log(
                ok
                    ? '✅ [OverlayVoiceMemo] 静音检测 VAD 已就绪'
                    : '❌ [OverlayVoiceMemo] 静音检测 VAD 初始化失败，本次录音不会自动停止',
              );
            })
            .catchError((Object e) {
              log('❌ [OverlayVoiceMemo] 静音检测 VAD 初始化异常: $e');
            }),
      );
    }

    _startTime = DateTime.now();
    _tickTimer = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => _onTick(),
    );
    _maxTimer = Timer(
      const Duration(seconds: OverlayConstants.voiceMemoMaxSeconds),
      () {
        print(
          '⏱️ [OverlayVoiceMemo] 录音达 ${OverlayConstants.voiceMemoMaxSeconds}s 上限，自动停止',
        );
        stop(manualStop: false);
      },
    );

    _workerIdleTimer?.cancel();
    _workerIdleTimer = null;
    try {
      await RecognizerSingleton.preloadModelPath();
      unawaited(
        RecognizerSingleton.instance
            .initialize()
            .then((ok) {
              print(
                ok
                    ? '✅ [OverlayVoiceMemo] 识别 worker 已就绪(录音期间并行预热)'
                    : '⚠️ [OverlayVoiceMemo] 识别 worker 预热失败(转写时再兜底初始化)',
              );
            })
            .catchError((Object e) {
              print('⚠️ [OverlayVoiceMemo] 识别 worker 预热异常(转写时再兜底): $e');
            }),
      );
    } catch (e) {
      print('⚠️ [OverlayVoiceMemo] 模型路径预加载失败(不中断录音): $e');
    }

    if (_showStopHint) {
      unawaited(_bumpStopHintCount(prefs, hintShownCount + 1));
    }

    _state = OverlayVoiceMemoState.recording;
    notifyListeners();
    print('✅ [OverlayVoiceMemo] 录音已开始');
    return true;
  }

  Future<void> _bumpStopHintCount(SharedPreferences prefs, int next) async {
    try {
      await prefs.setInt(OverlayConstants.voiceMemoStopHintCountPrefKey, next);
      print('💡 [OverlayVoiceMemo] 停止提示计数已更新: $next');
    } catch (e) {
      print('⚠️ [OverlayVoiceMemo] 停止提示计数落盘失败: $e');
    }
  }

  void _onTick() {
    final chunks = _waveLevelChunks;
    if (chunks > 0) {
      final target = _waveLevelSum / chunks;
      final previous = _waveLevels.isEmpty ? target : _waveLevels.last;
      _waveLevels.add(
        (previous * 0.35 + target * 0.65)
            .clamp(OverlayConstants.voiceMemoWaveFloor, 1.0)
            .toDouble(),
      );
      if (_waveLevels.length > OverlayConstants.voiceMemoWaveMaxSamples) {
        _waveLevels.removeRange(
          0,
          _waveLevels.length - OverlayConstants.voiceMemoWaveMaxSamples,
        );
      }
      _waveLevelSum = 0;
      _waveLevelChunks = 0;
    }
    notifyListeners();
  }

  void _accumulateWaveLevel(Uint8List data) {
    if (data.lengthInBytes < 2) return;
    _waveLevelSum += waveformLevelForPcm16(data);
    _waveLevelChunks++;
  }

  @visibleForTesting
  static double waveformLevelForPcm16(Uint8List bytes) {
    final count = bytes.lengthInBytes ~/ 2;
    if (count == 0) return OverlayConstants.voiceMemoWaveFloor;
    final view = ByteData.sublistView(bytes);
    var sum = 0.0;
    for (var i = 0; i < count; i++) {
      final sample = view.getInt16(i * 2, Endian.little) / 32768.0;
      sum += sample * sample;
    }
    final rms = math.sqrt(sum / count);
    final boosted = (rms * OverlayConstants.voiceMemoWaveGain).clamp(0.0, 1.0);
    final shaped = math.pow(boosted, OverlayConstants.voiceMemoWaveCurve);
    return shaped
        .toDouble()
        .clamp(OverlayConstants.voiceMemoWaveFloor, 1.0)
        .toDouble();
  }

  void _resetWaveLevels() {
    _waveLevels.clear();
    _waveLevelSum = 0;
    _waveLevelChunks = 0;
  }

  Future<void> stop({bool manualStop = true}) async {
    if (_state != OverlayVoiceMemoState.recording) return;
    _showStopHint = false;
    isPttSession = false;
    _state = OverlayVoiceMemoState.transcribing;
    notifyListeners();

    _autoStopDetector?.dispose();
    _autoStopDetector = null;

    _tickTimer?.cancel();
    _tickTimer = null;
    _maxTimer?.cancel();
    _maxTimer = null;
    await _streamSub?.cancel();
    _streamSub = null;
    try {
      await _recorder.stop();
    } catch (e) {
      print('⚠️ [OverlayVoiceMemo] recorder.stop 异常(忽略): $e');
    }

    await _clearRecordingFlag();
    try {
      await AccessibilityOverlay.restoreMedia();
    } catch (e) {
      print('⚠️ [OverlayVoiceMemo] 恢复媒体音量失败: $e');
    }
    AccessibilityOverlay.voiceMemoStopped();

    await _transcribeAndSave(manualStop: manualStop);
  }

  Future<void> fail(String reason) async {
    print('❌ [OverlayVoiceMemo] 语音速记失败: $reason');
    _autoStopDetector?.dispose();
    _autoStopDetector = null;
    _tickTimer?.cancel();
    _tickTimer = null;
    _maxTimer?.cancel();
    _maxTimer = null;
    try {
      await _streamSub?.cancel();
    } catch (e) {
      print('⚠️ [OverlayVoiceMemo] 清理流订阅异常(忽略): $e');
    }
    _streamSub = null;
    try {
      await _recorder.stop();
    } catch (e) {
      print('⚠️ [OverlayVoiceMemo] fail 清理 recorder.stop 异常(忽略): $e');
    }
    await _clearRecordingFlag();
    try {
      await AccessibilityOverlay.restoreMedia();
    } catch (e) {
      print('⚠️ [OverlayVoiceMemo] fail 恢复媒体音量失败(忽略): $e');
    }
    _pcmBuffer.clear();
    _resetWaveLevels();
    _startTime = null;
    _showStopHint = false;
    isPttSession = false;
    _state = OverlayVoiceMemoState.idle;
    notifyListeners();
    AccessibilityOverlay.voiceMemoFailed(reason);
  }

  Future<void> _clearRecordingFlag() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('is_recording', false);
    } catch (e) {
      print('⚠️ [OverlayVoiceMemo] 清除互斥桥(is_recording=false)失败: $e');
    }
  }

  Future<void> _transcribeAndSave({bool manualStop = true}) async {
    final durationSec = elapsedSeconds;
    final pcm = _pcmBuffer.takeBytes();
    print(
      '🔄 [OverlayVoiceMemo] 进入转写(落盘入库): '
      '时长=${durationSec.toStringAsFixed(1)}s 字节=${pcm.length} '
      '(≈${(pcm.length / 32000).toStringAsFixed(1)}s PCM)',
    );

    if (pcm.length < 3200) {
      print('⚠️ [OverlayVoiceMemo] 录音过短(${pcm.length}B < 3200B)，丢弃不落盘');
      _finishTranscribe();
      return;
    }

    final String wavPath;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final folder = Directory(p.join(dir.path, 'diary_audio'));
      await folder.create(recursive: true);
      final fileName =
          'diary_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.wav';
      wavPath = await writeWavFile(
        pcm,
        p.join(folder.path, fileName),
        sampleRate: 16000,
      );
      print('💾 [OverlayVoiceMemo] WAV 已落盘: $wavPath');
    } catch (e) {
      print('❌ [OverlayVoiceMemo] WAV 落盘失败(丢弃本次录音): $e');
      _finishTranscribe();
      return;
    }

    try {
      _pendingDiaryId = await _dbHelper.insertDiary(
        '',
        audioPath: wavPath,
        duration: durationSec.round(),
      );
      _savedDiaryId = _pendingDiaryId;
      print('💾 [OverlayVoiceMemo] 占位入库 id=$_pendingDiaryId wav=$wavPath');
      DiarySyncBridge.bump();
    } catch (e) {
      print('❌ [OverlayVoiceMemo] 占位入库失败(WAV 已保留): $e');
      _finishTranscribe();
      return;
    }

    try {
      final ok = await RecognizerSingleton.instance.initialize();
      if (!ok) {
        print('❌ [OverlayVoiceMemo] 识别引擎初始化失败，转写跳过(占位保留)');
        _finishTranscribe();
        return;
      }
    } catch (e) {
      print('❌ [OverlayVoiceMemo] 识别引擎初始化异常，转写跳过(占位保留): $e');
      _finishTranscribe();
      return;
    }

    final samples = _pcmBytesToFloat32(pcm);

    final String text;
    try {
      text = await RecognizerSingleton.instance.transcribe(samples);
    } catch (e) {
      print('❌ [OverlayVoiceMemo] 转写失败(占位保留，主 App 可再次转写): $e');
      _finishTranscribe();
      return;
    }
    if (text.isEmpty) {
      print('⚠️ [OverlayVoiceMemo] 识别为空(占位保留，主 App 可再次转写)');
      _finishTranscribe();
      return;
    }

    String corrected = text;
    try {
      final processor = TextProcessor();
      await processor.loadConfigs();
      corrected = processor.process(text, removeSpaces: false);
    } catch (e) {
      print('⚠️ [OverlayVoiceMemo] 热词纠错失败(存原始文本): $e');
    }

    try {
      final ctxResult = await ContextCorrector.instance.correct(corrected);
      if (ctxResult.applied.isNotEmpty) {
        corrected = ctxResult.text;
        print('🔤 [OverlayVoiceMemo] 上下文纠错: ${ctxResult.applied.join('、')}');
      }
    } catch (e) {
      print('⚠️ [OverlayVoiceMemo] 上下文纠错失败(跳过): $e');
    }

    var searchJumped = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final jumpEnabled = prefs.getBool(kVoiceSearchJumpEnabledKey) ?? true;
      if (jumpEnabled) {
        final triggers = SearchCommandDetector.parseTriggers(
          prefs.getString(kVoiceSearchTriggersKey),
        );
        final cmd = SearchCommandDetector.detect(corrected, triggers: triggers);
        if (cmd.isSearchCommand) {
          final cfg = await loadSearchConfig();
          searchJumped = await AccessibilityOverlay.openUrl(
            url: buildSearchUrl(cfg.engine, cmd.keyword),
            packageName: cfg.browserPackage,
          );
          print(
            searchJumped
                ? '🔍 [OverlayVoiceMemo] 语音搜索跳转: "${cmd.keyword}"（不切面板）'
                : '⚠️ [OverlayVoiceMemo] 语音搜索拉起浏览器失败，回落正常切面板',
          );
        }
      }
    } catch (e) {
      print('⚠️ [OverlayVoiceMemo] 语音搜索跳转判定失败(按不跳处理): $e');
    }
    if (searchJumped) {
      consumeExpandOnFinish = true;
    }

    try {
      await _dbHelper.updateDiary(_pendingDiaryId!, corrected);
      final preview = corrected.length > 50
          ? '${corrected.substring(0, 50)}...'
          : corrected;
      print('✅ [OverlayVoiceMemo] 转写已回填 id=$_pendingDiaryId 文本="$preview"');
      DiarySyncBridge.bump();
      unawaited(
        OnlineAsrUpgrade.instance.upgradeDiary(
          diaryId: _pendingDiaryId!,
          wavPath: wavPath,
          localText: corrected,
        ),
      );
      if (shouldHapticOnTranscribeSuccess(
        manualStop: manualStop,
        durationSeconds: durationSec,
      )) {
        AccessibilityOverlay.performHaptic('click');
      }
    } catch (e) {
      print('❌ [OverlayVoiceMemo] 回填失败(占位保留，主 App 可再次转写): $e');
    }

    _finishTranscribe();
    print('✅ [OverlayVoiceMemo] 落盘入库转写完成，回到 idle');
  }

  static bool shouldHapticOnTranscribeSuccess({
    required bool manualStop,
    required double durationSeconds,
  }) {
    return !manualStop ||
        durationSeconds >= OverlayConstants.voiceMemoSuccessHapticMinSeconds;
  }

  void _finishTranscribe() {
    AccessibilityOverlay.voiceMemoFinished();
    _scheduleWorkerIdleRelease();
    _pendingDiaryId = null;
    _startTime = null;
    _resetWaveLevels();
    _state = OverlayVoiceMemoState.idle;
    notifyListeners();
  }

  void _scheduleWorkerIdleRelease() {
    _workerIdleTimer?.cancel();
    _workerIdleTimer = Timer(
      const Duration(seconds: OverlayConstants.voiceMemoWorkerIdleSeconds),
      () {
        _workerIdleTimer = null;
        print(
          '🧹 [OverlayVoiceMemo] worker 闲置 ${OverlayConstants.voiceMemoWorkerIdleSeconds}s，释放识别引擎内存',
        );
        RecognizerSingleton.instance.dispose();
      },
    );
  }

  Float32List _pcmBytesToFloat32(Uint8List bytes) {
    final int16Data = bytes.buffer.asInt16List();
    final float32Data = Float32List(int16Data.length);
    for (int i = 0; i < int16Data.length; i++) {
      float32Data[i] = int16Data[i] / 32768.0;
    }
    return float32Data;
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _maxTimer?.cancel();
    _workerIdleTimer?.cancel();
    _autoStopDetector?.dispose();
    _autoStopDetector = null;
    _streamSub?.cancel();
    _recorder.dispose();
    super.dispose();
  }
}
