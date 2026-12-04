import 'dart:typed_data';
import 'dart:developer' as dev;
import 'dart:async';
import 'dart:math' show sqrt;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:vibration/vibration.dart';
import 'package:audioplayers/audioplayers.dart';
import '../db_helper.dart';
import '../text_processor.dart';
import '../recognizer_singleton.dart';
import '../widgets/blur_loading_overlay.dart';
import '../widgets/hotword_promotion.dart';
import '../widgets/neu_widgets.dart';
import '../app_logger.dart';
import '../utils/item_splitter.dart';
import '../utils/correction_learner.dart';
import '../utils/recognition_activity.dart';
import '../utils/recording_input.dart';
import '../correction/context_corrector.dart';
import '../correction/pair_context.dart';
import '../vad_singleton.dart';
import '../tts_singleton.dart';
import '../theme/app_theme_extension.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class RecordTab extends StatefulWidget {
  final TextProcessor processor;
  final DbHelper dbHelper;
  final Function(bool show, {String? message})? onLoadingChanged;
  final VoidCallback? onStateChanged;

  const RecordTab({
    super.key,
    required this.processor,
    required this.dbHelper,
    this.onLoadingChanged,
    this.onStateChanged,
  });

  @override
  State<RecordTab> createState() => RecordTabState();
}

class RecordTabState extends State<RecordTab> with WidgetsBindingObserver {
  static const _inputChannel = MethodChannel('com.shengwuji.app/app');
  final _audioRecorder = AudioRecorder();
  final TextEditingController _itemController = TextEditingController();
  final TextEditingController _locationController = TextEditingController();

  String _recognizedItemSnapshot = '';
  String _recognizedLocationSnapshot = '';

  AppLifecycleState? _lastState;
  bool _wasInBackground = false;
  DateTime? _pausedTime;
  static const Duration _shortBackgroundThreshold = Duration(minutes: 10);

  final _recognizerManager = RecognizerSingleton.instance;

  List<double> _audioBuffer = [];
  bool _isReady = false;
  bool _isListening = false;
  bool _isProcessing = false;
  bool _isFirstVisible = true;
  bool _isInitializing = false;
  String _statusText = "按住录音";

  bool get isReady => _isReady;
  bool get isListening => _isListening;
  bool get isProcessing => _isProcessing;
  bool get isMoveMode => _isMoveMode;
  String get statusText => _statusText;
  void startListening() => _startListening();
  void stopListening() => _stopListening();
  void saveData() => _saveData();

  bool _isMoveMode = false;
  bool _isTtsPlaying = false;
  bool _ttsEnabled = true;
  int _moveSavedCount = 0;
  int _moveSegmentSeq = 0;
  final List<_MoveSaveRecord> _recentSaves = [];
  StreamSubscription? _moveStreamSub;
  String? _moveSplitError;
  Timer? _splitErrorTimer;
  int _splitErrorSeq = 0;

  bool _isDimmed = false;
  Timer? _idleDimTimer;
  static const Duration _kDimDelay = Duration(seconds: 10);
  static const double _kDimOpacity = 0.55;

  static const Set<String> _kUndoKeywords = {
    '不对',
    '撤销',
    '撤消',
    '错了',
    '取消',
    '删掉',
    '删除',
    '报销',
    '不是这个',
    '上条不对',
    '这条不对',
    '删除上一条',
    '删除最近一条',
  };
  static const int _kUndoMaxTextLen = 6;
  static const int _kUndoWindowSeconds = 10;

  final AudioPlayer _sfxPlayer = AudioPlayer();

  final AudioPlayer _ttsPlayer = AudioPlayer();

  Future<void> initializeIfNeeded() async {
    await RecognizerSingleton.preloadModelPath();
    log(
      "📍 [Record] initializeIfNeeded: _isReady=$_isReady, hasModel=${RecognizerSingleton.hasModel}",
    );

    if (_isReady && _recognizerManager.isServingLatestModel) return;

    if (_recognizerManager.isServingLatestModel) {
      setState(() {
        _isReady = true;
        _statusText = "长按录音";
      });
      log("📍 [Record] 启动页已加载模型，同步状态");
      return;
    }

    if (_recognizerManager.hasEverInitialized) {
      setState(() => _statusText = "正在检查引擎...");
      await _initEngine();
      return;
    }

    if (_isFirstVisible) {
      setState(() {
        _isFirstVisible = false;
      });
    } else {
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _sfxPlayer.setAudioContext(
      AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build(),
    );
    _ttsPlayer.setAudioContext(
      AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build(),
    );

    SharedPreferences.getInstance().then((prefs) {
      _ttsEnabled = prefs.getBool('move_mode_tts_enabled') ?? true;
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    if (_isMoveMode &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.inactive)) {
      log('🔄 [搬家模式] 检测到 app 进后台，自动退出');
      _exitMoveMode();
    }

    log(
      "🔍 [生命周期] 录入页状态变化: $_lastState → $state, _isReady=$_isReady, _wasInBackground=$_wasInBackground",
    );

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _wasInBackground = true;
      _pausedTime = DateTime.now();
      log("录入页：进入后台，记录时间戳: $_pausedTime");
    }

    if (_wasInBackground && state == AppLifecycleState.resumed && _isReady) {
      final backgroundDuration = _pausedTime != null
          ? DateTime.now().difference(_pausedTime!)
          : Duration.zero;

      final isShortBackground = backgroundDuration < _shortBackgroundThreshold;

      log(
        "录入页：从后台恢复，后台时长: ${backgroundDuration.inSeconds}秒，是否短时间后台: $isShortBackground",
      );

      if (isShortBackground) {
        log("录入页：短时间后台恢复，静默预热");

        Future.delayed(const Duration(milliseconds: 50), () async {
          await _warmupEngine();
          if (mounted) {
            log("录入页：静默预热完成");
          }
        });
      } else {
        log("录入页：长时间后台恢复，显示loading并预热");

        final stopwatch = Stopwatch()..start();
        widget.onLoadingChanged?.call(
          true,
          message: BlurLoadingOverlay.getRandomMessage(),
        );

        Future.delayed(const Duration(milliseconds: 50), () async {
          await _warmupEngine();
          if (mounted) {
            stopwatch.stop();
            log(
              "🔍 [性能检测] 录入页后台恢复预热高斯模糊loading耗时: ${stopwatch.elapsedMilliseconds}ms",
            );
            widget.onLoadingChanged?.call(false);
            log("录入页：后台恢复预热完成");
          }
        });
      }

      _wasInBackground = false;
      _pausedTime = null;
    }

    _lastState = state;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _moveStreamSub?.cancel();
    _idleDimTimer?.cancel();
    VadSingleton.instance.dispose();
    _sfxPlayer.dispose();
    _ttsPlayer.dispose();
    _audioRecorder.dispose();
    _itemController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  Future<void> _initEngine() async {
    if (_isReady && _recognizerManager.isServingLatestModel) return;

    if (await Permission.microphone.request().isGranted) {
      setState(() => _statusText = "正在唤醒引擎...");

      final success = await _recognizerManager.initialize();

      if (mounted) {
        setState(() {
          _isReady = success;
          _statusText = success ? "长按录音" : "⚠️ 请先在设置中导入模型";
        });
      }
    } else {
      if (mounted) {
        setState(() {
          _isReady = false;
          _statusText = "⚠️ 需要麦克风权限";
        });
      }
    }
  }

  Future<void> _warmupEngine() async {
    if (!_recognizerManager.isReady) return;

    try {
      await _recognizerManager.warmup();

      log("录入引擎预热完成");
    } catch (e) {
      log("录入引擎预热失败: $e");
    }
  }

  void _startListening() async {
    if (_isProcessing) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("正在处理中...")));
      return;
    }

    if (!RecognizerSingleton.hasModel) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("⚠️ 请先在设置中导入语音识别模型")));
      return;
    }

    if (!await Permission.microphone.request().isGranted) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text("⚠️ 需要麦克风权限才能录音")));
      }
      return;
    }

    _vibrate(duration: 50, amplitude: 40);
    _audioBuffer.clear();
    final stream = await _audioRecorder.startStream(
      await buildRecordingConfig(
        recorder: _audioRecorder,
        channel: _inputChannel,
      ),
    );
    setState(() {
      _isListening = true;
      _statusText = "正在录音›...";
    });
    stream.listen(
      (data) =>
          _audioBuffer.addAll(_convertBytesToFloat32(Uint8List.fromList(data))),
    );

    try {
      await RecognizerSingleton.preloadModelPath();
      unawaited(
        RecognizerSingleton.instance
            .initialize()
            .then((ok) {
              log(
                ok
                    ? '✅ [Record] 识别 worker 已就绪(录音期间并行预热)'
                    : '⚠️ [Record] 识别 worker 预热失败(停止转写时再兜底)',
              );
            })
            .catchError((Object e) {
              log('⚠️ [Record] 识别 worker 预热异常(停止转写时再兜底): $e');
            }),
      );
    } catch (e) {
      log('⚠️ [Record] 模型路径预加载失败(不中断录音): $e');
    }
  }

  void _stopListening() async {
    if (_isProcessing) return;

    final stopwatch = Stopwatch()..start();
    await _audioRecorder.stop();
    await Future.delayed(const Duration(milliseconds: 100));

    setState(() {
      _isListening = false;
      _isProcessing = true;
      _statusText = "正在识别...";
    });

    RecognitionActivity.begin();
    try {
      if (!_isReady || !_recognizerManager.isReady) {
        widget.onLoadingChanged?.call(true, message: "正在加载语音识别模型...");

        try {
          await _initEngine();

          if (mounted) {
            widget.onLoadingChanged?.call(false);
          }

          if (!_isReady) {
            if (mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text("⚠️ 模型加载失败，请检查设置")));
              setState(() {
                _isProcessing = false;
                _statusText = "录音已停止";
              });
            }
            return;
          }
        } catch (e) {
          if (mounted) {
            widget.onLoadingChanged?.call(false);
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text("⚠️ 模型加载出错: $e")));
            setState(() {
              _isProcessing = false;
              _statusText = "录音已停止";
            });
          }
          return;
        }
      }

      if (_audioBuffer.isNotEmpty) {
        final rawText = await _recognizerManager.transcribe(
          Float32List.fromList(_audioBuffer),
        );

        if (rawText.isNotEmpty) {
          if (rawText.startsWith("记录一下") || rawText.startsWith("记一下")) {
            String diaryContent = rawText
                .replaceFirst("记录一下，", "")
                .replaceFirst("记一下，", "")
                .trim();

            if (diaryContent.isNotEmpty) {
              await widget.dbHelper.insertDiary(diaryContent);

              if (mounted) {
                setState(() {
                  _isProcessing = false;
                  _statusText = "按住录音";
                });
                final snackBarExt = AppThemeExtension.of(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Row(
                      children: [
                        Icon(
                          Icons.auto_awesome,
                          color: snackBarExt.goldAccent,
                          size: 20,
                        ),
                        SizedBox(width: 10),
                        Text(
                          "智能识别：已为您存入随手记",
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    backgroundColor: snackBarExt.primaryDark,
                    behavior: SnackBarBehavior.floating,
                    duration: const Duration(seconds: 2),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                );
              }

              return;
            }
          }

          final hotwordText = widget.processor.process(
            rawText,
            removeSpaces: false,
          );
          final ctxResult = await ContextCorrector.instance.correct(
            hotwordText,
          );
          final processedText = ctxResult.text;
          log("原始识别: $rawText");
          log("修正后文本: $processedText");
          AppLogger.appLog('🎤 [Record] 原始识别: $rawText');
          AppLogger.appLog('📝 [Record] 修正后文本: $processedText');

          final res = _smartSplit(processedText);
          setState(() {
            _itemController.text = res['item']!;
            if (res['location']!.isNotEmpty) {
              _locationController.text = res['location']!;
            }
            _recognizedItemSnapshot = res['item']!;
            _recognizedLocationSnapshot = res['location']!;
          });
          final offered = await _offerCorrectionFix(
            res['item']!,
            res['location']!,
          );
          if (!offered) {
            await _offerPhonemeSimilarFix(res['item']!, res['location']!);
          }
        }
      }
    } catch (e) {
      dev.log("❌ [识别出错]: $e");
      AppLogger.appLog('❌ [Record] 识别出错: $e');
      setState(() => _statusText = "识别出错");
    } finally {
      _audioBuffer.clear();
      RecognitionActivity.end();
    }

    stopwatch.stop();
    log("----------------------------------------");
    log("🚀 [性能检测] 识别总耗时: ${stopwatch.elapsedMilliseconds} 毫秒");
    log("📝 识别结果: ${_itemController.text} | ${_locationController.text}");
    log("----------------------------------------");

    _vibrate(duration: 30, amplitude: 40);
    setState(() {
      _isProcessing = false;
      _statusText = "识别完成 (${stopwatch.elapsedMilliseconds}ms)";
    });

    Future.delayed(const Duration(seconds: 3), () {
      if (mounted && !_isListening && !_isProcessing) {
        setState(() => _statusText = "长按录音");
      }
    });
  }

  String _cleanPunctuation(String text) {
    return ItemSplitter.cleanPunctuation(text);
  }

  Map<String, String> _smartSplit(String text) {
    final result = ItemSplitter.detect(text);
    if (result == null) {
      return {"item": _cleanPunctuation(text), "location": ""};
    }
    return {"item": result.item, "location": result.location};
  }

  void _saveData() async {
    String currentItem = _cleanPunctuation(_itemController.text);
    String currentLoc = _cleanPunctuation(_locationController.text);

    if (currentLoc.isEmpty && currentItem.isNotEmpty) {
      final splitRes = _smartSplit(currentItem);
      if (splitRes['location']!.isNotEmpty) {
        currentItem = splitRes['item']!;
        currentLoc = splitRes['location']!;
      }
    }

    if (currentItem.isNotEmpty && currentLoc.isNotEmpty) {
      _vibrate(duration: 30, amplitude: 40);
      await widget.dbHelper.insertItem(currentItem, currentLoc);
      AppLogger.appLog('💾 [Record] 保存物品: $currentItem -> $currentLoc');
      _learnFromEdit(_cleanPunctuation(_recognizedItemSnapshot), currentItem);
      _learnFromEdit(
        _cleanPunctuation(_recognizedLocationSnapshot),
        currentLoc,
      );
      _recognizedItemSnapshot = '';
      _recognizedLocationSnapshot = '';
      _itemController.clear();
      _locationController.clear();
      setState(() => _statusText = "✅ 已保存");
      FocusScope.of(context).unfocus();
    } else {
      setState(() => _statusText = "⚠️ 请完善物品和位置");
    }
  }

  void _learnFromEdit(String original, String edited) {
    if (original.isEmpty || original == edited) return;
    ContextCorrector.instance.learnFromEdit(original, edited);
    AppLogger.appLog('🧠 [Record] 编辑学习已触发: $original → $edited');
  }

  Future<bool> _offerCorrectionFix(String item, String location) async {
    try {
      final pairs = (await widget.dbHelper.getAllCorrectionPairs())
          .where((p) => !ContextCorrector.instance.isHomophonePair(p))
          .toList();
      if (!mounted) return false;
      final contexts = PairContextGate.groupByPair(
        await widget.dbHelper.getAllPairContexts(),
      );
      bool hitWithGate(String field, CorrectionPair p) =>
          field.contains(p.error) &&
          PairContextGate.shouldPrompt(
            field,
            p,
            contexts[PairContextGate.keyOfPair(p)] ?? const [],
          );
      final itemMatches = pairs.where((p) => hitWithGate(item, p)).toList();
      final locMatches = pairs.where((p) => hitWithGate(location, p)).toList();
      if (itemMatches.isEmpty && locMatches.isEmpty) return false;
      final visible = CorrectionLearner.dedupeSubsumed(
        itemMatches + locMatches,
      );
      final first = visible.first;
      final hitCount = visible.length;
      final ext = AppThemeExtension.of(context);
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '检测到「${first.error}」，上次您改成了「${first.correct}」'
            '${hitCount > 1 ? '（共 $hitCount 处可修正）' : ''}',
          ),
          action: SnackBarAction(
            label: '一键修正',
            onPressed: () async {
              if (!mounted) return;
              final newItem = itemMatches.isNotEmpty
                  ? CorrectionLearner.applyCorrections(
                      _itemController.text,
                      itemMatches,
                    )
                  : _itemController.text;
              final newLoc = locMatches.isNotEmpty
                  ? CorrectionLearner.applyCorrections(
                      _locationController.text,
                      locMatches,
                    )
                  : _locationController.text;
              setState(() {
                _itemController.text = newItem;
                _locationController.text = newLoc;
              });
              ContextCorrector.instance.learnFromEdit(item, newItem);
              ContextCorrector.instance.learnFromEdit(location, newLoc);
              _vibrate(duration: 30, amplitude: 40);
              AppLogger.appLog('✅ [Record] 一键修正已应用: $first');
              if (mounted) {
                await maybePromptHotwordPromotion(
                  context,
                  matches: itemMatches + locMatches,
                  processor: widget.processor,
                );
              }
            },
          ),
          persist: false,
          duration: const Duration(seconds: 6),
          behavior: SnackBarBehavior.floating,
          backgroundColor: ext.primaryDark,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
      return true;
    } catch (e) {
      log('修正提示失败: $e');
      return false;
    }
  }

  Future<void> _offerPhonemeSimilarFix(String item, String location) async {
    final similars = widget.processor.lastPhonemeSimilars;
    if (similars.isEmpty || !mounted) return;
    final first = similars.first;
    final hitItem = item.contains(first.original);
    final hitLoc = location.contains(first.original);
    if (!hitItem && !hitLoc) return;
    final ext = AppThemeExtension.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '「${first.original}」听起来像热词「${first.hotword}」'
          '（相似 ${(first.score * 100).toStringAsFixed(0)}%），要替换吗？',
        ),
        action: SnackBarAction(
          label: '一键替换',
          onPressed: () {
            if (!mounted) return;
            setState(() {
              if (hitItem) {
                _itemController.text = _itemController.text.replaceAll(
                  first.original,
                  first.hotword,
                );
              }
              if (hitLoc) {
                _locationController.text = _locationController.text.replaceAll(
                  first.original,
                  first.hotword,
                );
              }
            });
            AppLogger.appLog('✅ [Record] 音素相似替换已应用: $first');
          },
        ),
        persist: false,
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
        backgroundColor: ext.primaryDark,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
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

  void _vibrate({int duration = 50, int amplitude = -1}) async {
    if (await Vibration.hasVibrator() ?? false) {
      Vibration.vibrate(duration: duration, amplitude: amplitude);
    }
  }

  Future<void> _enterMoveMode() async {
    if (_isMoveMode) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      if (prefs.getBool('is_recording') == true) {
        log('🎤 [搬家模式] 悬浮窗正在录音，拒绝进入搬家模式（麦克风互斥）');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('悬浮窗正在录音，请先结束'),
              duration: Duration(seconds: 2),
            ),
          );
        }
        return;
      }
    } catch (e) {
      log('🎤 [搬家模式] 读取悬浮窗录音状态失败（不阻塞进入）: $e');
    }
    setState(() {
      _isProcessing = true;
      _statusText = '正在初始化...';
    });
    try {
      await VadSingleton.instance.initialize();
      try {
        await RecognizerSingleton.preloadModelPath();
        unawaited(
          RecognizerSingleton.instance
              .initialize()
              .then((ok) {
                log(
                  ok
                      ? '✅ [搬家模式] 识别 worker 已就绪(进入期间并行预热)'
                      : '⚠️ [搬家模式] 识别 worker 预热失败(首段转写时再兜底)',
                );
              })
              .catchError((Object e) {
                log('⚠️ [搬家模式] 识别 worker 预热异常(首段转写时再兜底): $e');
              }),
        );
      } catch (e) {
        log('⚠️ [搬家模式] 模型路径预加载失败(不阻塞进入): $e');
      }
      try {
        await TtsSingleton.instance.initialize();
      } catch (e) {
        log('⚠️ [搬家模式] TTS 初始化失败，降级为音效: $e');
      }
      _audioBuffer.clear();
      final stream = await _audioRecorder.startStream(
        await buildRecordingConfig(
          recorder: _audioRecorder,
          channel: _inputChannel,
        ),
      );
      _moveStreamSub = stream.listen(_onMoveModePcm);
      setState(() {
        _isMoveMode = true;
        _isListening = true;
        _isProcessing = false;
        _moveSavedCount = 0;
        _moveSegmentSeq = 0;
        _statusText = '搬家模式：请说出「物品+位置」';
      });
      try {
        await WakelockPlus.enable();
      } catch (e) {
        log("搬家模式启用 Wakelock 失败: $e");
      }
      _startIdleDimTimer();
    } catch (e) {
      log('❌ [搬家模式] 进入失败: $e');
      setState(() {
        _isProcessing = false;
        _statusText = '搬家模式启动失败：$e';
      });
    }
  }

  void _onMoveModePcm(Uint8List data) {
    if (_isTtsPlaying) {
      VadSingleton.instance.vad?.clear();
      return;
    }
    final samples = _convertBytesToFloat32(data);
    VadSingleton.instance.vad?.acceptWaveform(samples);
    _drainVadSegments();

    _pcmChunkCounter++;
    if (_pcmChunkCounter % 30 == 0) {
      double sumSq = 0;
      for (final s in samples) {
        sumSq += s * s;
      }
      final rms = samples.isNotEmpty ? sqrt(sumSq / samples.length) : 0;
      final vad = VadSingleton.instance.vad;
      final isDetected = vad?.isDetected();
      final isEmpty = vad?.isEmpty();
      log(
        '📊 [搬家诊断] chunk#$_pcmChunkCounter '
        'bytes=${data.length} samples=${samples.length} '
        'rms=${rms.toStringAsFixed(4)} '
        'isDetected=$isDetected isEmpty=$isEmpty',
      );
    }
  }

  int _pcmChunkCounter = 0;

  void _drainVadSegments() {
    if (_isTtsPlaying) return;
    final vad = VadSingleton.instance.vad;
    if (vad == null) return;
    while (!vad.isEmpty()) {
      final seg = vad.front();
      vad.pop();
      final samples = seg.samples;
      final seq = ++_moveSegmentSeq;
      final durationSec = samples.length / 16000.0;
      double sumSq = 0;
      for (final s in samples) {
        sumSq += s * s;
      }
      final rms = samples.isNotEmpty ? sqrt(sumSq / samples.length) : 0.0;
      const silenceThreshold = 0.01;
      int headSilent = 0;
      for (final s in samples) {
        if (s.abs() < silenceThreshold) {
          headSilent++;
        } else {
          break;
        }
      }
      int tailSilent = 0;
      for (int i = samples.length - 1; i >= 0; i--) {
        if (samples[i].abs() < silenceThreshold) {
          tailSilent++;
        } else {
          break;
        }
      }
      log(
        '📦 [VAD#$seq] 段长 ${durationSec.toStringAsFixed(2)}s (${samples.length}样本), '
        'RMS ${rms.toStringAsFixed(4)}, '
        '头静音 ${(headSilent / 16).toStringAsFixed(0)}ms, '
        '尾静音 ${(tailSilent / 16).toStringAsFixed(0)}ms',
      );
      _recognizeAndSave(samples);
    }
  }

  void _playSuccess() {
    _sfxPlayer.play(AssetSource('sounds/success.mp3'));
  }

  void _playFailure() {
    _sfxPlayer.play(AssetSource('sounds/failure.wav'));
  }

  Future<void> _playTtsFeedback(String item, String location) async {
    if (!_ttsEnabled) return;
    setState(() => _isTtsPlaying = true);
    VadSingleton.instance.vad?.clear();
    try {
      final text = _buildTtsText(item, location);
      await TtsSingleton.instance.speak(text);
      await Future.delayed(const Duration(milliseconds: 200));
    } catch (e) {
      log('❌ [TTS] 播报失败，降级音效: $e');
      _playSuccess();
    } finally {
      if (mounted) setState(() => _isTtsPlaying = false);
    }
  }

  String _buildTtsText(String item, String location) {
    final cleanItem = item.replaceAll(RegExp(r'[^\u4e00-\u9fa5a-zA-Z0-9]'), '');
    final cleanLoc = location.replaceAll(
      RegExp(r'[^\u4e00-\u9fa5a-zA-Z0-9]'),
      '',
    );
    return '已保存$cleanItem到$cleanLoc';
  }

  Future<void> _recognizeAndSave(Float32List samples) async {
    if (_isTtsPlaying) {
      log('🔇 [搬家模式] TTS 播放中，丢弃残余段');
      return;
    }
    setState(() {
      _isProcessing = true;
      _statusText = '正在识别...';
    });
    try {
      if (!_recognizerManager.isReady) {
        log('⚠️ [搬家模式] 识别器未就绪，等待加载后转写本段');
        final ok = await RecognizerSingleton.instance.initialize();
        if (!ok || !_recognizerManager.isReady) {
          log('⚠️ [搬家模式] 识别器加载失败，跳过本段');
          setState(() {
            _isProcessing = false;
            _statusText = '识别器未就绪';
          });
          return;
        }
      }
      RecognitionActivity.begin();
      final String rawText;
      try {
        rawText = await _recognizerManager.transcribe(samples);
      } finally {
        RecognitionActivity.end();
      }
      log('🎤 [搬家模式] 识别结果: "$rawText"');
      if (rawText.isEmpty) {
        setState(() {
          _isProcessing = false;
          _statusText = '(未听到，继续说...)';
        });
        _playFailure();
        return;
      }
      final processed = (await ContextCorrector.instance.correct(
        widget.processor.process(rawText, removeSpaces: false),
      )).text;
      if (_isUndoCommand(processed)) {
        await _handleUndoCommand();
        return;
      }
      final splitRes = ItemSplitter.detect(processed, lenient: true);
      if (splitRes == null) {
        log('⚠️ [搬家模式] 智能分割失败: "$processed"');
        setState(() {
          _isProcessing = false;
          _statusText = '没分出物品+位置: $processed';
        });
        _playFailure();
        _showSplitErrorBar(processed);
        return;
      }
      final id = await widget.dbHelper.insertItemReturningId(
        splitRes.item,
        splitRes.location,
      );
      setState(() {
        _recentSaves.add(
          _MoveSaveRecord(
            id: id,
            item: splitRes.item,
            location: splitRes.location,
            timeLabel: '刚刚',
            savedAt: DateTime.now(),
          ),
        );
        if (_recentSaves.length > 5) {
          _recentSaves.removeAt(0);
        }
        _moveSavedCount++;
        _isProcessing = false;
        _statusText = '已保存 $_moveSavedCount 条';
      });
      _playSuccess();
      if (TtsSingleton.instance.isReady) {
        await _playTtsFeedback(splitRes.item, splitRes.location);
      } else {
        _playSuccess();
      }
      log('📝 [搬家模式] 已保存: ${splitRes.item} → ${splitRes.location} (id=$id)');
    } catch (e) {
      log('❌ [搬家模式] 识别保存失败: $e');
      setState(() {
        _isProcessing = false;
        _statusText = '识别失败：$e';
      });
      _playFailure();
    }
  }

  Future<void> _undoSave(int id) async {
    await widget.dbHelper.deleteItemById(id);
    setState(() {
      _recentSaves.removeWhere((r) => r.id == id);
      _moveSavedCount--;
      _statusText = '已撤销，本场共 $_moveSavedCount 条';
    });
    log('↩️ [搬家模式] 已撤销 id=$id');
  }

  Future<void> _undoLastManually() async {
    if (_recentSaves.isEmpty) return;
    _vibrate(duration: 40, amplitude: 80);
    await _undoSave(_recentSaves.last.id);
  }

  Future<void> _speakRaw(String text) async {
    if (!TtsSingleton.instance.isReady) {
      _playFailure();
      return;
    }
    setState(() => _isTtsPlaying = true);
    VadSingleton.instance.vad?.clear();
    try {
      await TtsSingleton.instance.speak(text);
      await Future.delayed(const Duration(milliseconds: 200));
    } catch (e) {
      log('❌ [TTS] 撤销播报失败，降级音效: $e');
      _playFailure();
    } finally {
      if (mounted) setState(() => _isTtsPlaying = false);
    }
  }

  bool _isUndoCommand(String text) {
    final clean = text.replaceAll(RegExp(r'[^\u4e00-\u9fa5]'), '').trim();
    if (clean.isEmpty || clean.length > _kUndoMaxTextLen) return false;
    if (_kUndoKeywords.contains(clean)) return true;
    for (final kw in _kUndoKeywords) {
      if (clean.contains(kw)) return true;
    }
    return false;
  }

  Future<void> _handleUndoCommand() async {
    if (_recentSaves.isEmpty) {
      log('🚫 [搬家模式] 撤销命令但无记录可撤');
      setState(() {
        _isProcessing = false;
        _statusText = '没有可撤销的记录';
      });
      await _speakRaw('没有可撤销的记录');
      return;
    }
    final last = _recentSaves.last;
    final age = DateTime.now().difference(last.savedAt);
    if (age.inSeconds > _kUndoWindowSeconds) {
      log('⏰ [搬家模式] 撤销命令但上一条已超时（${age.inSeconds}s）');
      setState(() {
        _isProcessing = false;
        _statusText = '上一条已超时，无法撤销';
      });
      await _speakRaw('上一条已超时，无法撤销');
      return;
    }
    log(
      '↩️ [搬家模式] 语音撤销：${last.item} → ${last.location} (id=${last.id}, ${age.inSeconds}s 前)',
    );
    await _undoSave(last.id);
    setState(() {
      _isProcessing = false;
      _statusText = '已撤销，本场共 $_moveSavedCount 条';
    });
    await _speakRaw('已撤销');
  }

  void _showSplitErrorBar(String rawText) {
    if (!mounted) return;
    _splitErrorTimer?.cancel();
    _splitErrorSeq++;
    setState(() {
      _moveSplitError = rawText;
    });
    _splitErrorTimer = Timer(const Duration(seconds: 8), () {
      if (mounted) _hideSplitErrorBar();
    });
  }

  void _hideSplitErrorBar() {
    _splitErrorTimer?.cancel();
    _splitErrorTimer = null;
    if (mounted) {
      setState(() {
        _moveSplitError = null;
      });
    }
  }

  Future<void> _handleManualSaveSplitError() async {
    final rawText = _moveSplitError;
    if (rawText == null) return;
    _hideSplitErrorBar();
    final id = await widget.dbHelper.insertItemReturningId(rawText, '');
    setState(() {
      _recentSaves.add(
        _MoveSaveRecord(
          id: id,
          item: rawText,
          location: '（未指定位置）',
          timeLabel: '刚刚',
          savedAt: DateTime.now(),
        ),
      );
      if (_recentSaves.length > 5) {
        _recentSaves.removeAt(0);
      }
      _moveSavedCount++;
      _statusText = '已保存 $_moveSavedCount 条';
    });
    _playSuccess();
    log('📝 [搬家模式] 手动保存（无位置）: $rawText');
  }

  Future<void> _exitMoveMode() async {
    if (!_isMoveMode) return;
    log('🚪 [搬家模式] 退出中...');
    try {
      await _moveStreamSub?.cancel();
      _moveStreamSub = null;
      await _audioRecorder.stop();
      VadSingleton.instance.vad?.flush();
      _drainVadSegments();
      VadSingleton.instance.dispose();
      ScaffoldMessenger.of(context).clearSnackBars();
      _idleDimTimer?.cancel();
      _idleDimTimer = null;
      if (_isDimmed) _isDimmed = false;
      _splitErrorTimer?.cancel();
      _splitErrorTimer = null;
      _moveSplitError = null;
      try {
        await WakelockPlus.disable();
      } catch (e) {
        log("搬家模式禁用 Wakelock 失败: $e");
      }
      setState(() {
        _isMoveMode = false;
        _isListening = false;
        _isProcessing = false;
        _recentSaves.clear();
        _statusText = _moveSavedCount > 0
            ? '搬家模式结束，本场共保存 $_moveSavedCount 条'
            : '搬家模式结束';
      });
      log('✅ [搬家模式] 已退出');
    } catch (e) {
      log('❌ [搬家模式] 退出失败: $e');
      setState(() => _statusText = '退出失败：$e');
    }
  }

  void _startIdleDimTimer() {
    _idleDimTimer?.cancel();
    _idleDimTimer = Timer(_kDimDelay, () {
      if (mounted && _isMoveMode) {
        setState(() => _isDimmed = true);
      }
    });
  }

  void _onUserInteract(PointerDownEvent _) {
    if (!_isMoveMode) return;
    if (_isDimmed) {
      setState(() => _isDimmed = false);
    }
    _startIdleDimTimer();
  }

  Color _moveButtonColor(AppThemeExtension ext) {
    if (_isProcessing) return ext.fabProcessing;
    final isSpeaking = VadSingleton.instance.vad?.isDetected() ?? false;
    return isSpeaking ? ext.fabRecording : ext.fabReady;
  }

  Widget _moveButtonChild(AppThemeExtension ext) {
    if (_isProcessing) {
      return SizedBox(
        width: 45,
        height: 45,
        child: CircularProgressIndicator(
          color: ext.fabContentColor,
          strokeWidth: 4,
        ),
      );
    }
    final isSpeaking = VadSingleton.instance.vad?.isDetected() ?? false;
    return Icon(
      isSpeaking ? Icons.fiber_manual_record : Icons.mic_none,
      color: ext.fabContentColor,
      size: 55,
    );
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    widget.onStateChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);

    if (_isInitializing) {
      return const SizedBox.shrink();
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onUserInteract,
      child: Stack(
        children: [
          Scaffold(
            backgroundColor: ext.scaffoldBackground,
            body: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24.0),
                      child: Column(
                        children: [
                          const SizedBox(height: 40),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.local_shipping,
                                  size: 20,
                                  color: ext.primary,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '搬家模式',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: ext.textPrimary,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '· 持续录音',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: ext.textSecondary,
                                  ),
                                ),
                                const Spacer(),
                                if (ext.isNeumorphic)
                                  NeuSwitch(
                                    value: _isMoveMode,
                                    onChanged: (v) =>
                                        v ? _enterMoveMode() : _exitMoveMode(),
                                  )
                                else
                                  Switch(
                                    value: _isMoveMode,
                                    activeThumbColor: ext.primary,
                                    onChanged: (v) =>
                                        v ? _enterMoveMode() : _exitMoveMode(),
                                  ),
                              ],
                            ),
                          ),
                          if (_isMoveMode)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 4,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.volume_up,
                                    size: 20,
                                    color: ext.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '语音播报',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: ext.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '· 保存后朗读',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: ext.textSecondary,
                                    ),
                                  ),
                                  const Spacer(),
                                  if (ext.isNeumorphic)
                                    NeuSwitch(
                                      value: _ttsEnabled,
                                      onChanged: (v) async {
                                        setState(() => _ttsEnabled = v);
                                        final prefs =
                                            await SharedPreferences.getInstance();
                                        await prefs.setBool(
                                          'move_mode_tts_enabled',
                                          v,
                                        );
                                      },
                                    )
                                  else
                                    Switch(
                                      value: _ttsEnabled,
                                      activeThumbColor: ext.primary,
                                      onChanged: (v) async {
                                        setState(() => _ttsEnabled = v);
                                        final prefs =
                                            await SharedPreferences.getInstance();
                                        await prefs.setBool(
                                          'move_mode_tts_enabled',
                                          v,
                                        );
                                      },
                                    ),
                                ],
                              ),
                            ),
                          if (_isMoveMode) ...[
                            const _MicPulseIndicator(),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 4,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.inventory,
                                    size: 18,
                                    color: ext.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '已保存 $_moveSavedCount 条',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: ext.textPrimary,
                                    ),
                                  ),
                                  const Spacer(),
                                  if (_isProcessing)
                                    const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                          if (!_isMoveMode) ...[
                            const SizedBox(height: 120),
                            _buildModernField(
                              controller: _itemController,
                              hint: "物品名称",
                              icon: Icons.inventory_2_rounded,
                              accentColor: ext.primary,
                            ),
                            const SizedBox(height: 40),
                            _buildModernField(
                              controller: _locationController,
                              hint: "存放位置",
                              icon: Icons.place_rounded,
                              accentColor: ext.warningText,
                            ),
                          ],
                          if (_isMoveMode)
                            Text(
                              _statusText,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w500,
                                color: ext.textSecondary,
                              ),
                            ),
                          if (_isMoveMode) ...[
                            if (_recentSaves.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 32,
                                  horizontal: 16,
                                ),
                                child: Text(
                                  '说一句话试试，比如"钥匙放在抽屉"',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: ext.textSecondary,
                                  ),
                                ),
                              )
                            else
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    for (final record in _recentSaves.reversed)
                                      _buildRecentSaveCard(record, ext),
                                  ],
                                ),
                              ),
                            const SizedBox(height: 120),
                          ] else
                            const SizedBox(height: 140),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (_isMoveMode && _isDimmed)
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: _kDimOpacity),
                ),
              ),
            ),
          if (_isMoveMode && _moveSplitError != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 100,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24.0),
                  child: Dismissible(
                    key: ValueKey('split_error_$_splitErrorSeq'),
                    direction: DismissDirection.endToStart,
                    onDismissed: (_) => _hideSplitErrorBar(),
                    background: Container(
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 20),
                      child: const Icon(
                        Icons.delete_sweep,
                        color: Colors.white54,
                      ),
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: ext.primaryDark,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.3),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '没分出物品+位置: "$_moveSplitError"',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: _handleManualSaveSplitError,
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            child: const Text(
                              '手动保存',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (_isMoveMode)
            Positioned(
              left: 0,
              right: 0,
              bottom: 12,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24.0),
                  child: SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: ElevatedButton.icon(
                      onPressed: _recentSaves.isEmpty
                          ? null
                          : _undoLastManually,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: ext.warningText,
                        foregroundColor: ext.textOnPrimary,
                        disabledBackgroundColor: ext.warningText.withValues(
                          alpha: 0.35,
                        ),
                        disabledForegroundColor: ext.textOnPrimary.withValues(
                          alpha: 0.6,
                        ),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      icon: const Icon(Icons.undo),
                      label: const Text(
                        '撤销最近',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildModernField({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    required Color accentColor,
  }) {
    final ext = AppThemeExtension.of(context);
    final field = TextField(
      controller: controller,
      style: TextStyle(color: ext.textPrimary),
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _saveData(),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: ext.textHint),
        prefixIcon: Icon(icon, color: accentColor),
        border: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(
          vertical: 18,
          horizontal: 20,
        ),
      ),
    );
    return ext.isNeumorphic
        ? NeuInset(radius: 16, child: field)
        : Container(
            decoration: BoxDecoration(
              color: ext.cardBackground,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: ext.textPrimary.withValues(alpha: 0.03),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: field,
          );
  }

  Widget _buildRecentSaveCard(_MoveSaveRecord record, AppThemeExtension ext) {
    return Container(
      key: ValueKey('move_save_${record.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: ext.cardBackground,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '📍 ',
                  style: TextStyle(fontSize: 14, color: ext.textPrimary),
                ),
                Expanded(
                  child: RichText(
                    text: TextSpan(
                      style: DefaultTextStyle.of(
                        context,
                      ).style.copyWith(fontSize: 14, color: ext.textPrimary),
                      children: [
                        TextSpan(
                          text: record.item,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: ext.textPrimary,
                          ),
                        ),
                        TextSpan(
                          text: ' → ',
                          style: TextStyle(color: ext.textSecondary),
                        ),
                        TextSpan(
                          text: record.location,
                          style: TextStyle(color: ext.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                record.timeLabel,
                style: TextStyle(fontSize: 11, color: ext.textSecondary),
              ),
              const SizedBox(height: 4),
              GestureDetector(
                onTap: () => _undoSave(record.id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  child: Text(
                    '撤销',
                    style: TextStyle(
                      fontSize: 13,
                      color: ext.textSecondary,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MoveSaveRecord {
  final int id;
  final String item;
  final String location;
  final String timeLabel;
  final DateTime savedAt;

  _MoveSaveRecord({
    required this.id,
    required this.item,
    required this.location,
    required this.timeLabel,
    required this.savedAt,
  });
}

class _MicPulseIndicator extends StatefulWidget {
  const _MicPulseIndicator();

  @override
  State<_MicPulseIndicator> createState() => _MicPulseIndicatorState();
}

class _MicPulseIndicatorState extends State<_MicPulseIndicator>
    with SingleTickerProviderStateMixin {
  Timer? _t;
  bool _speaking = false;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 150), (_) {
      final det = VadSingleton.instance.vad?.isDetected() ?? false;
      if (det != _speaking && mounted) {
        setState(() => _speaking = det);
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _t = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    final color = _speaking ? ext.fabRecording : ext.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          AnimatedScale(
            scale: _speaking ? 1.35 : 1.0,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeInOut,
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                boxShadow: _speaking
                    ? [
                        BoxShadow(
                          color: color.withValues(alpha: 0.45),
                          blurRadius: 8,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _speaking ? '正在听...' : '请说出 物品+位置',
            style: TextStyle(
              fontSize: 13,
              color: ext.textSecondary,
              fontWeight: _speaking ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }
}
