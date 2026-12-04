import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;
import '../vad_singleton.dart';
import '../utils/quick_record_auto_stop.dart';
import 'package:intl/intl.dart';
import '../db_helper.dart';
import '../utils/checklist_edit.dart'
    show
        checklistAdjustedValue,
        insertChecklistAtCursor,
        removeEmptyChecklistLines,
        toggleChecklistLine;
import '../online_asr/online_asr_upgrade.dart';
import '../text_processor.dart';
import '../list_extractor.dart';
import 'package:path_provider/path_provider.dart';
import 'package:audioplayers/audioplayers.dart';
import '../recognizer_singleton.dart';
import '../widgets/blur_loading_overlay.dart';
import '../widgets/hotword_promotion.dart';
import '../widgets/swipe_dismiss_card.dart';
import '../widgets/checklist_widget.dart';
import '../widgets/neu_widgets.dart';
import 'package:url_launcher/url_launcher.dart';
import '../ai_app_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:external_app_launcher/external_app_launcher.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../models/time_entity.dart';
import '../widgets/time_aware_text.dart';
import '../widgets/full_width_animated_size.dart';
import '../widgets/calendar_confirm_sheet.dart';
import '../utils/dart_chrono_parser.dart';
import '../utils/calendar_default_alarm.dart';
import '../utils/calendar_event_actions.dart';
import '../utils/calendar_helper.dart';
import 'package:file_picker/file_picker.dart';
import '../app_logger.dart';
import 'package:persistent_user_dir_access_android/persistent_user_dir_access_android.dart';
import '../utils/diary_markdown_export.dart';
import '../utils/query_detector.dart';
import '../utils/big_bang_search.dart';
import '../utils/recognition_activity.dart';
import '../utils/recording_input.dart';
import '../utils/speech_text_cleaner.dart';
import '../utils/item_splitter.dart';
import '../utils/correction_learner.dart';
import '../overlay/widgets/big_bang_layer.dart';
import '../overlay/widgets/overlay_image_preview.dart';
import '../overlay/overlay_constants.dart';
import 'correction/context_corrector.dart';
import 'correction/pair_context.dart';
import '../utils/diary_tag.dart';
import '../utils/diary_sync_bridge.dart';
import '../utils/note_lock_auth.dart';
import '../utils/note_lock_settings.dart';
import '../utils/note_unlock_session.dart';
import '../utils/quick_record_exit_policy.dart';
import '../utils/waveform_extractor.dart';
import '../utils/text_measure.dart';
import '../widgets/item_transfer_widget.dart';
import '../widgets/location_answer_widget.dart';
import '../widgets/diary_play_bar.dart';
import '../theme/app_theme_extension.dart';
import '../sync/cloud_sync_service.dart';
import '../utils/share_image_settings.dart';
import '../share_image/share_image_data.dart';
import '../share_image/share_image_card.dart';
import '../share_image/share_image_preview.dart';

const int kDiaryShortTextMax = 15;

const int kDiaryCollapseMaxLines = 5;

const Duration kDiaryExpandAnimDuration = Duration(milliseconds: 250);

const int kLongRecordingThresholdSec = 60;

class _QueryAnswer {
  final String itemName;
  final List<Map<String, dynamic>> matches;

  _QueryAnswer({required this.itemName, required this.matches});
}

typedef PlaybackState = ({
  int? id,
  Duration position,
  Duration duration,
  bool playing,
});

extension PlaybackStateCopy on PlaybackState {
  PlaybackState copyWith({
    int? id,
    Duration? position,
    Duration? duration,
    bool? playing,
  }) => (
    id: id ?? this.id,
    position: position ?? this.position,
    duration: duration ?? this.duration,
    playing: playing ?? this.playing,
  );
}

const PlaybackState _idlePlayback = (
  id: null,
  position: Duration.zero,
  duration: Duration.zero,
  playing: false,
);

class DiaryTab extends StatefulWidget {
  final DbHelper dbHelper;
  final TextProcessor processor;
  final VoidCallback? onStateChanged;
  final Function(bool show, {String? message})? onLoadingChanged;
  final void Function(String keyword)? onJumpToSearch;

  const DiaryTab({
    super.key,
    required this.dbHelper,
    required this.processor,
    this.onStateChanged,
    this.onLoadingChanged,
    this.onJumpToSearch,
  });

  @override
  State<DiaryTab> createState() => DiaryTabState();
}

class DiaryTabState extends State<DiaryTab> with WidgetsBindingObserver {
  static const _channel = MethodChannel('com.shengwuji.app/app');

  void _haptic(String type) {
    _channel.invokeMethod('performHaptic', {'type': type});
  }

  final _audioRecorder = AudioRecorder();

  final BytesBuilder _pcmBuilder = BytesBuilder();

  Timer? _muteHintTimer;

  AppLifecycleState? _lastState;
  bool _wasInBackground = false;
  DateTime? _pausedTime;

  int _lastSeenDiaryCounter = -1;

  late final CloudSyncService _cloudSyncService = CloudSyncService(
    dbHelper: widget.dbHelper,
    processor: widget.processor,
  );

  static const Duration _shortBackgroundThreshold = Duration(minutes: 10);

  FocusNode? _editFocusNode;

  final AudioPlayer _audioPlayer = AudioPlayer();
  int? _playingDiaryId;
  bool _isPlaying = false;

  StreamSubscription<Duration>? _durSub;
  StreamSubscription<void>? _completeSub;
  final ValueNotifier<PlaybackState> _playbackNotifier =
      ValueNotifier<PlaybackState>(_idlePlayback);
  final Stopwatch _playStopwatch = Stopwatch();
  Duration _basePosition = Duration.zero;
  Timer? _posTicker;

  final Map<String, List<double>> _peaksCache = {};
  final Set<String> _parsingPeaksIds = {};

  final Set<int> _expandedDiaryIds = {};

  final _recognizerManager = RecognizerSingleton.instance;

  List<double> _audioBuffer = [];
  final Set<int> _transcribingIds = <int>{};
  bool isReady = false;
  bool isListening = false;
  bool isProcessing = false;
  bool _isFirstVisible = true;
  bool _isInitializing = false;
  String statusText = "";

  bool _isWarmingUp = false;

  bool _needsWarmup = false;

  DateTime? _recordingStartTime;

  QuickRecordSilenceDetector? _autoStopDetector;

  int? _lastSilenceCountdownShown;

  bool get isSilenceCountdown => _autoStopDetector?.remainingSeconds != null;

  int _operationGeneration = 0;

  int? _recordingDurationInSeconds;

  bool _isLockedRecording = false;

  final Completer<void> _engineReadyCompleter = Completer<void>();

  bool get needsWarmup => _needsWarmup;

  bool get isLockedRecording => _isLockedRecording;

  void _updateState(VoidCallback fn) {
    if (mounted) {
      setState(fn);
      widget.onStateChanged?.call();
    }
  }

  List<Map<String, dynamic>> _diaryList = [];
  final TextEditingController _searchController = TextEditingController();

  bool _archiveView = false;
  int _diarySlideDir = 1;
  int _archivedCount = 0;

  Timer? _searchDebounce;
  static const Duration _searchDebounceDelay = Duration(milliseconds: 250);

  String? _tagFilter;
  bool _tagFilterExpanded = false;

  final TextEditingController _editController = TextEditingController();
  String _prevEditTextSnapshot = '';
  bool _isLoadingList = true;
  String? _listError;

  final Map<int, List<TimeEntity>> _timeEntitiesCache = {};

  final Set<int> _parsingDiaryIds = {};

  final Map<int, _QueryAnswer> _queryAnswerCache = {};
  final Set<int> _queryingDiaryIds = {};

  final Map<int, ItemSplitResult?> _itemSplitCache = {};
  final Set<int> _parsingItemSplitIds = {};

  Set<String> _dismissedSplits = {};

  bool _itemTransferEnabled = true;
  bool _queryAnswerEnabled = true;
  bool _swapTapLongPress = false;

  bool _noteLockEnabled = true;
  bool _notesUnlocked = false;
  bool _unlockAuthInFlight = false;
  int? _pendingUnlockReleaseId;

  final PersistentUserDirAccessAndroid _safDir =
      PersistentUserDirAccessAndroid();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      refreshList();
    });
    _loadDismissedSplits();
    _loadSmartSwitches();
    DiaryTagStyles.notifier.addListener(_onTagStylesChanged);
    DiaryTagStyles.load();

    OnlineAsrUpgrade.instance.onContentReplaced = _onOnlineContentReplaced;

    _durSub = _audioPlayer.onDurationChanged.listen((dur) {
      _playbackNotifier.value = _playbackNotifier.value.copyWith(duration: dur);
    });
    _completeSub = _audioPlayer.onPlayerComplete.listen((_) {
      _playStopwatch
        ..reset()
        ..stop();
      _basePosition = Duration.zero;
      _stopPosTicker();
      _playbackNotifier.value = _idlePlayback;
      _updateState(() {
        _isPlaying = false;
        _playingDiaryId = null;
      });
    });
  }

  void _loadDismissedSplits() async {
    _dismissedSplits = await widget.dbHelper.loadAllDismissedSplits();
    if (mounted) setState(() {});
  }

  void _onTagStylesChanged() {
    if (mounted) setState(() {});
  }

  void _loadSmartSwitches() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _itemTransferEnabled =
          prefs.getBool('diary_item_transfer_enabled') ?? true;
      _queryAnswerEnabled = prefs.getBool('diary_query_answer_enabled') ?? true;
      _swapTapLongPress =
          prefs.getBool('diary_card_swap_tap_longpress') ?? false;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    log(
      "🔍 [生命周期] 日记页状态变化: $_lastState → $state, isReady=$isReady, _wasInBackground=$_wasInBackground",
    );

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _wasInBackground = true;
      _pausedTime = DateTime.now();
      log("日记页：进入后台，记录时间戳: $_pausedTime");
    }

    if ((state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden) &&
        _isLockedRecording &&
        isListening &&
        !isProcessing) {
      Future.delayed(const Duration(milliseconds: 800), () async {
        if (!mounted || !isListening || isProcessing) return;
        bool? screenOn;
        try {
          screenOn = await _channel.invokeMethod<bool>('isScreenOn');
        } catch (e) {
          log("🔌 [Diary] 查询屏幕状态失败（保守起见不停录）: $e");
        }
        final lifecycle = WidgetsBinding.instance.lifecycleState;
        if (!shouldAutoStopQuickRecording(
          isLockedRecording: _isLockedRecording,
          isListening: isListening,
          isProcessing: isProcessing,
          appStillBackgrounded:
              lifecycle == AppLifecycleState.paused ||
              lifecycle == AppLifecycleState.hidden,
          screenOn: screenOn,
        )) {
          return;
        }
        log("🔌 [Diary] 快捷录音随 App 退出自动停止（后台 + 亮屏判定通过）");
        stopListening();
      });
    }

    if (_wasInBackground &&
        state == AppLifecycleState.resumed &&
        _editFocusNode != null) {
      Future.delayed(const Duration(milliseconds: 500), () {
        if (!mounted || _editFocusNode == null) return;
        final view = WidgetsBinding.instance.platformDispatcher.views.first;
        final keyboardAlreadyVisible = view.viewInsets.bottom > 0;
        if (keyboardAlreadyVisible) {
          log("⌨️ [DiaryTab] 键盘已可见（引擎层 viewInsets>0），跳过重试");
          return;
        }
        log("⌨️ [DiaryTab] 键盘未可见（引擎层 viewInsets=0），unfocus+requestFocus 重试");
        _editFocusNode!.unfocus();
        Future.delayed(const Duration(milliseconds: 100), () {
          _editFocusNode?.requestFocus();
        });
      });
    }

    if (_wasInBackground && state == AppLifecycleState.resumed) {
      _syncDiaryChangesFromOverlay();
      _pendingUnlockReleaseId = null;
      _refreshUnlockSnapshot();
    }

    if (_wasInBackground && state == AppLifecycleState.resumed && isReady) {
      final backgroundDuration = _pausedTime != null
          ? DateTime.now().difference(_pausedTime!)
          : Duration.zero;

      final isShortBackground = backgroundDuration < _shortBackgroundThreshold;

      log(
        "日记页：从后台恢复，后台时长: ${backgroundDuration.inSeconds}秒，是否短时间后台: $isShortBackground",
      );

      if (isShortBackground) {
        log("日记页：短时间后台恢复，静默预热");

        Future.delayed(const Duration(milliseconds: 50), () async {
          await _warmupEngine();
          if (mounted) {
            log("日记页：静默预热完成");
          }
        });
      } else {
        log("日记页：长时间后台恢复，显示loading并预热");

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
              "🔍 [性能检测] 日记页后台恢复预热高斯模糊loading耗时: ${stopwatch.elapsedMilliseconds}ms",
            );
            widget.onLoadingChanged?.call(false);
            _updateState(() => _needsWarmup = false);
            log("日记页：后台恢复预热完成");
          }
        });
      }

      _wasInBackground = false;
      _pausedTime = null;
    }

    _lastState = state;
  }

  Future<String> _writeWavFile(
    Uint8List pcm16Bytes, {
    int sampleRate = 16000,
  }) async {
    final dir = await getApplicationDocumentsDirectory();
    final folder = Directory(p.join(dir.path, 'diary_audio'));
    if (!folder.existsSync()) folder.createSync(recursive: true);

    final fileName =
        'diary_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.wav';
    final filePath = p.join(folder.path, fileName);

    final header = _wavHeader(pcm16Bytes.length, sampleRate, 1, 16);
    final out = BytesBuilder();
    out.add(header);
    out.add(pcm16Bytes);

    final file = File(filePath);
    await file.writeAsBytes(out.toBytes(), flush: true);
    return filePath;
  }

  Uint8List _wavHeader(
    int pcmDataLength,
    int sampleRate,
    int channels,
    int bitsPerSample,
  ) {
    final bytesPerSample = (bitsPerSample / 8).round();
    final byteRate = sampleRate * channels * bytesPerSample;
    final blockAlign = channels * bytesPerSample;
    final subchunk2Size = pcmDataLength;
    final chunkSize = 36 + subchunk2Size;

    final header = ByteData(44);
    header.setUint8(0, 'R'.codeUnitAt(0));
    header.setUint8(1, 'I'.codeUnitAt(0));
    header.setUint8(2, 'F'.codeUnitAt(0));
    header.setUint8(3, 'F'.codeUnitAt(0));
    header.setUint32(4, chunkSize, Endian.little);
    header.setUint8(8, 'W'.codeUnitAt(0));
    header.setUint8(9, 'A'.codeUnitAt(0));
    header.setUint8(10, 'V'.codeUnitAt(0));
    header.setUint8(11, 'E'.codeUnitAt(0));
    header.setUint8(12, 'f'.codeUnitAt(0));
    header.setUint8(13, 'm'.codeUnitAt(0));
    header.setUint8(14, 't'.codeUnitAt(0));
    header.setUint8(15, ' '.codeUnitAt(0));
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little);
    header.setUint16(22, channels, Endian.little);
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, byteRate, Endian.little);
    header.setUint16(32, blockAlign, Endian.little);
    header.setUint16(34, bitsPerSample, Endian.little);
    header.setUint8(36, 'd'.codeUnitAt(0));
    header.setUint8(37, 'a'.codeUnitAt(0));
    header.setUint8(38, 't'.codeUnitAt(0));
    header.setUint8(39, 'a'.codeUnitAt(0));
    header.setUint32(40, subchunk2Size, Endian.little);
    return header.buffer.asUint8List();
  }

  Future<void> _togglePlay(int id, String? path, {int? durationSec}) async {
    if (path == null) return;
    _haptic('heavy');
    try {
      if (_playingDiaryId == id && _isPlaying) {
        await _audioPlayer.pause();
        _updateState(() {
          _isPlaying = false;
        });
        _basePosition = _computedPosition;
        _playStopwatch.stop();
        _stopPosTicker();
        _playbackNotifier.value = _playbackNotifier.value.copyWith(
          position: _basePosition,
          playing: false,
        );
      } else if (_playingDiaryId == id && !_isPlaying) {
        await _audioPlayer.resume();
        _updateState(() {
          _isPlaying = true;
        });
        _playStopwatch
          ..reset()
          ..start();
        _startPosTicker();
        _playbackNotifier.value = _playbackNotifier.value.copyWith(
          playing: true,
        );
      } else {
        await _audioPlayer.stop();
        _playbackNotifier.value = (
          id: id,
          position: Duration.zero,
          duration: Duration(seconds: durationSec ?? 0),
          playing: true,
        );
        await _audioPlayer.play(DeviceFileSource(path));
        _updateState(() {
          _playingDiaryId = id;
          _isPlaying = true;
        });
        _basePosition = Duration.zero;
        _playStopwatch
          ..reset()
          ..start();
        _startPosTicker();
      }
    } catch (e) {
      log("播放失败: $e");
    }
  }

  Future<void> _seekTo(int id, Duration pos) async {
    if (_playingDiaryId != id) return;
    try {
      await _audioPlayer.seek(pos);
      _basePosition = pos;
      if (_isPlaying) {
        _playStopwatch
          ..reset()
          ..start();
      } else {
        _playStopwatch
          ..reset()
          ..stop();
      }
      _playbackNotifier.value = _playbackNotifier.value.copyWith(position: pos);
    } catch (e) {
      log("seek 失败: $e");
    }
  }

  Duration get _computedPosition => _basePosition + _playStopwatch.elapsed;

  void _startPosTicker() {
    _posTicker?.cancel();
    _posTicker = Timer.periodic(const Duration(milliseconds: 50), (_) {
      _playbackNotifier.value = _playbackNotifier.value.copyWith(
        position: _computedPosition,
      );
    });
  }

  void _stopPosTicker() {
    _posTicker?.cancel();
    _posTicker = null;
  }

  Future<void> _parsePeaks(String audioPath) async {
    if (_peaksCache.containsKey(audioPath) ||
        _parsingPeaksIds.contains(audioPath)) {
      return;
    }
    _parsingPeaksIds.add(audioPath);
    try {
      final peaks = await extractPeaks(audioPath);
      if (!mounted) return;
      setState(() {
        _peaksCache[audioPath] = peaks;
      });
    } catch (e) {
      log("波纹提取失败 path=$audioPath: $e");
      if (!mounted) return;
      setState(() {
        _peaksCache[audioPath] = const [];
      });
    } finally {
      _parsingPeaksIds.remove(audioPath);
    }
  }

  void _evictPeaks(String? audioPath) {
    if (audioPath == null || audioPath.isEmpty) return;
    _peaksCache.remove(audioPath);
    _parsingPeaksIds.remove(audioPath);
  }

  @override
  void dispose() {
    _muteHintTimer?.cancel();
    _searchDebounce?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    DiaryTagStyles.notifier.removeListener(_onTagStylesChanged);
    if (OnlineAsrUpgrade.instance.onContentReplaced ==
        _onOnlineContentReplaced) {
      OnlineAsrUpgrade.instance.onContentReplaced = null;
    }
    _audioRecorder.dispose();
    _searchController.dispose();
    _posTicker?.cancel();
    _durSub?.cancel();
    _completeSub?.cancel();
    _playbackNotifier.dispose();
    _audioPlayer.dispose();
    _editController.dispose();
    super.dispose();
  }

  Future<void> _onOnlineContentReplaced() async {
    if (!mounted) return;
    await refreshList();
  }

  Future<void> startNewTextNote() async {
    _haptic('tick');
    final newId = await widget.dbHelper.insertDiary(
      '',
      audioPath: null,
      duration: null,
    );
    DiarySyncBridge.bump();
    log("📝 [Diary] 新建空白文本笔记, id=$newId");
    await refreshList();
    if (mounted) {
      _showEditSheet(newId, '', isNewEmptyNote: true);
    }
  }

  Future<void> saveSharedTextNote(String text, {String? source}) async {
    _haptic('tick');
    final trimmedText = text.trim();
    if (trimmedText.isEmpty) {
      log("📝 [Diary] 接收到空分享文本，忽略");
      return;
    }

    final String finalContent = trimmedText;

    final newId = await widget.dbHelper.insertDiary(
      finalContent,
      audioPath: null,
      duration: null,
    );
    DiarySyncBridge.bump();
    log("📝 [Diary] 保存分享文本笔记, id=$newId, source=$source");
    await refreshList();

    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("已保存为文本笔记")));
    }
  }

  Future<void> _setRecordingFlag(bool recording) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('is_recording', recording);
      log("📝 [Diary] 录音标志: is_recording=$recording");
    } catch (e) {
      log("设置录音标志失败: $e");
    }
  }

  Future<void> refreshEngine() async {
    if (isReady && _recognizerManager.isServingLatestModel) return;

    if (_recognizerManager.isServingLatestModel) {
      _updateState(() {
        isReady = true;
      });
      if (!_engineReadyCompleter.isCompleted) {
        _engineReadyCompleter.complete();
      }
      log("📍 [Diary] 启动页已加载模型，同步状态");
      return;
    }

    if (_recognizerManager.hasEverInitialized) {
      if (!_recognizerManager.isReady ||
          !_recognizerManager.isServingLatestModel) {
        unawaited(initEngine());
      }
      return;
    }

    if (_isFirstVisible) {
      _updateState(() => _isFirstVisible = false);
    }
  }

  Future<void> _refreshUnlockSnapshot() async {
    final lockEnabled = await NoteLockSettings.isEnabled();
    final unlocked = await NoteUnlockSession.isUnlocked();
    if (mounted &&
        (lockEnabled != _noteLockEnabled || unlocked != _notesUnlocked)) {
      _updateState(() {
        _noteLockEnabled = lockEnabled;
        _notesUnlocked = unlocked;
      });
    }
  }

  bool _isLockedHidden(Map<String, dynamic> item) {
    if (!_noteLockEnabled) return false;
    if (item['is_locked'] != 1) return false;
    if (((item['content'] as String?) ?? '').trim().isEmpty) return false;
    return !_notesUnlocked;
  }

  Future<bool> _ensureNoteUnlocked() async {
    if (!_noteLockEnabled || _notesUnlocked) return true;
    if (_unlockAuthInFlight) return false;
    _unlockAuthInFlight = true;
    try {
      await NoteLockAuth.requestFromApp();
    } finally {
      _unlockAuthInFlight = false;
    }
    return false;
  }

  Future<void> onNoteUnlockResult(bool success, String reason) async {
    if (!mounted) return;
    log('🔒 [Diary] 笔记认证结果: success=$success reason=$reason');
    if (!success) {
      _pendingUnlockReleaseId = null;
      return;
    }
    await NoteUnlockSession.extend();
    final releaseId = _pendingUnlockReleaseId;
    _pendingUnlockReleaseId = null;
    if (releaseId != null) {
      await widget.dbHelper.setDiaryLocked(releaseId, false);
      DiarySyncBridge.bump();
    }
    await refreshList();
  }

  Future<void> _toggleDiaryLock(Map<String, dynamic> item) async {
    if (!_noteLockEnabled) return;
    final id = item['id'] as int;
    final locked = item['is_locked'] == 1;
    _haptic('tick');
    if (locked) {
      if (!_notesUnlocked) {
        _pendingUnlockReleaseId = id;
        await _ensureNoteUnlocked();
        return;
      }
      await widget.dbHelper.setDiaryLocked(id, false);
    } else {
      if (!await NoteLockAuth.isDeviceSecure()) {
        if (!mounted) return;
        await _showNoScreenLockDialog();
        return;
      }
      await widget.dbHelper.setDiaryLocked(id, true);
      await NoteUnlockSession.revoke();
      _notesUnlocked = false;
    }
    DiarySyncBridge.bump();
    refreshList();
  }

  Future<void> _showNoScreenLockDialog() async {
    if (!mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("未设置锁屏密码"),
        content: const Text(
          "锁定笔记需要先用锁屏密码（或指纹）保护手机，否则锁定后无法验证身份。\n\n请先在系统设置中设置锁屏密码，再回来锁定。",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("取消"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("去设置"),
          ),
        ],
      ),
    );
    if (go == true) {
      await NoteLockAuth.openSecuritySettings();
    }
  }

  Future<void> refreshList({bool clearParseCaches = true}) async {
    _noteLockEnabled = await NoteLockSettings.isEnabled();
    _notesUnlocked = await NoteUnlockSession.isUnlocked();
    final List<Map<String, dynamic>> data;
    try {
      data = await widget.dbHelper.getDiaries(
        keyword: _searchController.text,
        tag: _tagFilter,
        archived: _archiveView,
        sortByArchivedAt: true,
      );
      try {
        final archivedCount = await widget.dbHelper.countArchivedDiaries();
        if (mounted) {
          _updateState(() => _archivedCount = archivedCount);
        }
      } catch (e) {
        log('⚠️ [DiaryTab] 归档计数失败（保持旧值）: $e');
      }
    } catch (e) {
      log('❌ [DiaryTab] 读取日记失败: $e');
      if (mounted) {
        _updateState(() {
          _isLoadingList = false;
          _listError = '读取失败：$e';
        });
      }
      return;
    }

    if (mounted) {
      _updateState(() {
        _diaryList = List.from(data);
        _isLoadingList = false;
        _listError = null;
      });
    }

    if (!clearParseCaches) return;

    _timeEntitiesCache.clear();
    _queryAnswerCache.clear();
    _queryingDiaryIds.clear();
    _itemSplitCache.clear();
    _parsingItemSplitIds.clear();
    _expandedDiaryIds.clear();
  }

  void _retryLoadList() {
    _updateState(() {
      _listError = null;
      _isLoadingList = true;
    });
    refreshList();
  }

  Future<void> _pullRefreshFromCloud() async {
    log('☁️ [DiaryTab] 下拉刷新触发云同步');
    final config = await CloudSyncConfig.load();
    if (!config.isConfigured) {
      await refreshList();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('云同步未配置：设置 → 云端同步')));
      return;
    }

    final result = await _cloudSyncService.sync();
    if (!mounted) return;
    await refreshList();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.ok ? '✅ ${result.pullRefreshMessage}' : '❌ ${result.message}',
        ),
      ),
    );
  }

  Future<void> _syncDiaryChangesFromOverlay() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final counter = DiarySyncBridge.current(prefs);
      if (counter == _lastSeenDiaryCounter) return;
      _lastSeenDiaryCounter = counter;
      log('🔄 [DiaryTab] 检测到悬浮窗侧 diary 变更（counter=$counter），无感刷新列表');
      await refreshList();
    } catch (e) {
      log('⚠️ [DiaryTab] 悬浮窗变更同步检查失败: $e');
    }
  }

  Future<void> _exportDiariesToMarkdown() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      String? dirUri = prefs.getString(DiaryMarkdownExporter.exportDirPrefKey);

      if (dirUri == null) {
        dirUri = await _safDir.requestDirectoryUri();

        if (dirUri == null) {
          return;
        }

        await prefs.setString(DiaryMarkdownExporter.exportDirPrefKey, dirUri);
        log("🔍 [Diary] 导出目录已保存: $dirUri");
      }

      final outcome = await DiaryMarkdownExporter.exportPending(silent: false);
      if (mounted) {
        if (outcome.skipped) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text("导出进行中，请稍候"),
              duration: Duration(seconds: 2),
              behavior: SnackBarBehavior.floating,
            ),
          );
        } else if (outcome.successCount == 0 && outcome.failCount == 0) {
          _showNoNewDiariesDialog();
        } else {
          _showExportResultDialog(outcome.successCount, outcome.failCount);
        }
      }
    } catch (e) {
      if (mounted) {
        _showErrorDialog("导出失败", "错误详情：$e");
      }
    }
  }

  void _showExportResultDialog(int successCount, int failCount) {
    if (mounted) {
      final msg = failCount == 0
          ? "✅ 成功导出 $successCount 篇日记"
          : "⚠️ 导出 $successCount 篇成功，$failCount 篇失败";
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _showNoNewDiariesDialog() {
    if (mounted) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text("没有新日记"),
          content: const Text("所有日记都已导出，没有新日记需要导出。"),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("确定"),
            ),
          ],
        ),
      );
    }
  }

  void _showEmptyDiaryDialog() {
    if (mounted) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text("没有日记"),
          content: const Text("当前没有可导出的日记。"),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("确定"),
            ),
          ],
        ),
      );
    }
  }

  void _showErrorDialog(String title, String message) {
    if (mounted) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("确定"),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _parseTimeEntities(int diaryId, String content) async {
    if (content.trim().isEmpty) return;
    if (_parsingDiaryIds.contains(diaryId)) return;

    setState(() {
      _parsingDiaryIds.add(diaryId);
    });

    try {
      final processedText = content.replaceAll('：', '.');

      final chrono = DartChronoParser();
      final entities = await chrono.parseDateTimeEntities(processedText);

      if (mounted) {
        setState(() {
          _timeEntitiesCache[diaryId] = entities;
        });
      }
    } catch (e) {
      log('解析时间实体失败: $e');
    } finally {
      if (mounted) {
        setState(() {
          _parsingDiaryIds.remove(diaryId);
        });
      }
    }
  }

  Future<void> _parseQueryAnswer(int diaryId, String content) async {
    if (content.trim().isEmpty) return;
    if (!_queryAnswerEnabled) return;

    if (_queryAnswerCache.containsKey(diaryId) ||
        _queryingDiaryIds.contains(diaryId))
      return;

    if (ItemSplitter.cleanPunctuation(content).length > kDiaryShortTextMax) {
      return;
    }

    final query = QueryDetector.detect(content);
    if (!query.isQuery || query.itemName.isEmpty) return;

    setState(() {
      _queryingDiaryIds.add(diaryId);
    });

    try {
      final matches = await widget.dbHelper.searchItemsByName(
        query.itemName,
        limit: 10,
      );
      if (mounted) {
        setState(() {
          _queryAnswerCache[diaryId] = _QueryAnswer(
            itemName: query.itemName,
            matches: matches,
          );
        });
      }
    } catch (e) {
      log('解析查询答案失败: $e');
    } finally {
      if (mounted) {
        setState(() {
          _queryingDiaryIds.remove(diaryId);
        });
      }
    }
  }

  void _parseItemSplit(int diaryId, String content) {
    if (content.trim().isEmpty) return;
    if (_itemSplitCache.containsKey(diaryId) ||
        _parsingItemSplitIds.contains(diaryId)) {
      return;
    }

    if (!_itemTransferEnabled) return;

    if (_dismissedSplits.contains(content)) {
      _itemSplitCache[diaryId] = null;
      return;
    }

    if (ItemSplitter.cleanPunctuation(content).length > kDiaryShortTextMax) {
      return;
    }

    if (QueryDetector.detect(content).isQuery) {
      return;
    }

    _parsingItemSplitIds.add(diaryId);

    final result = ItemSplitter.detect(content);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _itemSplitCache[diaryId] = result;
        _parsingItemSplitIds.remove(diaryId);
      });
    });
  }

  Future<void> _transferToItem(
    int diaryId,
    String itemName,
    String location,
  ) async {
    await widget.dbHelper.insertItem(itemName, location);
    AppLogger.appLog('📦 [Diary] 转存物品: $itemName -> $location (来源日记#$diaryId)');

    final diaries = await widget.dbHelper.queryAllDiaries();
    final diary = diaries.firstWhere(
      (d) => d['id'] == diaryId,
      orElse: () => <String, dynamic>{},
    );
    final audioPath = diary['audio_path'] as String?;
    final imagePath = diary['image_path'] as String?;

    await widget.dbHelper.deleteDiary(diaryId);
    DiarySyncBridge.bump();

    if (audioPath != null && audioPath.isNotEmpty) {
      try {
        final file = File(audioPath);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (e) {
        log('转存时删除录音文件失败: $e');
      }
    }
    _evictPeaks(audioPath);

    if (imagePath != null && imagePath.isNotEmpty) {
      try {
        final file = File(imagePath);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (e) {
        log('转存时删除截图附件失败: $e');
      }
    }

    _itemSplitCache.remove(diaryId);
    _queryAnswerCache.remove(diaryId);
    _timeEntitiesCache.remove(diaryId);

    _haptic('tick');

    refreshList();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已转存：$itemName → $location'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<List<String>> _collectExistingImagePaths(
    Map<String, dynamic> item,
  ) async {
    final paths = <String>[];
    final own = item['image_path'] as String?;
    if (own != null && own.isNotEmpty) paths.add(own);
    final uuid = item['sync_uuid'] as String?;
    if (uuid != null && uuid.isNotEmpty) {
      try {
        for (final row in await widget.dbHelper.getDiaryImages(uuid)) {
          final path = row['image_path'] as String?;
          if (path != null && path.isNotEmpty) paths.add(path);
        }
      } catch (e) {
        log('查询图片附件失败: $e');
      }
    }
    final existing = <String>[];
    for (final path in paths) {
      try {
        if (await File(path).exists()) existing.add(path);
      } catch (e) {
        log('检查图片附件失败（$path）: $e');
      }
    }
    return existing;
  }

  Future<void> _openDiaryImages(Map<String, dynamic> item) async {
    final existing = await _collectExistingImagePaths(item);
    if (!mounted) return;
    if (existing.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('图片文件已不存在')));
      return;
    }
    _haptic('tick');
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (routeContext) => OverlayImagePreview(
          imagePaths: existing,
          onClose: () => Navigator.of(routeContext).maybePop(),
        ),
      ),
    );
  }

  Future<void> _onItemSplitDismiss(int diaryId, String content) async {
    await widget.dbHelper.insertDismissedSplit(content);
    _dismissedSplits.add(content);
    setState(() {
      _itemSplitCache[diaryId] = null;
    });
    _haptic('tick');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('已记下，类似内容不再提示'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _openDiaryLink(Uri uri) async {
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) {
        log('⚠️ 打开链接失败（launchUrl 返回 false）: $uri');
        _showLinkOpenError(uri);
      }
    } catch (e) {
      log('⚠️ 打开链接失败: $e');
      _showLinkOpenError(uri);
    }
  }

  void _showLinkOpenError(Uri uri) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('无法打开链接：$uri'),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _handleTimeEntityTap(int diaryId, TimeEntity entity) async {
    if (entity.dateTime == null) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('无法解析时间')));
      }
      return;
    }

    final diary = _diaryList.firstWhere(
      (d) => d['id'] == diaryId,
      orElse: () => <String, dynamic>{'id': diaryId, 'content': ''},
    );

    final actionContent = CalendarHelper.buildEventTitle(
      diary['content'] ?? '',
      entity,
    );

    final defaultAlarmOn = await CalendarDefaultAlarm.defaultEnabled();
    final result = await showCalendarConfirmSheet(
      context,
      eventTitle: actionContent,
      initialTime: entity.dateTime!,
      recognizedPhrase: entity.text,
      defaultAlarmOn: defaultAlarmOn,
      onHaptic: _haptic,
    );

    if (result != null) {
      final targetTime = result.time;
      final enableAlarm = result.enableAlarm;

      if (enableAlarm) {
        final notifStatus = await Permission.notification.request();
        if (!notifStatus.isGranted) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  notifStatus.isPermanentlyDenied
                      ? '通知权限被拒绝，请在系统设置中手动开启，否则无法在通知栏停止响铃'
                      : '需要通知权限才能显示响铃通知',
                ),
                backgroundColor: AppThemeExtension.of(context).warningText,
                duration: Duration(seconds: 3),
              ),
            );
          }
          return;
        }
      }

      final status = await Permission.calendarFullAccess.request();
      if (!status.isGranted) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                status.isPermanentlyDenied
                    ? '日历权限被拒绝，请在系统设置中手动开启'
                    : '需要日历权限才能添加日程提醒',
              ),
              backgroundColor: AppThemeExtension.of(context).warningText,
              duration: Duration(seconds: 3),
            ),
          );
        }
        return;
      }

      final channel = const MethodChannel('com.shengwuji.app/app');
      try {
        final raw = await channel.invokeMethod('addCalendarEvent', {
          'timestamp': targetTime.millisecondsSinceEpoch,
          'title': actionContent,
          'enableAlarm': enableAlarm,
        });
        final code = raw is Map ? raw['code'] as String? : null;
        final eventId = raw is Map && raw['eventId'] is int
            ? raw['eventId'] as int
            : null;
        final ok = code == 'ok';

        if (ok && eventId != null) {
          int? previousEventId;
          try {
            previousEventId =
                (await widget.dbHelper.getDiaryById(
                      diaryId,
                    ))?['calendar_event_id']
                    as int?;
          } catch (e) {
            log('读取原日历事件关联失败: $e');
          }
          var associationSaved = false;
          try {
            await widget.dbHelper.setDiaryCalendarEventId(diaryId, eventId);
            associationSaved = true;
          } catch (e) {
            log('回填日历事件关联失败: $e');
          }
          if (associationSaved &&
              previousEventId != null &&
              previousEventId != eventId) {
            await CalendarEventActions.deleteCalendarEvent(previousEventId);
          }
        }

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                ok
                    ? (enableAlarm ? '日程已成功添加到系统日历' : '日程已添加到系统日历（无响铃）')
                    : code == 'no_calendar_account'
                    ? '手机上没有可用的日历，请检查系统日历应用是否被卸载或停用'
                    : code == 'permission_denied'
                    ? '添加日历事件失败，请检查日历权限'
                    : '添加日历事件失败',
              ),
              backgroundColor: ok
                  ? AppThemeExtension.of(context).positiveText
                  : AppThemeExtension.of(context).dangerAccent,
              duration: Duration(seconds: 3),
            ),
          );
        }
      } catch (e) {
        log('添加日历事件失败: $e');
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('添加日历事件失败')));
        }
      }
    }
  }

  Future<void> initEngine() async {
    log(
      "🔍 [Diary] initEngine: 入口, isReady=$isReady, isProcessing=$isProcessing",
    );
    if (isReady && _recognizerManager.isServingLatestModel) return;

    if (await Permission.microphone.request().isGranted) {
      final success = await _recognizerManager.initialize();
      log("🔍 [Diary] initEngine: 初始化结果, success=$success");

      if (mounted) {
        _updateState(() {
          isReady = success;
          statusText = success ? "" : "⚠️ 请先在设置导入模型";
        });
      }

      if (success && !_engineReadyCompleter.isCompleted) {
        _engineReadyCompleter.complete();
      }
    } else {
      if (mounted) {
        _updateState(() => statusText = "⚠️ 需要麦克风权限");
      }
    }
  }

  Future<void> _warmupEngine() async {
    if (!_recognizerManager.isReady) return;

    try {
      await _recognizerManager.warmup();

      log("日记引擎预热完成");
    } catch (e) {
      log("日记引擎预热失败: $e");
    }
  }

  Future<void> startListening({bool lockedMode = false}) async {
    final myGeneration = ++_operationGeneration;
    log(
      "🔍 [Diary] startListening: 入口, generation=$myGeneration, isProcessing=$isProcessing, isReady=$isReady, isListening=$isListening",
    );

    if (isProcessing) {
      log("🔍 [Diary] startListening: 正在处理中，忽略");
      return;
    }

    if (_transcribingIds.isNotEmpty) {
      log("🔍 [Diary] startListening: 转写进行中（ids=$_transcribingIds），忽略");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('正在转写上一条录音，请稍后再试'),
            duration: Duration(seconds: 2),
          ),
        );
      }
      return;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      if (prefs.getBool('is_recording') == true) {
        log("🔍 [Diary] startListening: 悬浮窗正在录音，拒绝开新录音（麦克风互斥）");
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
      log("🔍 [Diary] startListening: 读取悬浮窗录音状态失败（不阻塞本次录音）: $e");
    }

    if (lockedMode) {
      _isLockedRecording = true;
      try {
        await WakelockPlus.enable();
      } catch (e) {
        log("启用 Wakelock 失败: $e");
      }
      try {
        await _channel.invokeMethod('muteMedia');
        await _showMuteHintIfNeeded();
      } catch (e) {
        log("静音媒体失败: $e");
      }
    }

    await _setRecordingFlag(true);

    if (!isReady && !RecognizerSingleton.hasModel) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text("⚠️ 请先在设置中导入语音识别模型")));
      }
      if (lockedMode) {
        _isLockedRecording = false;
        try {
          await WakelockPlus.disable();
        } catch (e) {
          log("禁用 Wakelock 失败: $e");
        }
      }
      return;
    }

    if (myGeneration != _operationGeneration || isProcessing) {
      log(
        "🔍 [Diary] startListening: 权限授予后发现状态已变（generation=$myGeneration→$_operationGeneration, isProcessing=$isProcessing），放弃录音",
      );
      if (lockedMode) {
        _isLockedRecording = false;
        try {
          await WakelockPlus.disable();
        } catch (e) {
          log("禁用 Wakelock 失败: $e");
        }
      }
      return;
    }

    if (!lockedMode) {
      _haptic('click');
    }
    _audioBuffer.clear();
    _pcmBuilder.clear();

    _recordingStartTime = DateTime.now();
    _lastSilenceCountdownShown = null;

    if (lockedMode) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.reload();
        final autoStopCfg = QuickRecordAutoStopConfig.fromPrefs(prefs);
        if (autoStopCfg.enabled) {
          _autoStopDetector = QuickRecordSilenceDetector(
            config: autoStopCfg,
            onSilence: () {
              log(
                "🔇 [Diary] 静音超 ${autoStopCfg.silenceSeconds}s（说过话后），自动停止并转写",
              );
              stopListening();
            },
          );
          unawaited(_autoStopDetector!.ensureInitialized());
          log("🔇 [Diary] 说完自动停止已启用（静音 ${autoStopCfg.silenceSeconds}s）");
        }
      } catch (e) {
        log("🔍 [Diary] 读取说完自动停止配置失败（本次不启用）: $e");
      }
    }

    final stream = await _audioRecorder.startStream(
      await buildRecordingConfig(recorder: _audioRecorder, channel: _channel),
    );
    _updateState(() {
      isListening = true;
      statusText = "正在聆听...";
    });
    stream.listen((data) {
      final chunk = Uint8List.fromList(data);
      _pcmBuilder.add(chunk);
      _audioBuffer.addAll(_convertBytesToFloat32(chunk));
      _autoStopDetector?.feedPcm16(chunk);
      final countdown = _autoStopDetector?.remainingSeconds;
      if (countdown != _lastSilenceCountdownShown) {
        _lastSilenceCountdownShown = countdown;
        _updateState(() {
          statusText = countdown != null ? "$countdown 秒后自动停止" : "正在聆听...";
        });
      }
    });

    try {
      await RecognizerSingleton.preloadModelPath();
      unawaited(
        RecognizerSingleton.instance
            .initialize()
            .then((ok) {
              log(
                ok
                    ? '✅ [Diary] 识别 worker 已就绪(录音期间并行预热)'
                    : '⚠️ [Diary] 识别 worker 预热失败(停止转写时再兜底)',
              );
            })
            .catchError((Object e) {
              log('⚠️ [Diary] 识别 worker 预热异常(停止转写时再兜底): $e');
            }),
      );
    } catch (e) {
      log("🔍 [Diary] 模型路径预加载失败(不中断录音): $e");
    }
  }

  void stopListening() async {
    _operationGeneration++;
    log(
      "🔍 [Diary] stopListening: 入口, generation=$_operationGeneration, isProcessing=$isProcessing, _recordingStartTime=$_recordingStartTime",
    );

    _autoStopDetector?.dispose();
    _autoStopDetector = null;

    await _setRecordingFlag(false);

    if (_isLockedRecording) {
      _muteHintTimer?.cancel();
      _muteHintTimer = null;
      try {
        await WakelockPlus.disable();
      } catch (e) {
        log("禁用 Wakelock 失败: $e");
      }
      try {
        await _channel.invokeMethod('restoreMedia');
      } catch (e) {
        log("恢复媒体音量失败: $e");
      }
      _isLockedRecording = false;
    }

    if (isProcessing) return;

    if (_recordingStartTime == null) {
      log(
        "🔍 [Diary] stopListening: 录音从未开始（_recordingStartTime=null），跳过模型加载，重置状态",
      );
      _updateState(() {
        isProcessing = false;
        isListening = false;
        statusText = "";
      });
      return;
    }

    final recordingDuration = _recordingStartTime != null
        ? DateTime.now().difference(_recordingStartTime!)
        : Duration.zero;
    final bool isLongRecording = recordingDuration.inSeconds >= 30;

    _recordingDurationInSeconds = recordingDuration.inSeconds;

    log("录音时长: ${recordingDuration.inSeconds}秒, 是否长语音: $isLongRecording");

    _updateState(() {
      isListening = false;
      isProcessing = true;
      statusText = "生成日记中...";
    });

    try {
      await _audioRecorder.stop();
      await Future.delayed(const Duration(milliseconds: 50));
    } catch (e) {
      log("停止录音失败: $e");
    }

    int? pendingDiaryId;
    try {
      final pcmBytes = _pcmBuilder.toBytes();
      if (pcmBytes.isNotEmpty) {
        final wavPath = await _writeWavFile(
          Uint8List.fromList(pcmBytes),
          sampleRate: 16000,
        );
        pendingDiaryId = await widget.dbHelper.insertDiary(
          '',
          audioPath: wavPath,
          duration: _recordingDurationInSeconds,
        );
        DiarySyncBridge.bump();
        AppLogger.appLog('💾 [Diary] 占位入库 id=$pendingDiaryId wav=$wavPath');
      }
    } catch (e) {
      log('阶段2.5 落盘失败: $e');
      AppLogger.appLog('❌ [Diary] 占位落盘失败: $e');
    }
    if (pendingDiaryId != null) {
      _transcribingIds.add(pendingDiaryId);
      if (mounted) await refreshList();
    }

    if (isLongRecording) {
      await Future.delayed(const Duration(milliseconds: 1500));
    } else {
      await Future.delayed(const Duration(milliseconds: 800));
    }

    if (mounted) {
      _updateState(() {
        isProcessing = false;
        statusText = "识别中...";
      });
    }
    await Future.delayed(const Duration(milliseconds: 100));

    try {
      if (!isReady || !_recognizerManager.isReady) {
        await initEngine();
        if (!isReady) {
          if (_isLockedRecording) {
            _isLockedRecording = false;
            try {
              await WakelockPlus.disable();
            } catch (e) {
              log("禁用 Wakelock 失败: $e");
            }
          }
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text("⚠️ 模型加载失败，请检查设置")));
          }
          _updateState(() {
            isProcessing = false;
            statusText = "录音已停止";
          });
          await _finishTranscribing(pendingDiaryId);
          return;
        }
      }

      await _engineReadyCompleter.future;
    } catch (e) {
      log("模型加载阶段出错: $e");
      if (_isLockedRecording) {
        _isLockedRecording = false;
        try {
          await WakelockPlus.disable();
        } catch (e) {
          log("禁用 Wakelock 失败: $e");
        }
      }
      _updateState(() {
        isProcessing = false;
        statusText = "录音已停止";
      });
      await _finishTranscribing(pendingDiaryId);
      return;
    }

    await _processRecognition(diaryId: pendingDiaryId);

    await _finishTranscribing(pendingDiaryId);
    if (mounted) {
      _updateState(() {
        statusText = "";
      });
    }

    unawaited(OnlineAsrUpgrade.instance.processPendingQueue());

    if (!isLongRecording && mounted) {
      await Future.delayed(const Duration(milliseconds: 50));
      _haptic('click');
    }
  }

  Future<void> _finishTranscribing(int? diaryId) async {
    if (mounted) {
      await refreshList();
    }
    if (diaryId == null) return;
    _transcribingIds.remove(diaryId);
    if (mounted) setState(() {});
  }

  Future<void> _processRecognition({int? diaryId}) async {
    RecognitionActivity.begin();
    try {
      final rawText = await _recognizeLong();
      if (rawText.isNotEmpty) {
        await _processRecognizedText(rawText, diaryId: diaryId);
      } else {
        AppLogger.appLog('ℹ️ [Diary] 识别为空, 保留占位（diaryId=$diaryId）');
      }
    } catch (e) {
      log("日记识别出错: $e");
      AppLogger.appLog('❌ [Diary] 识别出错: $e');
    } finally {
      RecognitionActivity.end();
      _audioBuffer.clear();
      _pcmBuilder.clear();
    }
  }

  Future<String> _recognizeLong() async {
    final int durationSec = _recordingDurationInSeconds ?? 0;
    if (_audioBuffer.isEmpty) return '';
    final samples = Float32List.fromList(_audioBuffer);
    return _recognizeSamplesAutoRoute(samples, durationSec: durationSec);
  }

  Future<String> _recognizeSamplesAutoRoute(
    Float32List samples, {
    required int durationSec,
  }) async {
    final bool isLongRecording = durationSec >= kLongRecordingThresholdSec;
    if (!isLongRecording) {
      final rawText = await _recognizeSamplesToText(samples);
      log("原始识别: $rawText");
      AppLogger.appLog('🎤 [Diary] 原始识别: $rawText');
      return rawText;
    }
    log(
      "📦 [长录音保护] 录音 ${durationSec}s ≥ ${kLongRecordingThresholdSec}s, 启用 VAD 切分",
    );
    AppLogger.appLog('📦 [Diary] 启用长录音保护: ${durationSec}s');
    return _recognizeSamplesWithVad(samples);
  }

  Future<String> _recognizeSamplesWithVad(Float32List samples) async {
    await VadSingleton.instance.initialize();

    final texts = <String>[];
    var segmentCount = 0;
    final sw = Stopwatch()..start();

    try {
      const int chunkSize = 512;
      const int vadYieldEveryWindows = 200;
      int fedWindows = 0;
      for (int i = 0; i < samples.length; i += chunkSize) {
        final end = min(i + chunkSize, samples.length);
        final chunk = Float32List.fromList(samples.sublist(i, end));
        VadSingleton.instance.vad!.acceptWaveform(chunk);
        segmentCount += await _drainAndCollect(
          vad: VadSingleton.instance.vad!,
          texts: texts,
        );
        if (++fedWindows >= vadYieldEveryWindows) {
          fedWindows = 0;
          await Future.delayed(Duration.zero);
        }
      }
      VadSingleton.instance.vad!.flush();
      segmentCount += await _drainAndCollect(
        vad: VadSingleton.instance.vad!,
        texts: texts,
      );

      final combined = joinSpeechSegments(texts);
      log("📦 [长录音保护] 切出 $segmentCount 段, 拼接结果: $combined");
      AppLogger.appLog('📦 [Diary] 长录音切分: $segmentCount段 - $combined');

      if (mounted && segmentCount > 1) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('长录音已切分为 $segmentCount 段识别后拼接'),
            duration: const Duration(seconds: 3),
          ),
        );
      }
      return combined;
    } catch (e) {
      log('❌ [长录音保护] 失败: $e, 退回整段识别');
      AppLogger.appLog('❌ [Diary] 长录音切分失败: $e');
      if (samples.isEmpty) return '';
      return _recognizeSamplesToText(samples);
    } finally {
      VadSingleton.instance.dispose();
      sw.stop();
      log("🚀 [长录音保护] VAD 切分总耗时: ${sw.elapsedMilliseconds}ms");
    }
  }

  Future<int> _drainAndCollect({
    required sherpa_onnx.VoiceActivityDetector vad,
    required List<String> texts,
  }) async {
    var count = 0;
    while (!vad.isEmpty()) {
      final seg = vad.front();
      vad.pop();
      count++;
      final text = await _recognizeSamplesToText(seg.samples);
      if (text.isNotEmpty) texts.add(text);
    }
    return count;
  }

  Future<String> _recognizeSamplesToText(Float32List samples) async {
    if (!_recognizerManager.isReady) return '';
    return _recognizerManager.transcribe(samples);
  }

  Future<void> _processRecognizedText(String rawText, {int? diaryId}) async {
    final processedText = widget.processor.process(
      rawText,
      removeSpaces: false,
    );
    final ctxResult = await ContextCorrector.instance.correct(processedText);
    log("修正后文本: ${ctxResult.text}");
    AppLogger.appLog('📝 [Diary] 修正后文本: ${ctxResult.text}');

    String text = ctxResult.text;

    if (text.isNotEmpty) {
      final extractor = ListExtractor();
      final listResult = extractor.extract(text);
      if (listResult.isList) {
        final markdownContent = listResult.toMarkdown();
        if (diaryId != null) {
          await widget.dbHelper.updateDiary(diaryId, markdownContent);
          DiarySyncBridge.bump();
          AppLogger.appLog(
            '📋 [Diary] 清单回填: ${listResult.items.length}条 - $text (id=$diaryId)',
          );
          unawaited(
            OnlineAsrUpgrade.instance.upgradeDiary(
              diaryId: diaryId,
              localText: markdownContent,
            ),
          );
        } else {
          await widget.dbHelper.insertDiary(
            markdownContent,
            audioPath: null,
            duration: 0,
          );
          DiarySyncBridge.bump();
          AppLogger.appLog(
            '📋 [Diary] 清单识别: ${listResult.items.length}条 - $text',
          );
        }
        _haptic('click');
        await refreshList();
        return;
      }
    }

    if (text.isNotEmpty) {
      late final int savedId;
      if (diaryId != null) {
        await widget.dbHelper.updateDiary(diaryId, text);
        DiarySyncBridge.bump();
        AppLogger.appLog('💾 [Diary] 回填日记: $text (id=$diaryId)');
        savedId = diaryId;
        unawaited(
          OnlineAsrUpgrade.instance.upgradeDiary(
            diaryId: diaryId,
            localText: text,
          ),
        );
      } else {
        try {
          final pcmBytes = _pcmBuilder.toBytes();
          if (pcmBytes.isNotEmpty) {
            final wavPath = await _writeWavFile(
              Uint8List.fromList(pcmBytes),
              sampleRate: 16000,
            );
            savedId = await widget.dbHelper.insertDiary(
              text,
              audioPath: wavPath,
              duration: _recordingDurationInSeconds,
            );
            DiarySyncBridge.bump();
            AppLogger.appLog('💾 [Diary] 保存日记: $text');
          } else {
            savedId = await widget.dbHelper.insertDiary(
              text,
              audioPath: null,
              duration: _recordingDurationInSeconds,
            );
            DiarySyncBridge.bump();
          }
        } catch (e) {
          log('保存 wav 失败: $e');
          savedId = await widget.dbHelper.insertDiary(
            text,
            audioPath: null,
            duration: _recordingDurationInSeconds,
          );
          DiarySyncBridge.bump();
        }
      }
      unawaited(
        OnlineAsrUpgrade.instance.upgradeDiary(
          diaryId: savedId,
          localText: text,
        ),
      );
      final offered = await _offerCorrectionFix(savedId, text);
      if (!offered) await _offerPhonemeSimilarFix(savedId, text);
    }
  }

  void _learnFromEdit(String original, String edited) {
    if (original.isEmpty || original == edited) return;
    ContextCorrector.instance.learnFromEdit(original, edited);
    AppLogger.appLog('🧠 [Diary] 编辑学习已触发: $original → $edited');
  }

  Future<bool> _offerCorrectionFix(int diaryId, String text) async {
    try {
      final allMatches = (await widget.dbHelper.matchCorrectionPairs(
        text,
      )).where((p) => !ContextCorrector.instance.isHomophonePair(p)).toList();
      if (allMatches.isEmpty || !mounted) return false;
      final contexts = PairContextGate.groupByPair(
        await widget.dbHelper.getAllPairContexts(),
      );
      final matches = allMatches
          .where(
            (p) => PairContextGate.shouldPrompt(
              text,
              p,
              contexts[PairContextGate.keyOfPair(p)] ?? const [],
            ),
          )
          .toList();
      if (matches.isEmpty || !mounted) return false;
      final fixed = CorrectionLearner.applyCorrections(text, matches);
      if (fixed == text || !mounted) return false;
      final visible = CorrectionLearner.dedupeSubsumed(matches);
      final first = visible.first;
      final extraCount = visible.length - 1;
      final ext = AppThemeExtension.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '检测到「${first.error}」${extraCount > 0 ? '等 ${matches.length} 处' : ''}，'
            '上次您改成了「${first.correct}」',
          ),
          action: SnackBarAction(
            label: '一键修正',
            onPressed: () async {
              await widget.dbHelper.updateDiary(diaryId, fixed);
              ContextCorrector.instance.learnFromEdit(text, fixed);
              DiarySyncBridge.bump();
              await refreshList();
              AppLogger.appLog('✅ [Diary] 一键修正已应用: ${matches.join('、')}');
              if (mounted) {
                await maybePromptHotwordPromotion(
                  context,
                  matches: matches,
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

  Future<void> _offerPhonemeSimilarFix(int diaryId, String text) async {
    final similars = widget.processor.lastPhonemeSimilars;
    if (similars.isEmpty || !mounted) return;
    final first = similars.first;
    final fixed = text.replaceAll(first.original, first.hotword);
    if (fixed == text || !mounted) return;
    final ext = AppThemeExtension.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '「${first.original}」听起来像热词「${first.hotword}」'
          '（相似 ${(first.score * 100).toStringAsFixed(0)}%），要替换吗？',
        ),
        action: SnackBarAction(
          label: '一键替换',
          onPressed: () async {
            await widget.dbHelper.updateDiary(diaryId, fixed);
            DiarySyncBridge.bump();
            await refreshList();
            AppLogger.appLog('✅ [Diary] 音素相似替换已应用: $first');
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
    final int16Data = bytes.buffer.asInt16List();
    final float32Data = Float32List(int16Data.length);
    for (int i = 0; i < int16Data.length; i++) {
      float32Data[i] = int16Data[i] / 32768.0;
    }
    return float32Data;
  }

  bool _isPlaceholder(Map<String, dynamic> item) {
    final content = (item['content'] as String?) ?? '';
    if (content.isNotEmpty) return false;
    final audioPath = item['audio_path'] as String?;
    if (audioPath == null || audioPath.isEmpty) return false;
    try {
      return File(audioPath).existsSync();
    } catch (_) {
      return false;
    }
  }

  bool _hasAudioFile(Map<String, dynamic> item) {
    final audioPath = item['audio_path'] as String?;
    if (audioPath == null || audioPath.isEmpty) return false;
    try {
      return File(audioPath).existsSync();
    } catch (_) {
      return false;
    }
  }

  bool _isTranscribing(int id) => _transcribingIds.contains(id);

  Future<void> _retranscribeDiary(
    int id,
    String audioPath,
    int durationSec,
  ) async {
    if (_transcribingIds.contains(id)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('正在转写中…'),
            duration: Duration(seconds: 1),
          ),
        );
      }
      return;
    }
    if (!isReady || !_recognizerManager.isReady) {
      if (mounted) {
        widget.onLoadingChanged?.call(true, message: '正在加载语音模型…');
      }
      try {
        await initEngine();
      } catch (e) {
        log('再次转写：模型加载失败: $e');
        if (mounted) {
          widget.onLoadingChanged?.call(false);
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('模型加载失败: $e')));
        }
        return;
      } finally {
        if (mounted) widget.onLoadingChanged?.call(false);
      }
      if (!isReady) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('⚠️ 模型未就绪，请稍后重试')));
        }
        return;
      }
    }

    RecognitionActivity.begin();
    _transcribingIds.add(id);
    if (mounted) {
      setState(() {});
      widget.onLoadingChanged?.call(true, message: '正在转写…');
    }

    try {
      final bytes = await File(audioPath).readAsBytes();
      if (bytes.length <= 44) {
        AppLogger.appLog('⚠️ [Diary] 再次转写：WAV 过短 (${bytes.length}B), id=$id');
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('录音文件异常，无法转写')));
        }
        return;
      }
      if (bytes[0] != 'R'.codeUnitAt(0) || bytes[1] != 'I'.codeUnitAt(0)) {
        AppLogger.appLog('⚠️ [Diary] 再次转写：非 RIFF WAV, id=$id');
      }
      final pcmBytes = bytes.sublist(44);
      final samples = _convertBytesToFloat32(pcmBytes);

      final rawText = await _recognizeSamplesAutoRoute(
        samples,
        durationSec: durationSec,
      );

      if (rawText.isNotEmpty) {
        await _processRecognizedText(rawText, diaryId: id);
      } else {
        AppLogger.appLog('ℹ️ [Diary] 再次转写：识别为空, 保留占位 id=$id');
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('识别为空，录音已保留，可重试')));
        }
      }
      await refreshList();
    } catch (e) {
      log('再次转写失败: $e');
      AppLogger.appLog('❌ [Diary] 再次转写失败 id=$id: $e');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('转写失败，录音已保留，可重试')));
      }
    } finally {
      RecognitionActivity.end();
      _transcribingIds.remove(id);
      if (mounted) {
        widget.onLoadingChanged?.call(false);
        setState(() {});
      }
    }
  }

  Future<void> _showMuteHintIfNeeded() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final keepMutedEnabled =
          prefs.getBool('keep_muted_on_volume_down') ?? true;
      if (!keepMutedEnabled) return;
      final hintEnabled = prefs.getBool('mute_hint_enabled') ?? true;
      if (!hintEnabled) return;
      if (mounted) {
        final ext = AppThemeExtension.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              "已进入临时静音，如需保持静音，请按音量减键",
              style: TextStyle(color: ext.textPrimary),
            ),
            duration: const Duration(milliseconds: 1800),
            backgroundColor: ext.surface,
            behavior: SnackBarBehavior.floating,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(20)),
            ),
            margin: const EdgeInsets.only(bottom: 200, left: 60, right: 60),
          ),
        );
      }
      _muteHintTimer?.cancel();
      _muteHintTimer = Timer.periodic(const Duration(milliseconds: 500), (
        timer,
      ) async {
        try {
          final p = await SharedPreferences.getInstance();
          await p.reload();
          final keepMuted = p.getBool('keep_muted') ?? false;
          log("🔇 [Diary] 轮询 keep_muted=$keepMuted");
          if (keepMuted && mounted) {
            timer.cancel();
            _muteHintTimer = null;
            final ext2 = AppThemeExtension.of(context);
            ScaffoldMessenger.of(context).clearSnackBars();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  "录音结束将保持静音",
                  style: TextStyle(color: ext2.textPrimary),
                ),
                duration: const Duration(milliseconds: 1500),
                backgroundColor: ext2.surface,
                behavior: SnackBarBehavior.floating,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(20)),
                ),
                margin: const EdgeInsets.only(bottom: 200, left: 60, right: 60),
              ),
            );
          }
        } catch (_) {}
      });
    } catch (e) {
      log("显示静音提示失败: $e");
    }
  }

  void _deleteItem(Map<String, dynamic> item) async {
    final id = item['id'] as int;
    final diary = await widget.dbHelper.getDiaryById(id) ?? item;
    final audioPath = diary['audio_path'] as String?;
    final imagePath = diary['image_path'] as String?;
    final content = (diary['content'] as String?) ?? '';

    final count = await widget.dbHelper.deleteDiary(id);
    DiarySyncBridge.bump();

    if (audioPath != null && audioPath.isNotEmpty && content.isNotEmpty) {
      try {
        final file = File(audioPath);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (e) {
        log('删除录音文件失败: $e');
      }
    } else if (audioPath != null && audioPath.isNotEmpty && content.isEmpty) {
      log('R1: 占位日记 id=$id 删除：保留 audio 文件 $audioPath');
      AppLogger.appLog('ℹ️ [Diary] R1 占位删除保留 audio: id=$id path=$audioPath');
    }
    _evictPeaks(audioPath);

    if (imagePath != null && imagePath.isNotEmpty) {
      try {
        final file = File(imagePath);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (e) {
        log('删除截图附件失败: $e');
      }
    }

    _timeEntitiesCache.remove(id);
    _queryAnswerCache.remove(id);
    _itemSplitCache.remove(id);
    _parsingDiaryIds.remove(id);
    _queryingDiaryIds.remove(id);
    _parsingItemSplitIds.remove(id);
    _expandedDiaryIds.remove(id);
    if (count == 0) {
      refreshList(clearParseCaches: false);
    } else if (item['is_archived'] == 1) {
      _updateState(() {
        if (_archivedCount > 0) _archivedCount--;
      });
    }
    if (mounted) {
      final ext = AppThemeExtension.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("日记已删除", style: TextStyle(color: ext.textPrimary)),
          duration: const Duration(milliseconds: 1500),
          backgroundColor: ext.surface,
          behavior: SnackBarBehavior.floating,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(20)),
          ),
          margin: const EdgeInsets.symmetric(horizontal: 60),
        ),
      );
    }
  }

  void _archiveItem(Map<String, dynamic> item) async {
    final id = item['id'] as int;
    final diary = await widget.dbHelper.getDiaryById(id) ?? item;
    final audioPath = diary['audio_path'] as String?;
    final content = (diary['content'] as String?) ?? '';

    final count = await widget.dbHelper.archiveDiary(id);
    DiarySyncBridge.bump();

    if (audioPath != null && audioPath.isNotEmpty && content.isNotEmpty) {
      try {
        final file = File(audioPath);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (e) {
        log('删除录音文件失败: $e');
      }
    } else if (audioPath != null && audioPath.isNotEmpty && content.isEmpty) {
      log('R1: 占位日记 id=$id 归档：保留 audio 文件 $audioPath');
      AppLogger.appLog('ℹ️ [Diary] R1 占位归档保留 audio: id=$id path=$audioPath');
    }
    _evictPeaks(audioPath);

    if (count == 0) {
      refreshList(clearParseCaches: false);
    } else {
      _updateState(() {
        _diaryList.removeWhere((d) => d['id'] == id);
        _archivedCount++;
        _expandedDiaryIds.remove(id);
      });
    }
    if (mounted) {
      final ext = AppThemeExtension.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("日记已归档", style: TextStyle(color: ext.textPrimary)),
          duration: const Duration(milliseconds: 1500),
          backgroundColor: ext.surface,
          behavior: SnackBarBehavior.floating,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(20)),
          ),
          margin: const EdgeInsets.symmetric(horizontal: 60),
        ),
      );
    }
  }

  void _restoreItem(int id) async {
    _haptic('tick');
    await widget.dbHelper.restoreDiary(id);
    DiarySyncBridge.bump();
    refreshList();

    if (mounted) {
      final ext = AppThemeExtension.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("日记已恢复", style: TextStyle(color: ext.textPrimary)),
          duration: const Duration(milliseconds: 1500),
          backgroundColor: ext.surface,
          behavior: SnackBarBehavior.floating,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(20)),
          ),
          margin: const EdgeInsets.symmetric(horizontal: 60),
        ),
      );
    }
  }

  void _copyToClipboard(String content) async {
    _haptic('tick');
    await Clipboard.setData(ClipboardData(text: content));
  }

  void _openBigBang(String content) {
    _haptic('tick');
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        transitionDuration: const Duration(milliseconds: 150),
        pageBuilder: (context, _, _) => BigBangLayer(
          text: content,
          topInset: OverlayConstants.bigBangMainAppTopInset,
          onClose: () => Navigator.of(context).pop(),
          onCopy: (text) async {
            _copyToClipboard(text);
            return true;
          },
          onSearch: (text) async {
            final cfg = await loadSearchConfig();
            try {
              final ok = await _channel.invokeMethod<bool>('openUrl', {
                'url': buildSearchUrl(cfg.engine, text),
                'packageName': cfg.browserPackage,
              });
              return ok ?? false;
            } catch (_) {
              return false;
            }
          },
          onHaptic: _haptic,
        ),
        transitionsBuilder: (context, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  Future<void> _openShareImage(Map<String, dynamic> item) async {
    _haptic('tick');
    try {
      final rows = await widget.dbHelper.queryAllDiaries();
      final nickname = await ShareImageSettings.nickname();
      final imagePaths = await _collectExistingImagePaths(item);
      final data = ShareImageData.build(
        diaryRow: item,
        allRows: rows,
        nicknameRaw: nickname,
        imagePaths: imagePaths,
      );
      if (data == null) {
        print('⚠️ [DiaryTab] 分享图数据构建失败，放弃打开预览');
        return;
      }
      final template = ShareImageTemplate.fromId(
        await ShareImageSettings.templateId(),
      );
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) =>
              ShareImagePreviewPage(data: data, initialTemplate: template),
        ),
      );
    } catch (e) {
      print('❌ [DiaryTab] 打开分享图预览失败: $e');
    }
  }

  Future<void> _shareToAI(String content) async {
    await Clipboard.setData(ClipboardData(text: content));

    _haptic('tick');

    final prefs = await SharedPreferences.getInstance();
    final appId = prefs.getString('selected_ai_app') ?? 'chatgpt';
    final selectedApp = await AIApp.resolveAppById(appId) ?? AIApp.defaultApp;

    if (Platform.isAndroid) {
      if (selectedApp.id == 'wechat') {
        try {
          final wechatUri = Uri.parse('weixin://');
          final success = await launchUrl(
            wechatUri,
            mode: LaunchMode.externalApplication,
          );
          if (success) {
            log("✅ 成功启动 ${selectedApp.name} (scheme): weixin://");
          } else {
            final webUri = Uri.parse(selectedApp.url);
            await launchUrl(webUri, mode: LaunchMode.externalApplication);
            log("✅ 成功启动 ${selectedApp.name} (web): ${selectedApp.url}");
          }
        } catch (e) {
          log("⚠️ 微信启动失败: $e");
          if (mounted) {
            _showLaunchErrorHint(selectedApp.name);
          }
        }
      } else if (selectedApp.packageName.isNotEmpty) {
        try {
          await LaunchApp.openApp(
            androidPackageName: selectedApp.packageName,
            openStore: false,
          );
          log(
            "✅ 成功启动 ${selectedApp.name} (package): ${selectedApp.packageName}",
          );
        } catch (e) {
          log("⚠️ 启动失败: $e");
          if (mounted) {
            _showLaunchErrorHint(selectedApp.name);
          }
        }
      } else {
        await _launchBySchemeOrWeb(selectedApp);
      }
    } else {
      if (selectedApp.scheme.isEmpty && selectedApp.url.isEmpty) {
        if (mounted) {
          _showLaunchErrorHint(selectedApp.name);
        }
        return;
      }
      await _launchBySchemeOrWeb(selectedApp);
    }
  }

  Future<void> _launchBySchemeOrWeb(AIApp app) async {
    bool launched = false;
    if (app.scheme.isNotEmpty) {
      try {
        final schemeUri = Uri.parse(app.scheme);
        if (await canLaunchUrl(schemeUri)) {
          final success = await launchUrl(
            schemeUri,
            mode: LaunchMode.externalApplication,
          );
          if (success) {
            launched = true;
            log("✅ 成功启动 ${app.name} (scheme): ${app.scheme}");
          }
        }
      } catch (e) {
        log("⚠️ Scheme 启动失败: $e");
      }
    }
    if (!launched && app.url.isNotEmpty) {
      try {
        final webUri = Uri.parse(app.url);
        final success = await launchUrl(
          webUri,
          mode: LaunchMode.externalApplication,
        );
        if (success) {
          log("✅ 成功启动 ${app.name} (web): ${app.url}");
        } else {
          if (mounted) {
            _showLaunchErrorHint(app.name);
          }
        }
      } catch (e) {
        log("⚠️ Web URL 启动失败: $e");
        if (mounted) {
          _showLaunchErrorHint(app.name);
        }
      }
    } else if (!launched && app.url.isEmpty && mounted) {
      _showLaunchErrorHint(app.name);
    }
  }

  void _showLaunchErrorHint(String appName) {
    final ext = AppThemeExtension.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(Icons.info_outline, color: ext.textOnPrimary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                "内容已复制，请手动打开 $appName",
                style: TextStyle(fontSize: 14, color: ext.textOnPrimary),
              ),
            ),
          ],
        ),
        backgroundColor: ext.fabProcessing,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _startEditing(int id, String content) {
    _haptic('click');
    _showEditSheet(id, content);
  }

  void _showEditSheet(
    int id,
    String content, {
    bool isNewEmptyNote = false,
  }) async {
    _editController.text = content;
    _editController.addListener(_onMainEditChanged);
    _prevEditTextSnapshot = content;
    final focusNode = FocusNode();
    _editFocusNode = focusNode;
    final statusBarHeight = MediaQuery.of(context).padding.top;
    Future.delayed(const Duration(milliseconds: 300), () {
      if (mounted) {
        focusNode.requestFocus();
      }
    });

    final ext = AppThemeExtension.of(context);
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final screenHeight = MediaQuery.of(sheetContext).size.height;
        final keyboardHeight = MediaQuery.of(sheetContext).viewInsets.bottom;
        final availableHeight = screenHeight - statusBarHeight - keyboardHeight;
        final targetHeight = min(
          (screenHeight - statusBarHeight) * 0.85,
          availableHeight,
        );
        return Padding(
          padding: EdgeInsets.only(bottom: keyboardHeight),
          child: Container(
            height: targetHeight,
            decoration: BoxDecoration(
              color: ext.cardBackground,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(20),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.max,
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 8, bottom: 4),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: ext.textHint.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: TextField(
                      controller: _editController,
                      focusNode: focusNode,
                      maxLines: null,
                      autofocus: false,
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        hintText: "编辑日记内容...",
                      ),
                      style: const TextStyle(fontSize: 16, height: 1.6),
                    ),
                  ),
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: _insertChecklistInMainEdit,
                          icon: const Icon(Icons.check_box_outlined),
                          color: ext.textHint,
                          tooltip: '插入待办',
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () async {
                            if (isNewEmptyNote &&
                                removeEmptyChecklistLines(
                                  _editController.text,
                                ).trim().isEmpty) {
                              final rows = await widget.dbHelper
                                  .queryAllDiaries();
                              final row = rows.firstWhere(
                                (d) => d['id'] == id,
                                orElse: () => <String, dynamic>{},
                              );
                              final imagePath = row['image_path'] as String?;
                              await widget.dbHelper.deleteDiary(id);
                              if (imagePath != null && imagePath.isNotEmpty) {
                                try {
                                  final file = File(imagePath);
                                  if (await file.exists()) {
                                    await file.delete();
                                  }
                                } catch (e) {
                                  log('取消空笔记时删除截图附件失败: $e');
                                }
                              }
                              DiarySyncBridge.bump();
                              refreshList();
                            }
                            if (sheetContext.mounted) {
                              Navigator.pop(sheetContext);
                            }
                          },
                          child: const Text("取消"),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: () async {
                            _haptic('tick');
                            final newContent = removeEmptyChecklistLines(
                              _editController.text,
                            ).trim();
                            if (newContent.isEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text("内容不能为空")),
                              );
                              return;
                            }
                            await widget.dbHelper.updateDiary(id, newContent);
                            _learnFromEdit(content, newContent);
                            DiarySyncBridge.bump();
                            refreshList();
                            Navigator.pop(sheetContext);

                            if (mounted) {
                              final overlay = Overlay.of(context);
                              final overlayEntry = OverlayEntry(
                                builder: (context) => Positioned(
                                  top: 40,
                                  left: 20,
                                  right: 20,
                                  child: Material(
                                    color: Colors.transparent,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 20,
                                        vertical: 12,
                                      ),
                                      decoration: BoxDecoration(
                                        color: ext.primary,
                                        borderRadius: BorderRadius.circular(24),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(
                                              alpha: 0.1,
                                            ),
                                            blurRadius: 8,
                                            offset: const Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: Center(
                                        child: Text(
                                          "保存成功",
                                          style: TextStyle(
                                            color: ext.textOnPrimary,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                              overlay.insert(overlayEntry);
                              Future.delayed(const Duration(seconds: 1), () {
                                overlayEntry.remove();
                              });
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: ext.primary,
                            foregroundColor: ext.textOnPrimary,
                          ),
                          child: const Text("保存"),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    _editController.removeListener(_onMainEditChanged);
    _editFocusNode = null;
    focusNode.dispose();
  }

  void _onMainEditChanged() {
    final old = _prevEditTextSnapshot;
    final cur = _editController.text;
    _prevEditTextSnapshot = cur;
    final adjusted = checklistAdjustedValue(old, cur);
    if (adjusted != null) {
      _editController.value = adjusted;
    }
  }

  void _insertChecklistInMainEdit() {
    final selection = _editController.selection;
    final cursor = (selection.isValid && selection.baseOffset >= 0)
        ? selection.baseOffset
        : _editController.text.length;
    final (newText, newCursor) = insertChecklistAtCursor(
      _editController.text,
      cursor,
    );
    if (newText == _editController.text) return;
    _editController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newCursor),
    );
    _haptic('tick');
  }

  void _toggleChecklistItem(int diaryId, String content, int lineIndex) {
    final newContent = toggleChecklistLine(content, lineIndex);
    if (newContent == content) return;
    widget.dbHelper.updateDiary(diaryId, newContent);
    DiarySyncBridge.bump();
    _haptic('click');
    setState(() {
      final idx = _diaryList.indexWhere((d) => d['id'] == diaryId);
      if (idx != -1) {
        _diaryList[idx] = Map<String, dynamic>.from(_diaryList[idx])
          ..['content'] = newContent;
      }
    });
  }

  Widget _buildNormalCard(Map<String, dynamic> item) {
    return LayoutBuilder(
      builder: (context, constraints) =>
          _buildNormalCardContent(item, constraints.maxWidth),
    );
  }

  Widget _buildNormalCardContent(
    Map<String, dynamic> item,
    double contentWidth,
  ) {
    final ext = AppThemeExtension.of(context);
    final isArchived = item['is_archived'] == 1;
    final date = DateTime.tryParse(item['created_at']) ?? DateTime.now();
    final dateStr =
        "${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}";

    String durationStr = '';
    if (item['duration'] != null) {
      final int durationInSeconds = item['duration'];
      final int minutes = durationInSeconds ~/ 60;
      final int seconds = durationInSeconds % 60;
      durationStr = '$minutes:${seconds.toString().padLeft(2, '0')}';
    }

    final diaryId = item['id'] as int;
    final content = item['content'] as String;
    final lockedHidden = _isLockedHidden(item);
    final tagColor = DiaryTag.colorOf(item['tag'] as String?);
    final imageCount = (item['image_count'] as num?)?.toInt() ?? 0;
    final hasImages = !lockedHidden && imageCount > 0;

    if (!lockedHidden &&
        !_timeEntitiesCache.containsKey(diaryId) &&
        !_parsingDiaryIds.contains(diaryId)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _parseTimeEntities(diaryId, content);
      });
    }

    if (!lockedHidden &&
        _queryAnswerEnabled &&
        !_queryAnswerCache.containsKey(diaryId) &&
        !_queryingDiaryIds.contains(diaryId)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _parseQueryAnswer(diaryId, content);
      });
    }
    if (!lockedHidden &&
        _itemTransferEnabled &&
        !_itemSplitCache.containsKey(diaryId) &&
        !_parsingItemSplitIds.contains(diaryId)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _parseItemSplit(diaryId, content);
      });
    }
    final audioPathForPeaks = item['audio_path'] as String?;
    if (!lockedHidden &&
        audioPathForPeaks != null &&
        audioPathForPeaks.isNotEmpty &&
        !_peaksCache.containsKey(audioPathForPeaks) &&
        !_parsingPeaksIds.contains(audioPathForPeaks)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _parsePeaks(audioPathForPeaks);
      });
    }
    final answer = _queryAnswerCache[diaryId];
    final itemSplit = _itemSplitCache[diaryId];
    final peaks = _peaksCache[audioPathForPeaks];

    final timeEntities = _timeEntitiesCache[diaryId] ?? [];

    final isExpanded = _expandedDiaryIds.contains(diaryId);
    final isChecklistCard =
        !lockedHidden &&
        !_isPlaceholder(item) &&
        ChecklistWidget.isChecklist(content);
    final bool needsCollapse;
    if (lockedHidden || _isPlaceholder(item)) {
      needsCollapse = false;
    } else if (isChecklistCard) {
      needsCollapse =
          ChecklistWidget.itemCount(content) > kDiaryCollapseMaxLines;
    } else {
      needsCollapse = textExceedsLines(
        text: content,
        style: const TextStyle(fontSize: 16, height: 1.5),
        maxWidth: contentWidth,
        maxLines: kDiaryCollapseMaxLines,
        textScaler: MediaQuery.textScalerOf(context),
      );
    }
    final collapsed = needsCollapse && !isExpanded;

    final Widget body;
    if (lockedHidden) {
      body = Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          children: [
            Icon(Icons.lock, size: 15, color: ext.textHint),
            const SizedBox(width: 8),
            Text(
              kLockedMaskText,
              style: TextStyle(
                fontSize: 16,
                height: 1.5,
                color: ext.textHint,
                letterSpacing: 2,
              ),
            ),
          ],
        ),
      );
    } else if (_isPlaceholder(item)) {
      body = Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          children: [
            if (_isTranscribing(diaryId))
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: ext.primary,
                ),
              )
            else
              Icon(Icons.cloud_off, size: 18, color: ext.textHint),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                _isTranscribing(diaryId) ? '正在转写…' : '转写未完成，点击右上角 ⟳ 重试',
                style: TextStyle(fontSize: 14, color: ext.textHint),
              ),
            ),
          ],
        ),
      );
    } else if (isChecklistCard) {
      body = ChecklistWidget(
        content: content,
        onToggle: (lineIndex) =>
            _toggleChecklistItem(diaryId, content, lineIndex),
        maxItems: collapsed ? kDiaryCollapseMaxLines : null,
      );
    } else {
      body = TimeAwareText(
        text: content,
        timeEntities: timeEntities,
        baseStyle: TextStyle(
          fontSize: 16,
          height: 1.5,
          color: isArchived ? ext.textHint : ext.textPrimary,
          decoration: isArchived ? TextDecoration.lineThrough : null,
        ),
        onTimeTap: (entity) => _handleTimeEntityTap(diaryId, entity),
        onLinkTap: _openDiaryLink,
        maxLines: collapsed ? kDiaryCollapseMaxLines : null,
        overflow: collapsed ? TextOverflow.ellipsis : null,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            children: [
              if (tagColor != null) ...[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: tagColor,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                dateStr,
                style: TextStyle(fontSize: 12, color: ext.textHint),
              ),
              if (durationStr.isNotEmpty) ...[
                const SizedBox(width: 20),
                Text(
                  durationStr,
                  style: TextStyle(fontSize: 12, color: ext.textHint),
                ),
              ],
              if ((item['asr_pending'] ?? 0) == 1) ...[
                const SizedBox(width: 12),
                Icon(
                  Icons.cloud_upload_outlined,
                  size: 14,
                  color: ext.textHint,
                ),
                const SizedBox(width: 3),
                Text(
                  '待优化',
                  style: TextStyle(fontSize: 11, color: ext.textHint),
                ),
              ],
              if (hasImages) ...[
                const SizedBox(width: 12),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _openDiaryImages(item),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.image_outlined,
                          size: 15,
                          color: ext.primary,
                        ),
                        if (imageCount > 1) ...[
                          const SizedBox(width: 2),
                          Text(
                            '$imageCount',
                            style: TextStyle(
                              fontSize: 11,
                              color: ext.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        FullWidthAnimatedSize(
          duration: kDiaryExpandAnimDuration,
          curve: Curves.easeInOut,
          child: body,
        ),
        if (needsCollapse)
          InkWell(
            onTap: () {
              _updateState(() {
                if (isExpanded) {
                  _expandedDiaryIds.remove(diaryId);
                } else {
                  _expandedDiaryIds.add(diaryId);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(
                    isExpanded ? Icons.unfold_less : Icons.unfold_more,
                    size: 18,
                    color: ext.primary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    isExpanded ? '收起' : '展开全文',
                    style: TextStyle(fontSize: 13, color: ext.primary),
                  ),
                ],
              ),
            ),
          ),
        if (answer != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: LocationAnswerWidget(
              itemName: answer.itemName,
              matches: answer.matches,
              onViewMore: () => widget.onJumpToSearch?.call(answer.itemName),
            ),
          ),
        if (itemSplit != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: ItemTransferWidget(
              itemName: itemSplit.item,
              location: itemSplit.location,
              onTransfer: () =>
                  _transferToItem(diaryId, itemSplit.item, itemSplit.location),
              onDismiss: () => _onItemSplitDismiss(diaryId, content),
            ),
          ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (item['audio_path'] != null && !isArchived && !lockedHidden)
              Expanded(
                child: ValueListenableBuilder<PlaybackState>(
                  valueListenable: _playbackNotifier,
                  builder: (ctx, state, _) {
                    final isActive = state.id == item['id'];
                    return DiaryPlayBar(
                      isActive: isActive,
                      position: isActive ? state.position : Duration.zero,
                      duration: isActive
                          ? state.duration
                          : Duration(seconds: (item['duration'] as int?) ?? 0),
                      isPlaying: isActive && state.playing,
                      peaks: peaks,
                      onSeek: (pos) => _seekTo(item['id'], pos),
                      onTogglePlay: () => _togglePlay(
                        item['id'],
                        item['audio_path'],
                        durationSec: (item['duration'] as int?) ?? 0,
                      ),
                      onHapticTick: () => _haptic('tick'),
                    );
                  },
                ),
              )
            else
              const Spacer(),
            if (_hasAudioFile(item) && !lockedHidden) ...[
              const SizedBox(width: 8),
              SizedBox(
                width: 40,
                height: 40,
                child: IconButton(
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    Icons.autorenew,
                    color: _isTranscribing(diaryId)
                        ? ext.textHint
                        : ext.primary,
                  ),
                  tooltip: _isTranscribing(diaryId) ? "正在转写…" : "再次转写（覆盖当前内容）",
                  onPressed: _isTranscribing(diaryId)
                      ? null
                      : () {
                          final audioPath = item['audio_path'] as String?;
                          final duration = (item['duration'] as int?) ?? 0;
                          if (audioPath != null && audioPath.isNotEmpty) {
                            _haptic('tick');
                            _retranscribeDiary(diaryId, audioPath, duration);
                          }
                        },
                ),
              ),
            ],
            if ((item['content'] as String).isNotEmpty &&
                !isArchived &&
                !lockedHidden) ...[
              const SizedBox(width: 8),
              SizedBox(
                width: 40,
                height: 40,
                child: IconButton(
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  enableFeedback: false,
                  icon: const Icon(
                    Icons.chat_bubble_outline,
                    color: Colors.green,
                  ),
                  onPressed: () => _shareToAI(item['content']),
                  onLongPress: () => _openShareImage(item),
                  tooltip: "分享到 AI 应用（长按生成分享图）",
                ),
              ),
            ],
            if (isArchived) ...[
              const SizedBox(width: 8),
              SizedBox(
                width: 40,
                height: 40,
                child: IconButton(
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  icon: Icon(Icons.unarchive, color: ext.primary),
                  tooltip: "恢复日记",
                  onPressed: () => _restoreItem(item['id']),
                ),
              ),
            ],
            if (_noteLockEnabled && (item['content'] as String).isNotEmpty) ...[
              const SizedBox(width: 8),
              SizedBox(
                width: 40,
                height: 40,
                child: IconButton(
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    item['is_locked'] == 1 ? Icons.lock : Icons.lock_outline,
                    color: item['is_locked'] == 1 ? ext.primary : ext.textHint,
                  ),
                  tooltip: item['is_locked'] == 1 ? "解除锁定" : "锁定笔记（防锁屏偷看）",
                  onPressed: () => _toggleDiaryLock(item),
                ),
              ),
            ],
            const SizedBox(width: 8),
            Visibility(
              visible: false,
              child: SizedBox(
                width: 40,
                height: 40,
                child: Icon(
                  Icons.favorite_border,
                  size: 18,
                  color: ext.textHint.withValues(alpha: 0.2),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);

    if (_isInitializing) {
      return const SizedBox.shrink();
    }

    Color btnColor = ext.fabReady;
    Widget btnChild = Icon(Icons.mic, color: ext.fabContentColor, size: 40);
    VoidCallback? onBtnPressed = startListening;

    if (!isReady) {
      btnColor = ext.fabDisabled;
      onBtnPressed = null;
    } else if (isListening) {
      btnColor = ext.fabRecording;
      btnChild = Icon(Icons.stop, color: ext.fabContentColor, size: 40);
    } else if (isProcessing) {
      btnColor = ext.fabProcessing;
      btnChild = SizedBox(
        width: 30,
        height: 30,
        child: CircularProgressIndicator(
          color: ext.fabContentColor,
          strokeWidth: 3,
        ),
      );
      onBtnPressed = null;
    }

    final double keyboardHeight = MediaQuery.of(context).viewInsets.bottom;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: ext.scaffoldBackground,
      body: Stack(
        children: [
          if (!ext.isNeumorphic) ...[
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      ext.scaffoldBackground,
                      ext.scaffoldBackground.withValues(alpha: 0.8),
                    ],
                  ),
                ),
              ),
            ),

            Positioned(
              left: -150,
              top: -150,
              child: Container(
                width: 400,
                height: 400,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      ext.primary.withValues(alpha: 0.3),
                      ext.primary.withValues(alpha: 0.3),
                      ext.primary.withValues(alpha: 0.09),
                      ext.primary.withValues(alpha: 0),
                    ],
                    stops: const [0.0, 0.62, 0.85, 1.0],
                  ),
                ),
              ),
            ),
            Positioned(
              right: 100,
              top: -130,
              child: Container(
                width: 380,
                height: 380,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      ext.timeHighlight.withValues(alpha: 0.25),
                      ext.timeHighlight.withValues(alpha: 0.25),
                      ext.timeHighlight.withValues(alpha: 0.08),
                      ext.timeHighlight.withValues(alpha: 0),
                    ],
                    stops: const [0.0, 0.66, 0.87, 1.0],
                  ),
                ),
              ),
            ),
            Positioned(
              left: -175,
              top: 205,
              child: Container(
                width: 340,
                height: 340,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      ext.primary.withValues(alpha: 0.15),
                      ext.primary.withValues(alpha: 0.15),
                      ext.primary.withValues(alpha: 0.05),
                      ext.primary.withValues(alpha: 0),
                    ],
                    stops: const [0.0, 0.62, 0.85, 1.0],
                  ),
                ),
              ),
            ),
          ],

          Column(
            children: [
              const SizedBox(height: 44),
              GestureDetector(
                onHorizontalDragEnd: _onHeaderHorizontalDragEnd,
                child: Column(
                  children: [
                    _buildDiaryModeTabs(ext),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          Expanded(
                            child: ext.isNeumorphic
                                ? NeuInset(
                                    radius: 20,
                                    child: _buildDiarySearchField(ext),
                                  )
                                : ClipRRect(
                                    borderRadius: BorderRadius.circular(20),
                                    child: BackdropFilter(
                                      filter: ui.ImageFilter.blur(
                                        sigmaX: 8,
                                        sigmaY: 8,
                                      ),
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: ext.cardBackground.withValues(
                                            alpha: 0.4,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                          border: Border.all(
                                            color: ext.divider,
                                            width: 1,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black.withValues(
                                                alpha: 0.05,
                                              ),
                                              blurRadius: 8,
                                              offset: const Offset(0, 2),
                                            ),
                                          ],
                                        ),
                                        child: _buildDiarySearchField(ext),
                                      ),
                                    ),
                                  ),
                          ),
                          const SizedBox(width: 12),
                          IconButton(
                            onPressed: () => _updateState(
                              () => _tagFilterExpanded = !_tagFilterExpanded,
                            ),
                            icon: Badge(
                              isLabelVisible: _tagFilter != null,
                              smallSize: 8,
                              backgroundColor:
                                  DiaryTag.colorOf(_tagFilter) ?? ext.primary,
                              child: Icon(
                                _tagFilterExpanded
                                    ? Icons.filter_alt_rounded
                                    : Icons.filter_alt_outlined,
                                size: 20,
                              ),
                            ),
                            tooltip: '按标注筛选',
                            style: IconButton.styleFrom(
                              backgroundColor:
                                  (_tagFilterExpanded || _tagFilter != null)
                                  ? ext.primary.withValues(alpha: 0.18)
                                  : ext.primary.withValues(alpha: 0.1),
                              foregroundColor: ext.primary,
                              minimumSize: const Size(40, 40),
                              fixedSize: const Size(40, 40),
                              padding: EdgeInsets.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                          ),
                          const SizedBox(width: 12),
                          if (!_archiveView)
                            IconButton(
                              onPressed: _exportDiariesToMarkdown,
                              onLongPress: () async {
                                final prefs =
                                    await SharedPreferences.getInstance();
                                await prefs.remove(
                                  DiaryMarkdownExporter.exportDirPrefKey,
                                );
                                await widget.dbHelper.clearAllExportState();
                                log("🔍 [Diary] 已清除导出目录和导出标记，将重新选择");
                                _exportDiariesToMarkdown();
                              },
                              icon: const Icon(
                                Icons.download_rounded,
                                size: 20,
                              ),
                              tooltip: '导出为 Markdown（长按重新选择目录）',
                              style: IconButton.styleFrom(
                                backgroundColor: ext.primary.withValues(
                                  alpha: 0.1,
                                ),
                                foregroundColor: ext.primary,
                                minimumSize: const Size(40, 40),
                                fixedSize: const Size(40, 40),
                                padding: EdgeInsets.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                            ),
                        ],
                      ),
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOut,
                      alignment: Alignment.topCenter,
                      child: _tagFilterExpanded
                          ? _buildTagFilterRow(ext)
                          : const SizedBox(width: double.infinity),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  transitionBuilder: _diarySlideTransition,
                  child: KeyedSubtree(
                    key: ValueKey(_archiveView),
                    child: RefreshIndicator(
                      onRefresh: _pullRefreshFromCloud,
                      color: ext.primary,
                      backgroundColor: ext.cardBackground,
                      child: _diaryList.isEmpty
                          ? LayoutBuilder(
                              builder: (context, constraints) =>
                                  SingleChildScrollView(
                                    physics:
                                        const AlwaysScrollableScrollPhysics(),
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        minHeight: constraints.maxHeight,
                                      ),
                                      child: Center(
                                        child: _listError != null
                                            ? Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Padding(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 32,
                                                        ),
                                                    child: Text(
                                                      _listError!,
                                                      textAlign:
                                                          TextAlign.center,
                                                      style: TextStyle(
                                                        color: ext.textHint,
                                                        fontSize: 13,
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(height: 8),
                                                  TextButton(
                                                    onPressed: _retryLoadList,
                                                    child: const Text('重试'),
                                                  ),
                                                ],
                                              )
                                            : Text(
                                                _isLoadingList
                                                    ? "加载中..."
                                                    : _tagFilter != null
                                                    ? "没有该标注的日记"
                                                    : _archiveView
                                                    ? "还没有归档的笔记"
                                                    : "还没有日记，试着说句话吧",
                                                style: TextStyle(
                                                  color: ext.textHint,
                                                ),
                                              ),
                                      ),
                                    ),
                                  ),
                            )
                          : ListView.builder(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(
                                20,
                                10,
                                20,
                                160,
                              ),
                              itemCount: _diaryList.length,
                              itemBuilder: (context, index) {
                                final item = _diaryList[index];
                                final isArchived = item['is_archived'] == 1;

                                return Column(
                                  key: ValueKey(item['id']),
                                  children: [
                                    SwipeDismissCard(
                                      icon: isArchived
                                          ? Icons.delete
                                          : Icons.archive,
                                      iconColor: ext.textSecondary,
                                      circleColor: ext.textHint,
                                      onDismissed: () {
                                        _haptic('click');
                                        log(
                                          '[DiaryTab] onDismissed: id=${item['id']}, isArchived=$isArchived, 移除前列表长度=${_diaryList.length}',
                                        );
                                        setState(() {
                                          _diaryList.removeWhere(
                                            (d) => d['id'] == item['id'],
                                          );
                                        });
                                        log(
                                          '[DiaryTab] onDismissed: 移除后列表长度=${_diaryList.length}',
                                        );
                                        if (isArchived) {
                                          _deleteItem(item);
                                        } else {
                                          _archiveItem(item);
                                        }
                                      },
                                      child: GestureDetector(
                                        onTap: () {
                                          if (_isLockedHidden(item)) {
                                            _ensureNoteUnlocked();
                                            return;
                                          }
                                          if (_swapTapLongPress) {
                                            _startEditing(
                                              item['id'],
                                              item['content'],
                                            );
                                          } else {
                                            final c = item['content'] as String;
                                            if (c.trim().isNotEmpty) {
                                              _copyToClipboard(c);
                                            }
                                          }
                                        },
                                        onDoubleTap: () {
                                          if (_isLockedHidden(item)) {
                                            _ensureNoteUnlocked();
                                            return;
                                          }
                                          if (_swapTapLongPress) {
                                            final c = item['content'] as String;
                                            if (c.trim().isNotEmpty) {
                                              _copyToClipboard(c);
                                            }
                                          } else {
                                            _startEditing(
                                              item['id'],
                                              item['content'],
                                            );
                                          }
                                        },
                                        onLongPress: () {
                                          if (_isLockedHidden(item)) {
                                            _ensureNoteUnlocked();
                                            return;
                                          }
                                          final c = item['content'] as String;
                                          if (c.trim().isNotEmpty) {
                                            _openBigBang(c);
                                          }
                                        },
                                        child: ext.isNeumorphic
                                            ? Container(
                                                margin: const EdgeInsets.only(
                                                  bottom: 12,
                                                ),
                                                padding:
                                                    const EdgeInsets.fromLTRB(
                                                      16,
                                                      12,
                                                      16,
                                                      8,
                                                    ),
                                                decoration: neuRaisedDecoration(
                                                  context,
                                                  radius: 18,
                                                ),
                                                child: _buildNormalCard(item),
                                              )
                                            : Container(
                                                margin: const EdgeInsets.only(
                                                  bottom: 12,
                                                ),
                                                padding:
                                                    const EdgeInsets.fromLTRB(
                                                      16,
                                                      12,
                                                      16,
                                                      8,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: ext.cardBackground
                                                      .withValues(alpha: 0.86),
                                                  borderRadius:
                                                      BorderRadius.circular(16),
                                                  border: Border.all(
                                                    color: ext.divider,
                                                    width: 1,
                                                  ),
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: Colors.black
                                                          .withValues(
                                                            alpha: 0.05,
                                                          ),
                                                      blurRadius: 10,
                                                      offset: const Offset(
                                                        0,
                                                        4,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                child: _buildNormalCard(item),
                                              ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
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

  Widget _buildDiaryModeTabs(AppThemeExtension ext) {
    Widget segment(String label, bool selected, VoidCallback onTap) {
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            height: 24,
            child: Center(
              child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOut,
                style: TextStyle(
                  color: selected ? ext.primary : ext.textSecondary,
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
                child: Text(label, maxLines: 1),
              ),
            ),
          ),
        ),
      );
    }

    final row = ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: 28,
        child: Stack(
          alignment: Alignment.center,
          children: [
            AnimatedAlign(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              alignment: _archiveView
                  ? Alignment.centerRight
                  : Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: 0.5,
                child: Container(
                  height: 24,
                  margin: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: ext.primary.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                segment('活跃', !_archiveView, () => _switchDiaryMode(false)),
                segment(
                  _archivedCount > 0 ? '已归档 · $_archivedCount' : '已归档',
                  _archiveView,
                  () => _switchDiaryMode(true),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: ext.isNeumorphic
          ? NeuInset(radius: 14, child: row)
          : ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                child: Container(
                  decoration: BoxDecoration(
                    color: ext.cardBackground.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: ext.divider, width: 1),
                  ),
                  child: row,
                ),
              ),
            ),
    );
  }

  void _switchDiaryMode(bool toArchive) {
    if (_archiveView == toArchive) return;
    _haptic('click');
    _updateState(() {
      _diarySlideDir = toArchive ? 1 : -1;
      _archiveView = toArchive;
      _isLoadingList = true;
    });
    refreshList();
  }

  Widget _diarySlideTransition(Widget child, Animation<double> animation) {
    final isCurrent = child.key == ValueKey(_archiveView);
    final dir = _diarySlideDir.toDouble();
    return SlideTransition(
      position: Tween<Offset>(
        begin: Offset(isCurrent ? dir : -dir, 0),
        end: Offset.zero,
      ).animate(animation),
      child: child,
    );
  }

  void _onHeaderHorizontalDragEnd(DragEndDetails details) {
    final v = details.primaryVelocity ?? 0;
    if (v <= -250) {
      _switchDiaryMode(true);
    } else if (v >= 250) {
      _switchDiaryMode(false);
    }
  }

  Widget _buildTagFilterRow(AppThemeExtension ext) {
    final styles = DiaryTagStyles.config;
    final entries = <(String, String, IconData, Color)>[
      (DiaryTag.filterNormal, '普通', Icons.circle_rounded, DiaryTag.normalColor),
      for (var i = 0; i < DiaryTag.tagIds.length; i++)
        (
          DiaryTag.tagIds[i],
          '标签 ${i + 1}',
          styles.styleOf(DiaryTag.tagIds[i]).icon,
          styles.styleOf(DiaryTag.tagIds[i]).color,
        ),
    ];
    void onToggle(String tag) {
      _updateState(() => _tagFilter = _tagFilter == tag ? null : tag);
      refreshList(clearParseCaches: false);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < entries.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              () {
                final (tag, label, icon, color) = entries[i];
                final selected = _tagFilter == tag;
                return Tooltip(
                  message: label,
                  child: ChoiceChip(
                    label: Icon(icon, size: 16, color: color),
                    selected: selected,
                    selectedColor: color.withValues(alpha: 0.18),
                    backgroundColor: ext.cardBackground.withValues(alpha: 0.4),
                    side: BorderSide(
                      color: selected
                          ? color.withValues(alpha: 0.6)
                          : ext.divider,
                      width: selected ? 1.2 : 1,
                    ),
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => onToggle(tag),
                  ),
                );
              }(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDiarySearchField(AppThemeExtension ext) {
    return TextField(
      controller: _searchController,
      style: const TextStyle(fontSize: 15),
      onChanged: (val) {
        _searchDebounce?.cancel();
        _searchDebounce = Timer(
          _searchDebounceDelay,
          () => refreshList(clearParseCaches: false),
        );
      },
      decoration: InputDecoration(
        hintText: "搜索回忆...",
        prefixIcon: Icon(Icons.search, color: ext.primary, size: 20),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 40,
          minHeight: 40,
        ),
        border: InputBorder.none,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 20),
      ),
    );
  }
}
