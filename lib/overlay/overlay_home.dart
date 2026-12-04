import 'dart:async';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shengwuji_app/app_logger.dart';
import 'package:vibration/vibration.dart';
import '../ai_app_model.dart';
import '../correction/context_corrector.dart';
import '../db_helper.dart';
import '../online_asr/online_asr_upgrade.dart';
import '../sync/cloud_sync_service.dart';
import '../theme/app_theme.dart';
import '../theme/app_theme_extension.dart';
import '../utils/big_bang_search.dart';
import '../utils/calendar_event_actions.dart';
import '../utils/calendar_default_alarm.dart';
import '../utils/calendar_helper.dart';
import '../utils/checklist_edit.dart';
import '../utils/device_diagnostics.dart';
import '../utils/diary_sync_bridge.dart';
import '../utils/diary_tag.dart';
import '../utils/note_lock_settings.dart';
import '../utils/note_unlock_session.dart';
import '../utils/share_image_settings.dart';
import '../share_image/share_image_data.dart';
import '../share_image/share_image_card.dart';
import '../share_image/share_image_preview.dart';
import '../widgets/calendar_confirm_sheet.dart';
import '../widgets/swipe_dismiss_card.dart';
import 'accessibility_overlay.dart';
import 'overlay_constants.dart';
import 'overlay_data_client.dart';
import 'overlay_diary_reorder.dart';
import 'overlay_state_controller.dart';
import 'overlay_voice_memo.dart';
import 'widgets/big_bang_layer.dart';
import 'widgets/overlay_diary_card.dart';
import 'widgets/overlay_handle.dart';
import 'widgets/overlay_image_preview.dart';
import 'widgets/overlay_panel_header.dart';
import 'widgets/overlay_voice_memo_bar.dart';
import 'widgets/pro_locked_hint_pill.dart';
import 'widgets/undo_delete_pill.dart';

class OverlayHome extends StatefulWidget {
  const OverlayHome({super.key, this.onThemePrefsChanged});

  final VoidCallback? onThemePrefsChanged;

  @visibleForTesting
  static int? resolveTranscribedExpandId(
    List<Map<String, dynamic>> diaries,
    int? savedDiaryId,
  ) {
    if (savedDiaryId == null) return null;
    return diaries.any((d) => d['id'] == savedDiaryId) ? savedDiaryId : null;
  }

  @override
  State<OverlayHome> createState() => _OverlayHomeState();
}

enum _PanelAnimPhase { idle, expanding, collapsing }

enum _MetricsStage { idle, awaitingResize }

class _OverlayHomeState extends State<OverlayHome>
    with TickerProviderStateMixin {
  final OverlayStateController _controller = OverlayStateController();
  final OverlayDataClient _dataClient = OverlayDataClient();

  List<Map<String, dynamic>> _diaries = [];
  bool _loading = true;
  bool _error = false;
  int _lastSeenDiaryCounter = -1;
  bool _willCollapse = false;
  bool _willExpandEdgeLine = false;

  bool _sideLeft = false;

  int _handleSizePercent = OverlayConstants.handleSizeDefaultPercent;

  HandleTheme _handleTheme = HandleTheme.duo;

  VoiceMemoCapsuleStyle _voiceMemoCapsuleStyle = VoiceMemoCapsuleStyle.black;

  int _fontSizeStep = OverlayConstants.fontSizeStepDefault;

  DiaryTagStyleConfig _tagStyles = DiaryTagStyleConfig.defaults;

  int _panelMaxCards = OverlayConstants.panelMaxCardsDefault;

  bool _panelButtonsBottom = false;

  int _edgeLineMarginDp = OverlayConstants.edgeLineMarginDefault;

  double _fs(double base) => OverlayConstants.fontScaled(base, _fontSizeStep);

  final Set<int> _expandedIds = {};
  final Set<int> _archivingIds = {};
  final Set<int> _pinTogglingIds = {};
  final Set<int> _deleteConfirmIds = {};
  final Set<int> _swipeDeleteConfirmIds = {};
  final Map<int, Timer> _swipeDeleteConfirmTimers = {};
  int? _pendingExpandDiaryId;
  final Set<int> _deletingIds = {};

  _PendingSwipeDelete? _pendingSwipeDelete;

  int? _editingDiaryId;
  TextEditingController? _editController;
  String _editingOriginalContent = '';
  FocusNode? _editFocusNode;
  int? _pendingNewNoteId;

  String _prevEditText = '';

  bool _savingClipboard = false;

  bool _noteLockEnabled = true;
  bool _notesUnlocked = false;
  bool _unlockAuthInFlight = false;
  int? _pendingUnlockExpandId;
  int? _pendingUnlockReleaseId;

  Timer? _autoHideTimer;
  int _hideScheduleGeneration = 0;

  late final AnimationController _panelAnim;
  late final CurvedAnimation _panelAnimCurve;
  _PanelAnimPhase _panelAnimPhase = _PanelAnimPhase.idle;
  Completer<void>? _collapseSettled;

  _MetricsStage _metricsStage = _MetricsStage.idle;
  Size? _lastWindowConstraints;

  bool _windowRemoved = false;

  bool _revealGatePending = false;

  bool _proHintShown = false;

  String? _bigBangText;

  bool _bigBangDark = false;

  List<String> _previewImagePaths = const [];
  int _previewImageIndex = 0;

  int? _previewDiaryId;
  String? _previewOwnImagePath;

  final Set<int> _deletingImageIds = <int>{};

  ShareImageData? _shareImageData;

  final Set<int> _capturingImageIds = <int>{};

  String _lastBuildBranch = '';

  void _markBuildBranch(String branch) {
    if (_lastBuildBranch == branch) return;
    _lastBuildBranch = branch;
    log('🖼 [OverlayHome] 渲染分支 → $branch');
  }

  bool _handleOverlaySuppressed = false;

  late final AnimationController _postResizeFade;
  late final CurvedAnimation _postResizeFadeCurve;

  final OverlayVoiceMemoController _voiceMemo = OverlayVoiceMemoController();
  OverlayVoiceMemoState _lastVoiceMemoState = OverlayVoiceMemoState.idle;

  final AudioPlayer _audioPlayer = AudioPlayer();
  int? _playingDiaryId;
  bool _isPlaying = false;
  StreamSubscription<void>? _playerCompleteSub;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onStateChanged);
    _voiceMemo.addListener(_onVoiceMemoChanged);
    OnlineAsrUpgrade.instance.onContentReplaced = _onOnlineContentReplaced;
    unawaited(
      DeviceDiagnosticsLogger.logOnce(
        engine: 'overlay',
        fetch: AccessibilityOverlay.getDeviceDiagnostics,
      ),
    );
    _refreshOverlayConfig();
    _panelAnim = AnimationController(
      vsync: this,
      duration: OverlayConstants.panelSlideDuration,
    );
    _panelAnimCurve = CurvedAnimation(
      parent: _panelAnim,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _postResizeFade = AnimationController(
      vsync: this,
      duration: OverlayConstants.postResizeFadeDuration,
      value: 1,
    );
    _postResizeFadeCurve = CurvedAnimation(
      parent: _postResizeFade,
      curve: const Interval(0.625, 1.0, curve: Curves.easeOutCubic),
    );
    _panelAnim.addStatusListener(_onPanelAnimStatus);
    AccessibilityOverlay.setupNativeChannel(
      onExpand: () {
        if (!mounted) return;
        _windowRemoved = false;
        log('📩 [OverlayHome] 收到原生 expand 消息 → 展开面板');
        _expand();
      },
      onReset: _resetFromNative,
      onStartVoiceMemo: (hiddenReveal, ptt) async {
        if (!mounted) return;
        _windowRemoved = false;
        if (hiddenReveal) {
          _revealGatePending = true;
        }
        if (_editingDiaryId != null) {
          _cancelEdit();
        }
        await _refreshOverlayConfig();
        _stopAudioPlayback();
        final ok = await _voiceMemo.start(ptt: ptt);
        if (!mounted) return;
        if (ok) {
          await AccessibilityOverlay.voiceMemoStarted();
          if (!hiddenReveal) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              AccessibilityOverlay.voiceMemoUiReady();
            });
          }
        } else {
          await AccessibilityOverlay.voiceMemoFailed('start 失败（权限/互斥/录音器）');
        }
      },
      onStopVoiceMemo: () {
        if (!mounted) return;
        _voiceMemo.stop();
      },
      onNewNote: _onNewNote,
      onSaveClipboardNote: _onSaveClipboardNoteFromGesture,
      onSaveSharedNote: _onSaveSharedNoteFromShare,
      onShowProLockedHint: () {
        if (!mounted) return;
        _windowRemoved = false;
        setState(() => _proHintShown = true);
      },
      onRelockNotes: _onRelockNotes,
      onNoteUnlockResult: _onNoteUnlockResult,
      onScreenAutoHide: _onScreenAutoHide,
    );
    AccessibilityOverlay.notifyDartReady();
    _playerCompleteSub = _audioPlayer.onPlayerComplete.listen((_) {
      if (!mounted) return;
      print('🔊 [OverlayHome] 录音播放完成，状态归零');
      setState(() {
        _playingDiaryId = null;
        _isPlaying = false;
      });
    });
    _loadDiaries();
  }

  @override
  void dispose() {
    _autoHideTimer?.cancel();
    _hideScheduleGeneration++;
    _panelAnim.stop();
    _panelAnimCurve.dispose();
    _postResizeFadeCurve.dispose();
    _postResizeFade.dispose();
    _panelAnim.dispose();
    _controller.removeListener(_onStateChanged);
    _controller.dispose();
    _voiceMemo.removeListener(_onVoiceMemoChanged);
    _voiceMemo.dispose();
    if (OnlineAsrUpgrade.instance.onContentReplaced ==
        _onOnlineContentReplaced) {
      OnlineAsrUpgrade.instance.onContentReplaced = null;
    }
    _playerCompleteSub?.cancel();
    _audioPlayer.dispose();
    _finalizePendingSwipeDelete(silent: true);
    _clearSwipeDeleteConfirms();
    HardwareKeyboard.instance.removeHandler(_editKeyHandler);
    _editController?.dispose();
    _editFocusNode?.dispose();
    super.dispose();
  }

  void _onStateChanged() {
    final size = _controller.panelSize;
    log(
      '📐 [OverlayHome] 状态变化: ${_controller.state.name}, '
      'size=${size.width.toInt()}x${size.height.toInt()} → 发 resize',
    );
    AccessibilityOverlay.resizeOverlay(size.width.toInt(), size.height.toInt());
    if (mounted) {
      setState(() {});
    }
  }

  void _onVoiceMemoChanged() {
    if (!mounted) return;
    final prev = _lastVoiceMemoState;
    final cur = _voiceMemo.state;
    _lastVoiceMemoState = cur;
    if (cur != prev) {
      log('🎙️ [OverlayHome] 语音速记状态: ${prev.name} → ${cur.name}');
      if (cur == OverlayVoiceMemoState.recording ||
          cur == OverlayVoiceMemoState.transcribing) {
        if (cur == OverlayVoiceMemoState.transcribing && _revealGatePending) {
          _revealGatePending = false;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            AccessibilityOverlay.voiceMemoUiReady();
          });
        }
        _hideScheduleGeneration++;
        _autoHideTimer?.cancel();
        _autoHideTimer = null;
        _panelAnim.stop();
        _panelAnimPhase = _PanelAnimPhase.idle;
        _metricsStage = _MetricsStage.idle;
        _handleOverlaySuppressed = false;
        _postResizeFade
          ..stop()
          ..value = 1;
        AccessibilityOverlay.resizeOverlay(
          OverlayConstants.voiceMemoWindowWidth,
          OverlayConstants.voiceMemoWindowHeight,
        );
      } else if (prev == OverlayVoiceMemoState.transcribing) {
        if (_voiceMemo.consumeExpandOnFinish) {
          _voiceMemo.consumeExpandOnFinish = false;
          log('🔍 [OverlayHome] 语音搜索跳转成功，跳过切面板');
        } else {
          _pendingExpandDiaryId = _voiceMemo.takeSavedDiaryId();
          _expand();
        }
      }
    }
    setState(() {});
  }

  void _onOnlineContentReplaced() {
    if (!mounted) return;
    log('🌐 [OverlayHome] 在线识别结果落地，刷新卡片列表');
    unawaited(_loadDiaries(showLoading: false));
  }

  Future<void> _loadDiaries({bool showLoading = true}) async {
    if (showLoading && mounted) {
      setState(() {
        _loading = true;
      });
    }
    try {
      final data = await _dataClient.getDiaries(pinnedFirst: true);
      _noteLockEnabled = await NoteLockSettings.isEnabled();
      _notesUnlocked = await NoteUnlockSession.isUnlocked();
      if (mounted) {
        setState(() {
          _diaries = data;
          _loading = false;
          _error = false;
          final expandId = OverlayHome.resolveTranscribedExpandId(
            data,
            _pendingExpandDiaryId,
          );
          _pendingExpandDiaryId = null;
          if (expandId != null) {
            _expandedIds.add(expandId);
          }
        });
      }
    } catch (e) {
      print('❌ [OverlayHome] 加载日记失败: $e');
      if (mounted) {
        setState(() {
          _loading = false;
          _error = true;
        });
      }
    }
  }

  Future<void> _syncDiariesIfChanged() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final counter = DiarySyncBridge.current(prefs);
      if (counter == _lastSeenDiaryCounter) return;
      _lastSeenDiaryCounter = counter;
      await _loadDiaries(showLoading: false);
    } catch (e) {
      print('⚠️ [OverlayHome] 跨 engine 变更检查失败: $e');
      await _loadDiaries(showLoading: false);
    }
  }

  Future<void> _pullRefreshFromCloud() async {
    try {
      final config = await CloudSyncConfig.load();
      if (!config.isConfigured) {
        await AccessibilityOverlay.showToast('云同步未配置：设置 → 云端同步');
        return;
      }
      final result = await _dataClient.syncFromCloud();
      if (mounted) await _loadDiaries(showLoading: false);
      await AccessibilityOverlay.showToast(
        result.ok ? result.pullRefreshMessage : '同步失败：${result.message}',
      );
    } catch (e) {
      log('❌ [OverlayHome] 下拉云同步失败: $e');
      await AccessibilityOverlay.showToast('同步失败，请稍后重试');
    }
  }

  void _toggleExpand(int id) {
    final idx = _diaries.indexWhere((d) => d['id'] == id);
    if (idx >= 0 && _isLockedHidden(_diaries[idx])) {
      _pendingUnlockExpandId = id;
      _ensureNoteUnlocked();
      return;
    }
    setState(() {
      if (_expandedIds.contains(id)) {
        _expandedIds.remove(id);
      } else {
        _expandedIds.add(id);
      }
    });
  }

  bool _isLockedHidden(Map<String, dynamic> diary) {
    if (!_noteLockEnabled) return false;
    if (diary['is_locked'] != 1) return false;
    if (((diary['content'] as String?) ?? '').trim().isEmpty) return false;
    return !_notesUnlocked;
  }

  Future<bool> _ensureNoteUnlocked() async {
    if (!_noteLockEnabled || _notesUnlocked) return true;
    if (_unlockAuthInFlight) return false;
    _unlockAuthInFlight = true;
    try {
      await AccessibilityOverlay.requestUnlockAuth();
    } catch (e) {
      print('❌ [OverlayHome] 发起笔记认证失败: $e');
    } finally {
      _unlockAuthInFlight = false;
    }
    return false;
  }

  Future<void> _onRelockNotes() async {
    await NoteUnlockSession.revoke();
    if (!mounted) return;
    setState(() {
      _notesUnlocked = false;
      _pendingUnlockExpandId = null;
      _pendingUnlockReleaseId = null;
      _previewImagePaths = const [];
      _shareImageData = null;
      _expandedIds.removeWhere((id) {
        final idx = _diaries.indexWhere((d) => d['id'] == id);
        return idx >= 0 && _diaries[idx]['is_locked'] == 1;
      });
    });
    print('🔒 [OverlayHome] 锁屏重锁：已收起展开中的锁定卡片');
  }

  Future<void> _onNoteUnlockResult(bool success) async {
    if (!mounted) return;
    print('🔒 [OverlayHome] 笔记认证结果: success=$success');
    final releaseId = _pendingUnlockReleaseId;
    final expandId = _pendingUnlockExpandId;
    _pendingUnlockReleaseId = null;
    _pendingUnlockExpandId = null;
    if (!success) return;
    await NoteUnlockSession.extend();
    if (!mounted) return;
    setState(() {
      _notesUnlocked = true;
      if (expandId != null) {
        _expandedIds.add(expandId);
      }
    });
    if (releaseId != null) {
      try {
        await DbHelper().setDiaryLocked(releaseId, false);
        DiarySyncBridge.bump();
        if (!mounted) return;
        setState(() {
          final idx = _diaries.indexWhere((d) => d['id'] == releaseId);
          if (idx >= 0) {
            _diaries[idx] = {..._diaries[idx], 'is_locked': 0};
          }
          _expandedIds.remove(releaseId);
        });
        print('🔒 [OverlayHome] 认证成功，已解除锁定 id=$releaseId');
      } catch (e) {
        print('❌ [OverlayHome] 认证后解除锁定失败 id=$releaseId: $e');
      }
    }
  }

  Future<void> _toggleDiaryLock(Map<String, dynamic> diary) async {
    if (!_noteLockEnabled) return;
    final id = diary['id'] as int;
    final locked = diary['is_locked'] == 1;
    if (locked && !_notesUnlocked) {
      _pendingUnlockReleaseId = id;
      await _ensureNoteUnlocked();
      return;
    }
    if (!locked) {
      final secure = await AccessibilityOverlay.isDeviceSecure();
      if (!mounted) return;
      if (!secure) {
        await _showNoScreenLockDialog();
        return;
      }
    }
    AccessibilityOverlay.vibrateTick();
    try {
      await DbHelper().setDiaryLocked(id, !locked);
      DiarySyncBridge.bump();
      if (!mounted) return;
      setState(() {
        final idx = _diaries.indexWhere((d) => d['id'] == id);
        if (idx >= 0) {
          _diaries[idx] = {..._diaries[idx], 'is_locked': locked ? 0 : 1};
        }
        if (!locked) {
          _notesUnlocked = false;
          _expandedIds.remove(id);
          NoteUnlockSession.revoke();
        } else {
          _expandedIds.remove(id);
        }
      });
      print('🔒 [OverlayHome] 笔记锁定状态已切换 id=$id locked=${!locked}');
    } catch (e) {
      print('❌ [OverlayHome] 锁定状态切换失败 id=$id: $e');
    }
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
      await AccessibilityOverlay.openSecuritySettings();
    }
  }

  Future<void> _toggleArchive(
    Map<String, dynamic> diary,
    bool toArchived,
  ) async {
    final id = diary['id'] as int;
    if (_archivingIds.contains(id)) return;
    _archivingIds.add(id);
    try {
      final idx = _diaries.indexWhere((d) => d['id'] == id);
      if (idx >= 0) {
        setState(() {
          _diaries[idx] = {..._diaries[idx], 'is_archived': toArchived ? 1 : 0};
          _expandedIds.remove(id);
        });
      }
      _vibrate();
      if (toArchived) {
        await _dataClient.archiveDiary(id);
      } else {
        await _dataClient.restoreDiary(id);
      }
      DiarySyncBridge.bump();
      await Future.delayed(OverlayConstants.archiveRefreshDelay);
      await _loadDiaries(showLoading: false);
    } catch (e) {
      print('❌ [OverlayHome] 归档/恢复失败: $e');
      await _loadDiaries(showLoading: false);
    } finally {
      _archivingIds.remove(id);
    }
  }

  Future<void> _toggleDiaryPin(Map<String, dynamic> diary) async {
    final id = diary['id'] as int;
    final toPinned = (diary['is_pinned'] as int? ?? 0) != 1;
    if (_pinTogglingIds.contains(id)) return;
    _pinTogglingIds.add(id);
    try {
      final idx = _diaries.indexWhere((d) => d['id'] == id);
      if (idx >= 0) {
        setState(() {
          _diaries[idx] = {..._diaries[idx], 'is_pinned': toPinned ? 1 : 0};
          if (toPinned) _expandedIds.remove(id);
        });
      }
      _vibrate();
      await _dataClient.setDiaryPinned(id, toPinned);
      DiarySyncBridge.bump();
      print('📌 [OverlayHome] 日记置顶已落库 id=$id pinned=$toPinned');
      await _loadDiaries(showLoading: false);
    } catch (e) {
      print('❌ [OverlayHome] 置顶落库失败: $e');
      await _loadDiaries(showLoading: false);
    } finally {
      _pinTogglingIds.remove(id);
    }
  }

  Future<void> _toggleAudioPlay(Map<String, dynamic> diary) async {
    final id = diary['id'] as int;
    final path = diary['audio_path'] as String?;
    if (path == null || path.isEmpty) return;
    if (_isLockedHidden(diary)) {
      await _ensureNoteUnlocked();
      return;
    }
    AccessibilityOverlay.performHaptic('heavy');
    try {
      if (_playingDiaryId == id && _isPlaying) {
        await _audioPlayer.pause();
        if (mounted) setState(() => _isPlaying = false);
      } else if (_playingDiaryId == id && !_isPlaying) {
        await _audioPlayer.resume();
        if (mounted) setState(() => _isPlaying = true);
      } else {
        await _audioPlayer.stop();
        await _audioPlayer.play(DeviceFileSource(path));
        if (mounted) {
          setState(() {
            _playingDiaryId = id;
            _isPlaying = true;
          });
        }
        print('🔊 [OverlayHome] 播放录音 id=$id');
      }
    } catch (e) {
      print('❌ [OverlayHome] 播放失败 id=$id: $e');
      if (mounted) {
        setState(() {
          _playingDiaryId = null;
          _isPlaying = false;
        });
      }
    }
  }

  Future<void> _onCardDelete(Map<String, dynamic> diary) async {
    final id = diary['id'] as int;
    if (_isLockedHidden(diary)) {
      await _ensureNoteUnlocked();
      return;
    }
    if (!_deleteConfirmIds.contains(id)) {
      setState(() => _deleteConfirmIds.add(id));
      AccessibilityOverlay.vibrateTick();
      return;
    }
    if (_deletingIds.contains(id)) return;
    _deletingIds.add(id);
    try {
      await _deleteDiaryConfirmed(diary);
    } finally {
      _deletingIds.remove(id);
    }
  }

  Future<void> _deleteDiaryConfirmed(Map<String, dynamic> diary) async {
    final id = diary['id'] as int;
    try {
      if (_playingDiaryId == id) {
        await _stopAudioPlayback();
      }
      AccessibilityOverlay.vibrateTick();
      await _dataClient.deleteDiary(
        id,
        diary['audio_path'] as String?,
        imagePath: diary['image_path'] as String?,
      );
      DiarySyncBridge.bump();
      _deleteConfirmIds.remove(id);
      _expandedIds.remove(id);
      _previewImagePaths = const [];
      _shareImageData = null;
      await _loadDiaries(showLoading: false);
    } catch (e) {
      print('❌ [OverlayHome] 删除日记失败: $e');
      await _loadDiaries(showLoading: false);
    }
  }

  Future<bool> _onSwipeDeleteIntercept(Map<String, dynamic> diary) async {
    final id = diary['id'] as int;
    if ((diary['is_archived'] as int? ?? 0) == 1) return false;
    if (_isLockedHidden(diary)) return false;
    bool twoStep = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      twoStep =
          (prefs.getBool(OverlayConstants.swipeDeletePrefKey) ?? false) &&
          (prefs.getBool(OverlayConstants.swipeDeleteConfirmPrefKey) ?? false);
    } catch (e) {
      print('⚠️ [OverlayHome] 读滑动删除二次确认开关失败（按单次划走放行）: $e');
      return false;
    }
    if (!twoStep) return false;
    if (_swipeDeleteConfirmIds.contains(id)) {
      _swipeDeleteConfirmTimers.remove(id)?.cancel();
      log('🗑️ [OverlayHome] 二次确认通过，保持收起态划走 id=$id');
      return false;
    }
    setState(() => _swipeDeleteConfirmIds.add(id));
    _swipeDeleteConfirmTimers[id] = Timer(
      OverlayConstants.swipeDeleteConfirmWindow,
      () => _cancelSwipeDeleteConfirm(id),
    );
    log('🛡️ [OverlayHome] 第一次划走被二次确认拦下 id=$id');
    return true;
  }

  void _cancelSwipeDeleteConfirm(int id) {
    _swipeDeleteConfirmTimers.remove(id)?.cancel();
    if (!_swipeDeleteConfirmIds.contains(id)) return;
    setState(() => _swipeDeleteConfirmIds.remove(id));
  }

  void _clearSwipeDeleteConfirms() {
    for (final timer in _swipeDeleteConfirmTimers.values) {
      timer.cancel();
    }
    _swipeDeleteConfirmTimers.clear();
    _swipeDeleteConfirmIds.clear();
  }

  Future<void> _onCardSwipeDismissed(Map<String, dynamic> diary) async {
    final id = diary['id'] as int;
    final isArchived = (diary['is_archived'] as int? ?? 0) == 1;
    bool swipeDelete = false;
    if (!isArchived) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.reload();
        swipeDelete =
            prefs.getBool(OverlayConstants.swipeDeletePrefKey) ?? false;
      } catch (e) {
        print('⚠️ [OverlayHome] 读滑动删除开关失败（按归档兜底）: $e');
      }
    }
    if ((isArchived || swipeDelete) && _isLockedHidden(diary)) {
      await _ensureNoteUnlocked();
      return;
    }
    final debouncing = (isArchived || swipeDelete)
        ? _deletingIds
        : _archivingIds;
    if (debouncing.contains(id)) return;
    debouncing.add(id);
    try {
      if (_editingDiaryId == id) {
        _cancelEdit();
      }
      setState(() {
        _diaries.removeWhere((d) => d['id'] == id);
        _expandedIds.remove(id);
        _deleteConfirmIds.remove(id);
        _swipeDeleteConfirmTimers.remove(id)?.cancel();
        _swipeDeleteConfirmIds.remove(id);
      });
      if (isArchived) {
        await _deleteDiaryConfirmed(diary);
      } else if (swipeDelete) {
        await _swipeDeleteWithUndo(diary);
      } else {
        _vibrate();
        await _dataClient.archiveDiary(id);
        DiarySyncBridge.bump();
        await Future.delayed(OverlayConstants.archiveRefreshDelay);
        await _loadDiaries(showLoading: false);
      }
    } catch (e) {
      print('❌ [OverlayHome] 划走归档/删除失败 id=$id: $e');
      await _loadDiaries(showLoading: false);
    } finally {
      debouncing.remove(id);
    }
  }

  Future<void> _swipeDeleteWithUndo(Map<String, dynamic> diary) async {
    _finalizePendingSwipeDelete();
    final id = diary['id'] as int;
    try {
      if (_playingDiaryId == id) {
        await _stopAudioPlayback();
      }
      AccessibilityOverlay.vibrateTick();
      var freshRow = diary;
      try {
        final row = await DbHelper().getDiaryById(id);
        if (row != null) freshRow = row;
      } catch (e) {
        print('⚠️ [OverlayHome] 滑删前读最新行失败，回退内存快照 id=$id: $e');
      }
      await _dataClient.deleteDiaryRowOnly(id);
      DiarySyncBridge.bump();
      _pendingSwipeDelete = _PendingSwipeDelete(
        row: Map<String, dynamic>.of(freshRow),
        timer: Timer(
          OverlayConstants.swipeDeleteUndoWindow,
          _finalizePendingSwipeDelete,
        ),
      );
      setState(() {});
    } catch (e) {
      print('❌ [OverlayHome] 滑动删除失败 id=$id: $e');
      await _loadDiaries(showLoading: false);
    }
  }

  void _finalizePendingSwipeDelete({bool silent = false}) {
    final pending = _pendingSwipeDelete;
    if (pending == null) return;
    pending.timer.cancel();
    _pendingSwipeDelete = null;
    unawaited(
      _dataClient.deleteAudioFile(pending.row['audio_path'] as String?),
    );
    unawaited(
      _dataClient.deleteImageFile(pending.row['image_path'] as String?),
    );
    unawaited(
      CalendarEventActions.deleteCalendarEvent(
        pending.row['calendar_event_id'] as int?,
      ),
    );
    if (!silent && mounted) setState(() {});
  }

  Future<void> _undoSwipeDelete() async {
    final pending = _pendingSwipeDelete;
    if (pending == null) return;
    pending.timer.cancel();
    setState(() => _pendingSwipeDelete = null);
    try {
      await _dataClient.restoreDeletedDiary(pending.row);
      DiarySyncBridge.bump();
      _vibrate();
    } catch (e) {
      print('❌ [OverlayHome] 撤销删除失败: $e');
    }
    await _loadDiaries(showLoading: false);
  }

  void _onCardDeleteCancel(int id) {
    setState(() => _deleteConfirmIds.remove(id));
  }

  Future<void> _setDiaryTag(int id, String? tag) async {
    try {
      await DbHelper().updateDiaryTag(id, tag);
      DiarySyncBridge.bump();
      if (!mounted) return;
      final idx = _diaries.indexWhere((d) => d['id'] == id);
      setState(() {
        if (idx >= 0) {
          _diaries[idx] = {..._diaries[idx], 'tag': tag};
        }
      });
      _vibrate();
      print('🏷️ [OverlayHome] 日记标注已更新 id=$id tag=$tag');
    } catch (e) {
      print('❌ [OverlayHome] 标注写入失败 id=$id: $e');
      await _loadDiaries(showLoading: false);
    }
  }

  Future<void> _onReorderDiary(int oldIndex, int newIndex) async {
    final reordered = reorderActiveItems<Map<String, dynamic>>(
      items: _diaries,
      isArchived: (d) => (d['is_archived'] as int? ?? 0) == 1,
      isPinned: (d) => (d['is_pinned'] as int? ?? 0) == 1,
      oldIndex: oldIndex,
      newIndex: newIndex,
    );
    if (identical(reordered, _diaries)) return;
    setState(() => _diaries = reordered);
    try {
      final activeIds = [
        for (final d in reordered)
          if ((d['is_archived'] as int? ?? 0) != 1) d['id'] as int,
      ];
      await DbHelper().reorderActiveDiaries(activeIds);
      DiarySyncBridge.bump();
      print('↕️ [OverlayHome] 活跃区排序已落库 $oldIndex→$newIndex');
    } catch (e) {
      print('❌ [OverlayHome] 排序落库失败: $e');
      await _loadDiaries(showLoading: false);
    }
  }

  Future<void> _onCardLinkTap(String url) async {
    log('🔗 [OverlayHome] 链接点击: $url');
    try {
      final ok = await AccessibilityOverlay.openUrl(url: url);
      if (!ok) log('⚠️ [OverlayHome] 打开链接失败: $url');
    } catch (e) {
      log('❌ [OverlayHome] 打开链接异常: $e');
    }
  }

  Future<void> _onCardCopy(Map<String, dynamic> diary) async {
    if (_isLockedHidden(diary)) {
      await _ensureNoteUnlocked();
      return;
    }
    final content = (diary['content'] as String?) ?? '';
    print('📋 [OverlayHome] 复制按钮点击 (len=${content.length})');
    try {
      final ok = await AccessibilityOverlay.copyText(content);
      if (!mounted) return;
      if (ok) {
        log('✅ [OverlayHome] 已复制到剪贴板，收起面板');
        _collapse(source: '复制完成');
      } else {
        print('❌ [OverlayHome] 原生写剪贴板返回失败');
      }
    } catch (e) {
      print('❌ [OverlayHome] 复制失败: $e');
    }
  }

  Future<void> _onCardCopyLongPress(Map<String, dynamic> diary) async {
    AccessibilityOverlay.performHaptic('click');
    if (_isLockedHidden(diary)) {
      await _ensureNoteUnlocked();
      return;
    }
    final id = diary['id'] as int;
    if (_capturingImageIds.contains(id)) return;
    _capturingImageIds.add(id);
    print('📷 [OverlayHome] 复制按钮长按：准备截图 id=$id');
    try {
      _collapse(source: '截图附件');
      final collapseDone = _collapseSettled?.future;
      if (collapseDone != null) {
        await collapseDone.timeout(
          const Duration(milliseconds: 1200),
          onTimeout: () {},
        );
      }
      if (!mounted) return;

      final appDir = await getApplicationDocumentsDirectory();
      final folder = Directory(p.join(appDir.path, 'diary_images'));
      if (!await folder.exists()) {
        await folder.create(recursive: true);
      }
      final targetPath = p.join(
        folder.path,
        'diary_${id}_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );

      final raw = await AccessibilityOverlay.captureScreenshot(targetPath);
      if (!mounted) return;
      final success = raw?['success'] == true;
      if (!success) {
        final code = raw?['error']?.toString();
        print('❌ [OverlayHome] 截图附件失败（code=$code）');
        await AccessibilityOverlay.showToast(_screenshotErrorMessage(code));
        return;
      }

      final oldImagePath = diary['image_path'] as String?;
      await DbHelper().updateDiaryImage(id, targetPath);
      if (oldImagePath != null &&
          oldImagePath.isNotEmpty &&
          oldImagePath != targetPath) {
        await _dataClient.deleteImageFile(oldImagePath);
      }
      DiarySyncBridge.bump();
      AccessibilityOverlay.vibrateTick();
      print('✅ [OverlayHome] 截图附件已保存 id=$id path=$targetPath');
      await AccessibilityOverlay.showToast('截图已保存为附件');
      await _loadDiaries(showLoading: false);
      if (!await _shouldExpandAfterScreenshot()) return;
      if (!mounted) return;
      setState(() => _expandedIds.add(id));
      print('📷 [OverlayHome] 截图后按设置展开面板 id=$id');
      await _expand();
    } catch (e) {
      print('❌ [OverlayHome] 截图附件流程异常: $e');
      await AccessibilityOverlay.showToast('截图失败，请重试');
    } finally {
      _capturingImageIds.remove(id);
    }
  }

  String _screenshotErrorMessage(String? code) {
    switch (code) {
      case 'unsupported_os':
        return '截图附件需要 Android 11 及以上系统';
      case 'no_capability':
        return '请重新开启无障碍服务后再试';
      case 'interval_time_short':
        return '操作太快，请稍后再试';
      case 'busy':
        return '正在截图，请稍候';
      case 'timeout':
        return '截图超时，请重试';
      default:
        return '截图失败，请重试';
    }
  }

  Future<bool> _shouldExpandAfterScreenshot() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      return prefs.getBool(OverlayConstants.screenshotExpandCardPrefKey) ??
          false;
    } catch (e) {
      print('⚠️ [OverlayHome] 读取截图后展开设置失败: $e');
      return false;
    }
  }

  Future<List<String>> _existingImagePaths(List<String> candidates) async {
    final existing = <String>[];
    for (final path in candidates) {
      try {
        if (await File(path).exists()) existing.add(path);
      } catch (e) {
        print('⚠️ [OverlayHome] 检查图片附件失败（$path）: $e');
      }
    }
    return existing;
  }

  Future<void> _openImagePreview(Map<String, dynamic> diary) async {
    if (_isLockedHidden(diary)) {
      await _ensureNoteUnlocked();
      return;
    }
    final candidates = await _dataClient.getDiaryImagePaths(diary);
    final existing = await _existingImagePaths(candidates);
    if (existing.isEmpty) {
      print('⚠️ [OverlayHome] 图片附件文件不存在: $candidates');
      await AccessibilityOverlay.showToast('图片文件已不存在');
      return;
    }
    if (!mounted) return;
    AccessibilityOverlay.performHaptic('tick');
    setState(() {
      _previewImagePaths = existing;
      _previewImageIndex = 0;
      _previewDiaryId = diary['id'] as int?;
      final own = diary['image_path'] as String?;
      _previewOwnImagePath = own != null && existing.contains(own) ? own : null;
    });
  }

  Future<void> _onDeleteOwnPreviewImage() async {
    final id = _previewDiaryId;
    final path = _previewOwnImagePath;
    if (id == null || path == null) return;
    if (_deletingImageIds.contains(id)) return;
    _deletingImageIds.add(id);
    print('🗑️ [OverlayHome] 预览层删除截图 id=$id path=$path');
    try {
      await DbHelper().updateDiaryImage(id, null);
      await _dataClient.deleteImageFile(path);
      DiarySyncBridge.bump();
      if (!mounted) return;
      setState(() {
        _previewImagePaths = const [];
        _previewImageIndex = 0;
        _previewDiaryId = null;
        _previewOwnImagePath = null;
      });
      AccessibilityOverlay.vibrateTick();
      await AccessibilityOverlay.showToast('截图已删除');
      await _loadDiaries(showLoading: false);
    } catch (e) {
      print('❌ [OverlayHome] 预览层删除截图失败: $e');
      await AccessibilityOverlay.showToast('删除失败，请重试');
    } finally {
      _deletingImageIds.remove(id);
    }
  }

  Future<void> _onForeignPreviewImageTap() async {
    await AccessibilityOverlay.showToast('这张来自电脑端，请在电脑端删除');
  }

  Future<void> _onCardShareToAI(Map<String, dynamic> diary) async {
    if (_isLockedHidden(diary)) {
      await _ensureNoteUnlocked();
      return;
    }
    final content = (diary['content'] as String?) ?? '';
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final appId = prefs.getString('selected_ai_app') ?? 'chatgpt';
      final app = await AIApp.resolveAppById(appId) ?? AIApp.defaultApp;
      final copied = await AccessibilityOverlay.copyText(content);
      if (!mounted) return;
      if (!copied) {
        print('❌ [OverlayHome] AI 对话中止：剪贴板写入失败 (len=${content.length})，不跳转');
        return;
      }
      final launched = await AccessibilityOverlay.launchApp(
        name: app.name,
        packageName: app.id == 'wechat' ? '' : app.packageName,
        scheme: app.scheme,
        url: app.url,
      );
      if (!mounted) return;
      // ignore: avoid_print
      print(
        launched
            ? '📤 [OverlayHome] 已复制并跳转 ${app.name}，收起面板 (len=${content.length})'
            : '❌ [OverlayHome] AI 应用拉起失败（原生已 Toast 提示）: ${app.name}',
      );
      if (launched) _collapse(source: 'AI对话跳转');
    } catch (e) {
      print('❌ [OverlayHome] AI 对话失败: $e');
    }
  }

  Future<void> _onCardShareImage(Map<String, dynamic> diary) async {
    AccessibilityOverlay.performHaptic('click');
    if (_isLockedHidden(diary)) {
      await _ensureNoteUnlocked();
      return;
    }
    if ((diary['content'] as String?)?.isEmpty ?? true) return;
    try {
      final rows = await _dataClient.getDiaries();
      final nickname = await ShareImageSettings.nickname();
      final imagePaths = await _existingImagePaths(
        await _dataClient.getDiaryImagePaths(diary),
      );
      final data = ShareImageData.build(
        diaryRow: diary,
        allRows: rows,
        nicknameRaw: nickname,
        imagePaths: imagePaths,
      );
      if (data == null) {
        print('⚠️ [OverlayHome] 分享图数据构建失败，放弃打开预览');
        return;
      }
      if (!mounted) return;
      final template = ShareImageTemplate.fromId(
        await ShareImageSettings.templateId(),
      );
      if (!mounted) return;
      setState(() => _shareImageData = data);
      _shareImageTemplateForMount = template;
      print('🖼 [OverlayHome] 分享图预览已挂载 (len=${data.content.length})');
    } catch (e) {
      print('❌ [OverlayHome] 打开分享图预览失败: $e');
    }
  }

  ShareImageTemplate _shareImageTemplateForMount = ShareImageTemplate.quote;

  Future<void> _onCardAlarm(Map<String, dynamic> diary) async {
    final content = (diary['content'] as String?) ?? '';
    print('⏰ [OverlayHome] 闹钟按钮点击 (len=${content.length})');
    if (_isLockedHidden(diary)) {
      await _ensureNoteUnlocked();
      return;
    }
    try {
      final perms = await AccessibilityOverlay.checkAlarmPermissions();
      if (!mounted) return;
      if (perms == null || !perms.calendar) {
        print('⏰ [OverlayHome] 日历权限缺失，收起面板后拉起主 App 授权');
        _collapse(source: '日历权限路径');
        final collapseDone = _collapseSettled?.future;
        if (collapseDone != null) {
          await collapseDone.timeout(
            const Duration(milliseconds: 1200),
            onTimeout: () {},
          );
        }
        if (!mounted) return;
        await AccessibilityOverlay.requestCalendarPermission();
        return;
      }
      final parsed = await CalendarHelper.extractBestTime(content);
      if (!mounted) return;
      final initial = parsed?.time ?? CalendarHelper.defaultPrefillTime();
      final title = CalendarHelper.buildEventTitle(content, parsed?.entity);
      final defaultAlarmOn = await CalendarDefaultAlarm.defaultEnabled();
      final result = await showCalendarConfirmSheet(
        context,
        eventTitle: title,
        initialTime: initial,
        recognizedPhrase: parsed?.entity.text,
        alarmAvailable: perms.notification,
        defaultAlarmOn: defaultAlarmOn,
        onHaptic: AccessibilityOverlay.performHaptic,
      );
      if (!mounted || result == null) return;
      final res = await AccessibilityOverlay.addCalendarEvent(
        time: result.time,
        title: title,
        enableAlarm: result.enableAlarm,
      );
      if (!mounted) return;
      if (res.code == 'ok') {
        print('⏰ [OverlayHome] 日历事件已写入 @ ${result.time}，标题「$title」');
        int? previousEventId;
        try {
          previousEventId =
              (await DbHelper().getDiaryById(
                    diary['id'] as int,
                  ))?['calendar_event_id']
                  as int?;
        } catch (e) {
          print('⚠️ [OverlayHome] 读取本笔记原日历事件失败: $e');
        }
        var associationSaved = false;
        try {
          await DbHelper().setDiaryCalendarEventId(
            diary['id'] as int,
            res.eventId,
          );
          associationSaved = true;
        } catch (e) {
          print('⚠️ [OverlayHome] 回填日历事件关联失败: $e');
        }
        if (associationSaved &&
            previousEventId != null &&
            res.eventId != null &&
            previousEventId != res.eventId) {
          await CalendarEventActions.deleteCalendarEvent(previousEventId);
        }
        AccessibilityOverlay.vibrateTick();
        _collapse(source: '写日历完成');
      } else {
        print('❌ [OverlayHome] 写日历失败（码 ${res.code}，原生已 Toast 提示）');
      }
    } catch (e) {
      print('❌ [OverlayHome] 闹钟流程失败: $e');
    }
  }

  Future<void> _enterEdit(
    Map<String, dynamic> diary,
    int charOffset, {
    bool allowEmpty = false,
  }) async {
    final id = diary['id'] as int;
    final content = (diary['content'] as String?) ?? '';
    if (_isLockedHidden(diary)) {
      await _ensureNoteUnlocked();
      return;
    }
    if (charOffset < 0) return;
    if (content.isEmpty && !allowEmpty) return;
    if (_editingDiaryId == id) return;
    if (_editingDiaryId != null) {
      print('✏️ [OverlayHome] 切换编辑卡，丢弃旧编辑 id=$_editingDiaryId');
    }
    _deleteConfirmIds.clear();
    _clearSwipeDeleteConfirms();
    final offset = charOffset.clamp(0, content.length);
    _editController?.dispose();
    _editController = TextEditingController(text: content)
      ..selection = TextSelection.collapsed(offset: offset);
    _editController!.addListener(_onEditTextChanged);
    _prevEditText = content;
    _editingOriginalContent = content;
    _editFocusNode ??= FocusNode();
    _editingDiaryId = id;
    HardwareKeyboard.instance.addHandler(_editKeyHandler);
    try {
      await AccessibilityOverlay.updateFlag('focuspointer');
    } catch (e) {
      print('⚠️ [OverlayHome] 切 focuspointer flag 失败 id=$id: $e');
    }
    if (!mounted || _editingDiaryId != id) return;
    print('✏️ [OverlayHome] 进入编辑 id=$id 光标偏移=$offset/${content.length}');
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _editingDiaryId != id) return;
      _editFocusNode?.requestFocus();
    });
  }

  bool _editKeyHandler(KeyEvent event) {
    if (_editingDiaryId == null) return false;
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.goBack) {
      _cancelEdit();
      return true;
    }
    return false;
  }

  Future<void> _saveEdit() async {
    final id = _editingDiaryId;
    final controller = _editController;
    if (id == null || controller == null) return;
    final newContent = removeEmptyChecklistLines(controller.text).trim();
    if (newContent.isEmpty) {
      if (id == _pendingNewNoteId) {
        print('✏️ [OverlayHome] 新增笔记保存为空，删占位行 id=$id');
        _pendingNewNoteId = null;
        _dataClient.deleteDiary(id, null);
        DiarySyncBridge.bump();
        _diaries.removeWhere((d) => d['id'] == id);
        _exitEdit();
        AccessibilityOverlay.vibrateTick();
        return;
      }
      print('✏️ [OverlayHome] 保存内容为空，视同取消编辑 id=$id');
      _cancelEdit();
      return;
    }
    try {
      await DbHelper().updateDiary(id, newContent);
      _learnFromEdit(_editingOriginalContent, newContent);
      DiarySyncBridge.bump();
      final idx = _diaries.indexWhere((d) => d['id'] == id);
      if (idx >= 0) {
        _diaries[idx] = {..._diaries[idx], 'content': newContent};
      }
      if (id == _pendingNewNoteId) {
        _pendingNewNoteId = null;
      }
      print('✅ [OverlayHome] 日记编辑已保存 id=$id (len=${newContent.length})');
      _exitEdit();
      AccessibilityOverlay.vibrateTick();
    } catch (e) {
      print('❌ [OverlayHome] 保存编辑失败 id=$id: $e');
    }
  }

  void _learnFromEdit(String original, String edited) {
    if (original.isEmpty || original == edited) return;
    ContextCorrector.instance.learnFromEdit(original, edited);
    print('🧠 [OverlayHome] 编辑学习已触发: $original → $edited');
  }

  void _cancelEdit() {
    final id = _editingDiaryId;
    if (id == null) return;
    print('✏️ [OverlayHome] 取消编辑 id=$id');
    if (id == _pendingNewNoteId &&
        removeEmptyChecklistLines(_editController?.text ?? '').trim().isEmpty) {
      _pendingNewNoteId = null;
      _dataClient.deleteDiary(id, null);
      DiarySyncBridge.bump();
      _diaries.removeWhere((d) => d['id'] == id);
    }
    _exitEdit();
  }

  void _exitEdit() {
    HardwareKeyboard.instance.removeHandler(_editKeyHandler);
    _editFocusNode?.unfocus();
    AccessibilityOverlay.updateFlag('default');
    _editController?.removeListener(_onEditTextChanged);
    _editController?.dispose();
    _editController = null;
    _editingDiaryId = null;
    if (mounted) {
      setState(() {});
    }
  }

  bool _dismissKeyboardIfEditing() {
    if (_editingDiaryId == null) return false;
    _editFocusNode?.unfocus();
    return true;
  }

  void _onEditTextChanged() {
    final controller = _editController;
    if (controller == null) return;
    final old = _prevEditText;
    final cur = controller.text;
    _prevEditText = cur;
    final adjusted = checklistAdjustedValue(old, cur);
    if (adjusted != null) {
      controller.value = adjusted;
    }
  }

  void _insertChecklistInEdit() {
    final controller = _editController;
    if (_editingDiaryId == null || controller == null) return;
    final selection = controller.selection;
    final cursor = (selection.isValid && selection.baseOffset >= 0)
        ? selection.baseOffset
        : controller.text.length;
    final (newText, newCursor) = insertChecklistAtCursor(
      controller.text,
      cursor,
    );
    if (newText == controller.text) return;
    controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newCursor),
    );
    AccessibilityOverlay.vibrateTick();
    print('☑️ [OverlayHome] 插入待办清单项 id=$_editingDiaryId 光标=$newCursor');
  }

  Future<void> _toggleChecklistItem(
    int diaryId,
    String content,
    int rawLineIndex,
  ) async {
    final newContent = toggleChecklistLine(content, rawLineIndex);
    if (newContent == content) return;
    final idx = _diaries.indexWhere((d) => d['id'] == diaryId);
    if (idx >= 0) {
      setState(() {
        _diaries[idx] = {..._diaries[idx], 'content': newContent};
      });
    }
    try {
      await DbHelper().updateDiary(diaryId, newContent);
      DiarySyncBridge.bump();
      _vibrate();
      print('☑️ [OverlayHome] 清单项勾选切换 id=$diaryId 行=$rawLineIndex');
    } catch (e) {
      print('❌ [OverlayHome] 清单勾选写库失败 id=$diaryId: $e');
      await _loadDiaries(showLoading: false);
    }
  }

  Future<void> _startNewNote() async {
    if (_editingDiaryId != null) return;
    if (_voiceMemo.state != OverlayVoiceMemoState.idle) return;
    try {
      final newId = await _dataClient.insertDiary('');
      DiarySyncBridge.bump();
      if (!mounted) return;
      _pendingNewNoteId = newId;
      await _loadDiaries(showLoading: false);
      if (!mounted || _controller.isCollapsed) return;
      final idx = _diaries.indexWhere((d) => d['id'] == newId);
      if (idx < 0) return;
      _expandedIds.add(newId);
      print('📝 [OverlayHome] 新增笔记占位行 id=$newId，进入编辑态');
      _enterEdit(_diaries[idx], 0, allowEmpty: true);
    } catch (e) {
      print('❌ [OverlayHome] 新增笔记失败: $e');
    }
  }

  Future<void> _onNewNote() async {
    if (!mounted) return;
    _windowRemoved = false;
    if (_voiceMemo.state != OverlayVoiceMemoState.idle) return;
    final alreadyExpanded =
        _controller.isExpanded && _panelAnimPhase == _PanelAnimPhase.idle;
    if (!alreadyExpanded) {
      await _expand();
      if (!mounted) return;
    }
    _startNewNote();
  }

  Future<void> _onSaveClipboardNoteFromGesture(bool ephemeral) async {
    if (!mounted) return;
    _windowRemoved = false;
    try {
      await _saveClipboardToNote(haptic: false);
    } finally {
      await AccessibilityOverlay.clipboardNoteDone();
    }
    print('📋 [OverlayHome] 手势剪贴板笔记处理完毕（ephemeral=$ephemeral）');
  }

  Future<void> _onSaveSharedNoteFromShare(String text, bool ephemeral) async {
    if (!mounted) return;
    if (_voiceMemo.state != OverlayVoiceMemoState.idle) return;
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      await AccessibilityOverlay.sharedNoteDone();
      return;
    }
    try {
      final newId = await _dataClient.insertDiary(trimmed);
      DiarySyncBridge.bump();
      if (!mounted) return;
      if (_editingDiaryId == null) {
        await _loadDiaries(showLoading: false);
      }
      await AccessibilityOverlay.showToast('已存入声物记');
      print(
        '📝 [OverlayHome] 分享文本已静默落库 id=$newId '
        '(len=${trimmed.length}, ephemeral=$ephemeral)',
      );
    } catch (e) {
      print('❌ [OverlayHome] 分享文本落库失败: $e');
      await AccessibilityOverlay.showToast('保存失败，请重试');
    } finally {
      await AccessibilityOverlay.sharedNoteDone();
    }
  }

  Future<void> _saveClipboardToNote({bool haptic = true}) async {
    if (_savingClipboard) return;
    if (_voiceMemo.state != OverlayVoiceMemoState.idle) return;
    if (_editingDiaryId != null) {
      await AccessibilityOverlay.showToast('先完成当前编辑');
      return;
    }
    _savingClipboard = true;
    try {
      final raw = await AccessibilityOverlay.readClipboard();
      final text = raw?.trim() ?? '';
      if (text.isEmpty) {
        await AccessibilityOverlay.showToast('剪贴板里没有可保存的文字');
        return;
      }
      final newId = await _dataClient.insertDiary(text);
      DiarySyncBridge.bump();
      if (haptic) _vibrate();
      if (!mounted) return;
      await _loadDiaries(showLoading: false);
      if (!mounted) return;
      if (_diaries.any((d) => d['id'] == newId)) {
        setState(() => _expandedIds.add(newId));
      }
      await AccessibilityOverlay.showToast('已保存到随手记');
      print('📋 [OverlayHome] 剪贴板存为笔记 id=$newId (len=${text.length})');
    } catch (e) {
      print('❌ [OverlayHome] 剪贴板存为笔记失败: $e');
      await AccessibilityOverlay.showToast('保存失败，请重试');
    } finally {
      _savingClipboard = false;
    }
  }

  Future<void> _stopAudioPlayback() async {
    if (_playingDiaryId == null) return;
    print('🔊 [OverlayHome] 停止播放 id=$_playingDiaryId');
    if (mounted) {
      setState(() {
        _playingDiaryId = null;
        _isPlaying = false;
      });
    }
    try {
      await _audioPlayer.stop();
    } catch (e) {
      print('❌ [OverlayHome] 停止播放失败: $e');
    }
  }

  Future<void> _vibrate() async {
    try {
      if (await Vibration.hasVibrator() == true) {
        Vibration.vibrate(duration: 20, amplitude: 50);
      }
    } catch (e) {
      print('OverlayHome 震动失败: $e');
    }
  }

  void _toggleExpandAll() {
    final allIds = _diaries.map((d) => d['id'] as int).toSet();
    final expandAll = !(allIds.isNotEmpty && _expandedIds.containsAll(allIds));
    setState(() {
      if (expandAll) {
        _expandedIds
          ..clear()
          ..addAll(allIds);
      } else {
        _expandedIds.clear();
      }
    });
    unawaited(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(OverlayConstants.expandAllCardsPrefKey, expandAll);
      } catch (e) {
        print('⚠️ [OverlayHome] 持久化「全部展开」状态失败: $e');
      }
    }());
  }

  Future<void> _openDiaryPage() async {
    print('📖 [OverlayHome] 打开主 App 随手记按钮点击');
    if (_editingDiaryId != null) {
      await _saveEdit();
      if (!mounted || _editingDiaryId != null) return;
    }
    _collapse(source: '打开随手记');
    final collapseDone = _collapseSettled?.future;
    if (collapseDone != null) {
      await collapseDone.timeout(
        const Duration(milliseconds: 1200),
        onTimeout: () {},
      );
    }
    if (!mounted) return;
    try {
      final ok = await AccessibilityOverlay.openDiaryPage();
      if (!mounted) return;
      if (!ok) print('❌ [OverlayHome] 拉起主 App 失败（原生已 Toast 提示）');
    } catch (e) {
      print('❌ [OverlayHome] 拉起主 App 随手记失败: $e');
    }
  }

  Future<void> _waitForBlankFramePresented() async {
    final completer = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      WidgetsBinding.instance.scheduleFrame();
      WidgetsBinding.instance.addPostFrameCallback((_) => completer.complete());
    });
    try {
      await completer.future.timeout(const Duration(milliseconds: 300));
    } catch (_) {
      log('⚠️ [OverlayHome] 空白帧等待超时（300ms），继续走 resize 保功能');
    }
  }

  void _maybeAdvanceMetricsStage(BoxConstraints constraints) {
    if (_windowRemoved) return;
    final size = Size(constraints.maxWidth, constraints.maxHeight);
    final last = _lastWindowConstraints;
    _lastWindowConstraints = size;
    if (_metricsStage != _MetricsStage.awaitingResize) return;
    if (last == null || last == size) return;
    _metricsStage = _MetricsStage.idle;
    log(
      '📐 [OverlayHome] resize 已落地: '
      '${last.width.toStringAsFixed(1)}x${last.height.toStringAsFixed(1)} → '
      '${size.width.toStringAsFixed(1)}x${size.height.toStringAsFixed(1)}，恢复渲染',
    );
    final shrinking = size.width < last.width && size.height < last.height;
    if (shrinking) {
      _postResizeFade.forward(from: 0);
    } else {
      _postResizeFade
        ..stop()
        ..value = 1;
    }
    if (_panelAnimPhase == _PanelAnimPhase.expanding) {
      _panelAnim.forward();
    }
  }

  void _onPanelAnimStatus(AnimationStatus status) {
    log('🎬 [OverlayHome] 面板动画回调: $status, phase=$_panelAnimPhase');
    if (status == AnimationStatus.completed &&
        _panelAnimPhase == _PanelAnimPhase.expanding) {
      setState(() {
        _panelAnimPhase = _PanelAnimPhase.idle;
      });
      log('🎬 [OverlayHome] 面板滑入完成 → 稳定展开');
    } else if (status == AnimationStatus.dismissed &&
        _panelAnimPhase == _PanelAnimPhase.collapsing) {
      _panelAnimPhase = _PanelAnimPhase.idle;
      setState(() {
        _metricsStage = _MetricsStage.awaitingResize;
      });
      _finishCollapse();
    }
  }

  Future<void> _finishCollapse() async {
    log('🎬 [OverlayHome] 收起收尾：等待空白帧呈现…');
    await _waitForBlankFramePresented();
    if (!mounted || _metricsStage != _MetricsStage.awaitingResize) {
      log(
        '🎬 [OverlayHome] 收起收尾中断：mounted=$mounted, stage=$_metricsStage'
        '（被 reset/语音接管，缩窗与自动隐藏不再执行）',
      );
      _collapseSettled?.complete();
      _collapseSettled = null;
      return;
    }
    _expandedIds.clear();
    _deleteConfirmIds.clear();
    _clearSwipeDeleteConfirms();
    _controller.collapse();
    _scheduleAutoHide();
    log('🎬 [OverlayHome] 面板滑出完成 → 缩窗回把手 + 排定自动隐藏');
    _collapseSettled?.complete();
    _collapseSettled = null;
  }

  Future<void> _expand() async {
    log(
      '🎬 [OverlayHome] 展开请求: phase=$_panelAnimPhase, '
      'controller=${_controller.state.name}',
    );
    await _refreshOverlayConfig();
    _hideScheduleGeneration++;
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
    if (_panelAnimPhase == _PanelAnimPhase.expanding) {
      log('🎬 [OverlayHome] 展开忽略：已在展开动画中');
    } else if (_panelAnimPhase == _PanelAnimPhase.collapsing) {
      log('🎬 [OverlayHome] 收起动画中断 → 反向滑回展开');
      setState(() {
        _panelAnimPhase = _PanelAnimPhase.expanding;
        _handleOverlaySuppressed = false;
      });
      _panelAnim.forward();
    } else if (_controller.isCollapsed) {
      log('🎬 [OverlayHome] 展开主路径：收起态 → 空白帧协议扩窗');
      try {
        final prefs = await SharedPreferences.getInstance();
        if ((prefs.getBool(OverlayConstants.expandAllCardsPrefKey) ?? false) &&
            mounted) {
          setState(() {
            _expandedIds.addAll(_diaries.map((d) => d['id'] as int));
          });
        }
      } catch (e) {
        print('⚠️ [OverlayHome] 读取「全部展开」状态失败: $e');
      }
      if (!mounted) return;
      _panelAnim.value = 0;
      setState(() {
        _panelAnimPhase = _PanelAnimPhase.expanding;
        _metricsStage = _MetricsStage.awaitingResize;
        _handleOverlaySuppressed = true;
      });
      await _waitForBlankFramePresented();
      if (!mounted || _metricsStage != _MetricsStage.awaitingResize) {
        log(
          '🎬 [OverlayHome] 展开中断：mounted=$mounted, stage=$_metricsStage'
          '（等待空白帧期间被 reset/语音打断）',
        );
        return;
      }
      _controller.expand();
    } else {
      _panelAnim.value = 0;
      setState(() {
        _panelAnimPhase = _PanelAnimPhase.expanding;
        _metricsStage = _MetricsStage.awaitingResize;
        _handleOverlaySuppressed = true;
      });
      await _waitForBlankFramePresented();
      if (!mounted || _metricsStage != _MetricsStage.awaitingResize) {
        log(
          '🎬 [OverlayHome] 展开中断：mounted=$mounted, stage=$_metricsStage'
          '（等待空白帧期间被 reset/语音打断）',
        );
        return;
      }
      AccessibilityOverlay.resizeOverlay(-1, -1);
    }
    _syncDiariesIfChanged();
  }

  Future<void> _openBigBang(String content) async {
    AccessibilityOverlay.performHaptic('tick');
    var dark = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      dark = switch (parseThemeMode(prefs.getString(kThemeModePrefKey))) {
        ThemeMode.dark => true,
        ThemeMode.light => false,
        ThemeMode.system =>
          WidgetsBinding.instance.platformDispatcher.platformBrightness ==
              Brightness.dark,
      };
    } catch (e) {
      print('⚠️ [OverlayHome] 读取深色模式档位失败，按浅色渲染: $e');
    }
    if (!mounted) return;
    setState(() {
      _bigBangText = content;
      _bigBangDark = dark;
    });
  }

  void _collapse({String source = '未标注'}) {
    log(
      '🎬 [OverlayHome] 收起请求（来源=$source）: phase=$_panelAnimPhase, '
      'controller=${_controller.state.name}',
    );
    if (_panelAnimPhase == _PanelAnimPhase.collapsing) {
      log('🎬 [OverlayHome] 收起忽略（来源=$source）：已在收起动画中');
      return;
    }
    if (_controller.isCollapsed) {
      log(
        '🎬 [OverlayHome] 收起忽略（来源=$source）：已是收起态'
        '（${_controller.state.name}）',
      );
      return;
    }
    _stopAudioPlayback();
    _finalizePendingSwipeDelete();
    _bigBangText = null;
    _previewImagePaths = const [];
    _shareImageData = null;
    _collapseSettled?.complete();
    _collapseSettled = Completer<void>();
    setState(() {
      _panelAnimPhase = _PanelAnimPhase.collapsing;
    });
    _panelAnim.reverse();
    log('🎬 [OverlayHome] 收起动画已启动（reverse，来源=$source）');
  }

  void _resetFromNative() {
    log(
      '🔄 [OverlayHome] 收到原生 reset（窗口已移除）→ 状态复位: '
      'controller=${_controller.state.name}, phase=$_panelAnimPhase',
    );
    _stopAudioPlayback();
    _finalizePendingSwipeDelete();
    _refreshOverlayConfig();
    _panelAnim.stop();
    _panelAnimPhase = _PanelAnimPhase.idle;
    _panelAnim.value = 0;
    _revealGatePending = false;
    _proHintShown = false;
    _bigBangText = null;
    _previewImagePaths = const [];
    _shareImageData = null;
    _metricsStage = _MetricsStage.idle;
    _lastWindowConstraints = null;
    _windowRemoved = true;
    _collapseSettled?.complete();
    _collapseSettled = null;
    _handleOverlaySuppressed = false;
    _postResizeFade
      ..stop()
      ..value = 1;
    _hideScheduleGeneration++;
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
    _expandedIds.clear();
    _deleteConfirmIds.clear();
    _clearSwipeDeleteConfirms();
    _pendingExpandDiaryId = null;
    if (_editingDiaryId != null) {
      _cancelEdit();
    }
    _controller.collapse();
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _refreshOverlayConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      widget.onThemePrefsChanged?.call();
      final left =
          prefs.getBool(OverlayConstants.overlaySideLeftPrefKey) ?? false;
      final size = OverlayConstants.parseHandleSizePercent(
        prefs.getInt(OverlayConstants.handleSizePrefKey),
      );
      final theme = OverlayConstants.parseHandleTheme(
        prefs.getString(OverlayConstants.handleThemePrefKey),
      );
      final capsuleStyle = OverlayConstants.parseVoiceMemoCapsuleStyle(
        prefs.getString(OverlayConstants.voiceMemoCapsuleStylePrefKey),
      );
      final fontStep = OverlayConstants.parseFontSizeStep(
        prefs.getInt(OverlayConstants.fontSizeStepPrefKey),
      );
      final edgeLineMargin = OverlayConstants.parseEdgeLineMargin(
        prefs.getInt(OverlayConstants.edgeLineMarginPrefKey),
      );
      final panelMaxCards = OverlayConstants.parsePanelMaxCards(
        prefs.getInt(OverlayConstants.panelMaxCardsPrefKey),
      );
      final panelButtonsBottom =
          prefs.getBool(OverlayConstants.panelButtonsBottomPrefKey) ?? false;
      final tagStyles = DiaryTagStyles.loadFromPrefs(prefs);
      if (!mounted) return;
      final sideChanged = left != _sideLeft;
      final sizeChanged = size != _handleSizePercent;
      final themeChanged = theme != _handleTheme;
      final capsuleStyleChanged = capsuleStyle != _voiceMemoCapsuleStyle;
      final fontStepChanged = fontStep != _fontSizeStep;
      final edgeLineMarginChanged = edgeLineMargin != _edgeLineMarginDp;
      final panelMaxCardsChanged = panelMaxCards != _panelMaxCards;
      final panelButtonsBottomChanged =
          panelButtonsBottom != _panelButtonsBottom;
      final tagStylesChanged = tagStyles != _tagStyles;
      if (!sideChanged &&
          !sizeChanged &&
          !themeChanged &&
          !capsuleStyleChanged &&
          !fontStepChanged &&
          !edgeLineMarginChanged &&
          !panelMaxCardsChanged &&
          !panelButtonsBottomChanged &&
          !tagStylesChanged) {
        return;
      }
      setState(() {
        _sideLeft = left;
        _handleSizePercent = size;
        _handleTheme = theme;
        _voiceMemoCapsuleStyle = capsuleStyle;
        _fontSizeStep = fontStep;
        _edgeLineMarginDp = edgeLineMargin;
        _panelMaxCards = panelMaxCards;
        _panelButtonsBottom = panelButtonsBottom;
        _tagStyles = tagStyles;
      });
      if (sideChanged) {
        log('🧭 [OverlayHome] 停靠侧已刷新: ${left ? '左缘' : '右缘'}');
      }
      if (sizeChanged) {
        log('🫧 [OverlayHome] 把手大小已刷新: $size%');
      }
      if (themeChanged) {
        log('🎨 [OverlayHome] 把手主题已刷新: ${theme.name}');
      }
      if (capsuleStyleChanged) {
        log('🎨 [OverlayHome] 录音胶囊配色已刷新: ${capsuleStyle.name}');
      }
      if (fontStepChanged) {
        log('🔤 [OverlayHome] 字体大小档位已刷新: $fontStep');
      }
      if (edgeLineMarginChanged) {
        log('📏 [OverlayHome] 竖线边距档位已刷新: ${edgeLineMargin}dp');
      }
      if (panelMaxCardsChanged) {
        log('📐 [OverlayHome] 面板高度档位已刷新: $panelMaxCards 条');
      }
      if (panelButtonsBottomChanged) {
        log('📐 [OverlayHome] 按钮位置已刷新: ${panelButtonsBottom ? '底部' : '顶部'}');
      }
      if (tagStylesChanged) {
        log('🏷️ [OverlayHome] 标签外观已刷新');
      }
    } catch (_) {}
  }

  Future<void> _scheduleAutoHide() async {
    if (_voiceMemo.state != OverlayVoiceMemoState.idle) {
      log('⏲️ [OverlayHome] 自动隐藏排定跳过：语音速记状态=${_voiceMemo.state.name}');
      return;
    }
    final generation = ++_hideScheduleGeneration;
    var seconds = OverlayConstants.autoHideDefaultSeconds;
    var edgeLineEnabled = true;
    var prefsOk = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      seconds =
          prefs.getInt('overlay_auto_hide_seconds') ??
          OverlayConstants.autoHideDefaultSeconds;
      edgeLineEnabled =
          prefs.getBool(OverlayConstants.edgeLineEnabledPrefKey) ?? true;
      final left =
          prefs.getBool(OverlayConstants.overlaySideLeftPrefKey) ?? false;
      if (mounted && left != _sideLeft) {
        setState(() => _sideLeft = left);
        log('🧭 [OverlayHome] 停靠侧已刷新: ${left ? '左缘' : '右缘'}');
      }
      final size = OverlayConstants.parseHandleSizePercent(
        prefs.getInt(OverlayConstants.handleSizePrefKey),
      );
      if (mounted && size != _handleSizePercent) {
        setState(() => _handleSizePercent = size);
        log('🫧 [OverlayHome] 把手大小已刷新: $size%');
      }
      final theme = OverlayConstants.parseHandleTheme(
        prefs.getString(OverlayConstants.handleThemePrefKey),
      );
      if (mounted && theme != _handleTheme) {
        setState(() => _handleTheme = theme);
        log('🎨 [OverlayHome] 把手主题已刷新: ${theme.name}');
      }
      final fontStep = OverlayConstants.parseFontSizeStep(
        prefs.getInt(OverlayConstants.fontSizeStepPrefKey),
      );
      if (mounted && fontStep != _fontSizeStep) {
        setState(() => _fontSizeStep = fontStep);
        log('🔤 [OverlayHome] 字体大小档位已刷新: $fontStep');
      }
      final edgeLineMargin = OverlayConstants.parseEdgeLineMargin(
        prefs.getInt(OverlayConstants.edgeLineMarginPrefKey),
      );
      if (mounted && edgeLineMargin != _edgeLineMarginDp) {
        setState(() => _edgeLineMarginDp = edgeLineMargin);
        log('📏 [OverlayHome] 竖线边距档位已刷新: ${edgeLineMargin}dp');
      }
      final panelMaxCards = OverlayConstants.parsePanelMaxCards(
        prefs.getInt(OverlayConstants.panelMaxCardsPrefKey),
      );
      if (mounted && panelMaxCards != _panelMaxCards) {
        setState(() => _panelMaxCards = panelMaxCards);
        log('📐 [OverlayHome] 面板高度档位已刷新: $panelMaxCards 条');
      }
      final panelButtonsBottom =
          prefs.getBool(OverlayConstants.panelButtonsBottomPrefKey) ?? false;
      if (mounted && panelButtonsBottom != _panelButtonsBottom) {
        setState(() => _panelButtonsBottom = panelButtonsBottom);
        log(
          '📐 [OverlayHome] 按钮位置已刷新: '
          '${panelButtonsBottom ? '底部' : '顶部'}',
        );
      }
    } catch (e) {
      prefsOk = false;
      log('⚠️ [OverlayHome] 自动隐藏读配置失败，按默认值兜底: $e');
    }
    log(
      '⏲️ [OverlayHome] 自动隐藏配置: seconds=$seconds, '
      '竖线开关=$edgeLineEnabled, prefs读取${prefsOk ? '成功' : '失败'}',
    );
    if (generation != _hideScheduleGeneration) {
      log(
        '⏲️ [OverlayHome] 自动隐藏排定作废：await 期间又有展开/收起'
        '（gen $generation != $_hideScheduleGeneration）',
      );
      return;
    }
    if (!_controller.isCollapsed) {
      log(
        '⏲️ [OverlayHome] 自动隐藏排定跳过：非收起态'
        '（${_controller.state.name}）',
      );
      return;
    }
    if (seconds == OverlayConstants.autoHideNeverSeconds) {
      log('⏲️ [OverlayHome] 自动隐藏「永久」档：把手常驻，不起计时');
      return;
    }
    log(
      '⏲️ [OverlayHome] 自动隐藏计时已排定：$seconds 秒后'
      '${edgeLineEnabled ? '缩成贴边竖线' : '彻底隐藏（closeOverlay）'}',
    );
    _autoHideTimer = Timer(Duration(seconds: seconds), () {
      _autoHideTimer = null;
      log(
        '⏲️ [OverlayHome] 自动隐藏计时到期：竖线开关=$edgeLineEnabled, '
        'controller=${_controller.state.name}',
      );
      if (edgeLineEnabled) {
        _enterEdgeLine();
      } else {
        AccessibilityOverlay.closeOverlay();
      }
    });
  }

  void _enterEdgeLine() {
    log(
      '🎬 [OverlayHome] 进入线态请求: mounted=$mounted, '
      'voiceMemo=${_voiceMemo.state.name}, controller=${_controller.state.name}',
    );
    if (!mounted) return;
    if (_voiceMemo.state != OverlayVoiceMemoState.idle) return;
    if (!_controller.isCollapsed || _controller.isEdgeLine) return;
    setState(() {
      _metricsStage = _MetricsStage.awaitingResize;
    });
    _controller.enterEdgeLine();
    log('🎬 [OverlayHome] 自动隐藏到期 → 缩成贴边竖线驻留');
  }

  Future<void> _onScreenAutoHide() async {
    if (!mounted) return;
    log(
      '🌙 [OverlayHome] 息屏推进驻留终态: '
      'controller=${_controller.state.name}, phase=$_panelAnimPhase',
    );
    if (_voiceMemo.state != OverlayVoiceMemoState.idle) return;
    _hideScheduleGeneration++;
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
    if (!_controller.isCollapsed) {
      _stopAudioPlayback();
      if (_editingDiaryId != null) {
        await _saveEdit();
        if (!mounted || _editingDiaryId != null) return;
      }
      _panelAnim.stop();
      _panelAnimPhase = _PanelAnimPhase.idle;
      _panelAnim.value = 0;
      _expandedIds.clear();
      _deleteConfirmIds.clear();
      _clearSwipeDeleteConfirms();
      _previewImagePaths = const [];
      _shareImageData = null;
      _collapseSettled?.complete();
      _collapseSettled = null;
      _controller.collapse();
    }
    var edgeLineEnabled = true;
    var autoHideSeconds = OverlayConstants.autoHideDefaultSeconds;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      edgeLineEnabled =
          prefs.getBool(OverlayConstants.edgeLineEnabledPrefKey) ?? true;
      autoHideSeconds =
          prefs.getInt('overlay_auto_hide_seconds') ??
          OverlayConstants.autoHideDefaultSeconds;
    } catch (_) {}
    if (!mounted) return;
    switch (OverlayConstants.screenOffActionFor(
      autoHideSeconds,
      edgeLineEnabled: edgeLineEnabled,
    )) {
      case ScreenOffAction.keepHandle:
        log('🌙 [OverlayHome] 息屏 → 永久档把手驻留，穿越 AOD 不推进');
      case ScreenOffAction.enterEdgeLine:
        _enterEdgeLine();
        log('🌙 [OverlayHome] 息屏 → 缩成贴边竖线驻留');
      case ScreenOffAction.closeOverlay:
        await AccessibilityOverlay.closeOverlay();
        log('🌙 [OverlayHome] 息屏 → 彻底移除悬浮窗（贴边竖线开关关）');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);

    return Material(
      color: Colors.transparent,
      child: LayoutBuilder(
        builder: (context, constraints) {
          _maybeAdvanceMetricsStage(constraints);
          if (_proHintShown) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              AccessibilityOverlay.voiceMemoUiReady();
            });
            _markBuildBranch('Pro提示');
            return ProLockedHintPill(dockLeft: _sideLeft);
          }
          if (_revealGatePending) {
            if (_voiceMemo.state != OverlayVoiceMemoState.idle) {
              _revealGatePending = false;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                AccessibilityOverlay.voiceMemoUiReady();
              });
            } else {
              _markBuildBranch('揭示门空白');
              return const SizedBox.shrink();
            }
          }
          if (_voiceMemo.state == OverlayVoiceMemoState.idle &&
              !_controller.isEdgeLine &&
              OverlayConstants.isCapsuleHeightWindow(constraints.maxHeight)) {
            _markBuildBranch('硬不变量空白');
            return const SizedBox.shrink();
          }
          if (_voiceMemo.state != OverlayVoiceMemoState.idle) {
            _markBuildBranch('语音胶囊');
            return OverlayVoiceMemoBar(
              controller: _voiceMemo,
              dockLeft: _sideLeft,
              capsuleStyle: _voiceMemoCapsuleStyle,
            );
          }
          if (_metricsStage == _MetricsStage.awaitingResize) {
            _markBuildBranch('resize空白守卫');
            return const SizedBox.expand();
          }
          _markBuildBranch(
            _controller.isEdgeLine
                ? '贴边竖线'
                : _controller.isCollapsed
                ? '把手'
                : '展开面板',
          );
          final content = _controller.isEdgeLine
              ? _buildEdgeLine()
              : _controller.isCollapsed
              ? Align(
                  alignment: _sideLeft
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  child: _buildHandle(),
                )
              : _buildPanel(ext);
          return AnimatedBuilder(
            animation: _postResizeFadeCurve,
            child: content,
            builder: (context, child) => FractionalTranslation(
              translation: Offset(
                (1 - _postResizeFadeCurve.value) * (_sideLeft ? -1 : 1),
                0,
              ),
              child: Opacity(opacity: _postResizeFadeCurve.value, child: child),
            ),
          );
        },
      ),
    );
  }

  Widget _buildHandle() {
    return OverlayHandle(
      onTap: _expand,
      onSwipeInward: () {
        log('🫧 [OverlayHome] 把手滑动展开 → performHaptic(heavy/轻档)');
        AccessibilityOverlay.performHaptic('heavy');
        _expand();
      },
      dockLeft: _sideLeft,
      sizePercent: _handleSizePercent,
      theme: _handleTheme,
      onDragStart: _onHandleDragStart,
      onDragUpdate: _onHandleDragUpdate,
      onDragEnd: _onHandleDragEnd,
      onDragCancel: _onHandleDragCancel,
    );
  }

  void _onHandleDragStart() {
    _hideScheduleGeneration++;
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
    AccessibilityOverlay.performHaptic('tick');
    AccessibilityOverlay.beginHandleDrag();
  }

  void _onHandleDragUpdate(double dy) {
    AccessibilityOverlay.dragHandle(dy);
  }

  void _onHandleDragEnd() {
    AccessibilityOverlay.endHandleDrag();
    _scheduleAutoHide();
  }

  void _onHandleDragCancel() {
    AccessibilityOverlay.endHandleDrag();
    _scheduleAutoHide();
  }

  Widget _buildEdgeLine() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _onEdgeLineTap,
      onHorizontalDragUpdate: (details) {
        if (OverlayConstants.swipeExceeds(
          details.primaryDelta,
          towardLeft: !_sideLeft,
        )) {
          _willExpandEdgeLine = true;
        }
      },
      onHorizontalDragEnd: (_) {
        if (_willExpandEdgeLine) {
          _willExpandEdgeLine = false;
          log('🫧 [OverlayHome] 竖线滑动展开 → performHaptic(tick/重档)');
          AccessibilityOverlay.performHaptic('tick');
          _expand();
        }
      },
      onHorizontalDragCancel: () => _willExpandEdgeLine = false,
      child: Align(
        alignment: _sideLeft ? Alignment.centerLeft : Alignment.centerRight,
        child: Padding(
          padding: OverlayConstants.edgeLinePadding(
            sideLeft: _sideLeft,
            marginDp: _edgeLineMarginDp,
          ),
          child: Container(
            width: OverlayConstants.edgeLineWidth,
            height: OverlayConstants.edgeLineVisualHeight(_handleSizePercent),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: _sideLeft
                    ? [
                        OverlayConstants.edgeLineGradientLight,
                        OverlayConstants.edgeLineGradientDeep,
                      ]
                    : [
                        OverlayConstants.edgeLineGradientDeep,
                        OverlayConstants.edgeLineGradientLight,
                      ],
              ),
              borderRadius: BorderRadius.circular(
                OverlayConstants.edgeLineWidth / 2,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _onEdgeLineTap() async {
    log('👆 [OverlayHome] 点按贴边竖线');
    var tapEnabled = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      tapEnabled =
          prefs.getBool(OverlayConstants.edgeLineTapEnabledPrefKey) ?? true;
    } catch (_) {}
    if (!tapEnabled) {
      log('🎬 [OverlayHome] 点按竖线：开关已关，忽略（仅侧滑/音量键可展开）');
      return;
    }
    await _exitEdgeLine();
  }

  Future<void> _exitEdgeLine() async {
    if (!mounted) return;
    if (!_controller.isEdgeLine) return;
    log('🔙 [OverlayHome] 退出线态回把手：挂空白守卫，等透明帧呈现…');
    setState(() {
      _metricsStage = _MetricsStage.awaitingResize;
    });
    await _waitForBlankFramePresented();
    if (!mounted ||
        !_controller.isEdgeLine ||
        _metricsStage != _MetricsStage.awaitingResize) {
      log(
        '⛔ [OverlayHome] 退出线态被中断: '
        'mounted=$mounted, isEdgeLine=${_controller.isEdgeLine}, stage=$_metricsStage',
      );
      return;
    }
    _controller.exitEdgeLine();
    _scheduleAutoHide();
    log('🎬 [OverlayHome] 点按贴边竖线 → 回把手 + 排定自动隐藏');
  }

  Widget _buildPanel(AppThemeExtension ext) {
    final buttonsBottom = _panelButtonsBottom;
    return LayoutBuilder(
      builder: (context, constraints) {
        final collapsedCharWidth = MediaQuery.textScalerOf(context).scale(
          OverlayConstants.fontScaled(
            OverlayConstants.cardCollapsedFontSize,
            _fontSizeStep,
          ),
        );
        final collapsedPanelWidth =
            constraints.maxWidth * OverlayConstants.expandedWidthRatio +
            collapsedCharWidth;
        final panelWidth = _expandedIds.isEmpty
            ? collapsedPanelWidth
            : constraints.maxWidth * OverlayConstants.expandedPanelWidthRatio;
        final collapsedCardMaxWidth = collapsedPanelWidth - 28;
        final expandedCardMaxWidth =
            constraints.maxWidth * OverlayConstants.expandedPanelWidthRatio -
            28;
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(child: _buildBlankArea(ext)),
            Align(
              alignment: OverlayConstants.panelAlignment(
                dockLeft: _sideLeft,
                buttonsBottom: buttonsBottom,
              ),
              child: Padding(
                padding: EdgeInsets.only(
                  top: buttonsBottom
                      ? 0
                      : OverlayConstants.panelTopOffsetFor(_panelMaxCards),
                ),
                child: AnimatedBuilder(
                  animation: _panelAnimCurve,
                  child: IgnorePointer(
                    ignoring: _panelAnimPhase != _PanelAnimPhase.idle,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onHorizontalDragUpdate: (details) {
                        if (_dismissKeyboardIfEditing()) return;
                        if (OverlayConstants.swipeExceeds(
                          details.primaryDelta,
                          towardLeft: _sideLeft,
                        )) {
                          _willCollapse = true;
                        }
                      },
                      onHorizontalDragEnd: (_) {
                        if (_dismissKeyboardIfEditing()) return;
                        if (_willCollapse) {
                          _willCollapse = false;
                          _collapse(source: '面板朝缘滑动');
                        }
                      },
                      onHorizontalDragCancel: () => _willCollapse = false,
                      child: AnimatedContainer(
                        duration: OverlayConstants.animationDuration,
                        width: panelWidth,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!buttonsBottom) _buildHeader(),
                            if (_pendingSwipeDelete != null)
                              UndoDeletePill(
                                onUndo: _undoSwipeDelete,
                                fontSizeStep: _fontSizeStep,
                                dockLeft: _sideLeft,
                              ),
                            Flexible(
                              child: _loading
                                  ? const Center(
                                      child: CircularProgressIndicator(),
                                    )
                                  : RefreshIndicator(
                                      onRefresh: _pullRefreshFromCloud,
                                      color: Colors.white,
                                      backgroundColor: Colors.black.withValues(
                                        alpha: 0.72,
                                      ),
                                      child: _error
                                          ? _buildRefreshablePlaceholder(
                                              _buildErrorView(ext),
                                            )
                                          : _diaries.isEmpty
                                          ? _buildRefreshablePlaceholder(
                                              _buildEmptyView(ext),
                                            )
                                          : ConstrainedBox(
                                              constraints: BoxConstraints(
                                                maxHeight:
                                                    OverlayConstants.panelListMaxHeightFor(
                                                      _panelMaxCards,
                                                    ),
                                              ),
                                              child: ReorderableListView.builder(
                                                physics:
                                                    const AlwaysScrollableScrollPhysics(),
                                                shrinkWrap: true,
                                                buildDefaultDragHandles: false,
                                                onReorderStart: (_) =>
                                                    AccessibilityOverlay.performHaptic(
                                                      'tick',
                                                    ),
                                                proxyDecorator:
                                                    (child, index, animation) =>
                                                        Material(
                                                          type: MaterialType
                                                              .transparency,
                                                          child: child,
                                                        ),
                                                onReorder: _onReorderDiary,
                                                padding: EdgeInsets.only(
                                                  top: 8,
                                                  bottom:
                                                      OverlayConstants.panelListBottomPadding(
                                                        buttonsBottom,
                                                      ),
                                                ),
                                                itemCount: _diaries.length,
                                                itemBuilder: (context, index) {
                                                  final diary = _diaries[index];
                                                  final id = diary['id'] as int;
                                                  final isArchived =
                                                      (diary['is_archived']
                                                              as int? ??
                                                          0) ==
                                                      1;
                                                  Widget? archivedSeparator;
                                                  if (isArchived &&
                                                      index > 0 &&
                                                      (_diaries[index -
                                                                      1]['is_archived']
                                                                  as int? ??
                                                              0) !=
                                                          1) {
                                                    archivedSeparator = Padding(
                                                      padding:
                                                          const EdgeInsets.only(
                                                            top: 12,
                                                            bottom: 4,
                                                          ),
                                                      child: Padding(
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 14,
                                                            ),
                                                        child: Row(
                                                          children: [
                                                            Expanded(
                                                              child: Divider(
                                                                color: Colors
                                                                    .white
                                                                    .withValues(
                                                                      alpha:
                                                                          0.45,
                                                                    ),
                                                              ),
                                                            ),
                                                            Padding(
                                                              padding:
                                                                  const EdgeInsets.symmetric(
                                                                    horizontal:
                                                                        8,
                                                                  ),
                                                              child: Text(
                                                                '已归档',
                                                                style: TextStyle(
                                                                  fontSize: _fs(
                                                                    12,
                                                                  ),
                                                                  color: Colors
                                                                      .white
                                                                      .withValues(
                                                                        alpha:
                                                                            0.7,
                                                                      ),
                                                                ),
                                                              ),
                                                            ),
                                                            Expanded(
                                                              child: Divider(
                                                                color: Colors
                                                                    .white
                                                                    .withValues(
                                                                      alpha:
                                                                          0.45,
                                                                    ),
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    );
                                                  }
                                                  final Widget item = Column(
                                                    key: ValueKey(id),
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      ?archivedSeparator,
                                                      SwipeDismissCard(
                                                        fullWidth: false,
                                                        showIcon: false,
                                                        dismissDirection:
                                                            _sideLeft
                                                            ? SwipeDismissDirection
                                                                  .right
                                                            : SwipeDismissDirection
                                                                  .left,
                                                        springDuration:
                                                            OverlayConstants
                                                                .animationDuration,
                                                        springCurve:
                                                            Curves.easeOutCubic,
                                                        dismissDuration:
                                                            OverlayConstants
                                                                .panelSlideDuration,
                                                        dismissCurve:
                                                            Curves.easeInCubic,
                                                        onSwipeCollapseThreshold:
                                                            OverlayConstants
                                                                .edgeSwipeThreshold,
                                                        onSwipeCollapse: () =>
                                                            _collapse(
                                                              source: '卡片快滑',
                                                            ),
                                                        enabled:
                                                            _editingDiaryId ==
                                                            null,
                                                        onDismissed: () =>
                                                            _onCardSwipeDismissed(
                                                              diary,
                                                            ),
                                                        onDismissIntercept: () =>
                                                            _onSwipeDeleteIntercept(
                                                              diary,
                                                            ),
                                                        child: OverlayDiaryCard(
                                                          diary: diary,
                                                          fontSizeStep:
                                                              _fontSizeStep,
                                                          tagStyles: _tagStyles,
                                                          lockedHidden:
                                                              _isLockedHidden(
                                                                diary,
                                                              ),
                                                          maxWidth:
                                                              _expandedIds
                                                                  .contains(id)
                                                              ? expandedCardMaxWidth
                                                              : collapsedCardMaxWidth,
                                                          dockLeft: _sideLeft,
                                                          expanded: _expandedIds
                                                              .contains(id),
                                                          onTap:
                                                              _expandedIds
                                                                  .contains(id)
                                                              ? null
                                                              : () =>
                                                                    _toggleExpand(
                                                                      id,
                                                                    ),
                                                          onCheckChanged:
                                                              (target) =>
                                                                  _toggleArchive(
                                                                    diary,
                                                                    target,
                                                                  ),
                                                          onChecklistToggle:
                                                              (
                                                                lineIndex,
                                                              ) => _toggleChecklistItem(
                                                                id,
                                                                (diary['content']
                                                                        as String?) ??
                                                                    '',
                                                                lineIndex,
                                                              ),
                                                          isPlayingAudio:
                                                              _playingDiaryId ==
                                                                  id &&
                                                              _isPlaying,
                                                          onPlayToggle: () =>
                                                              _toggleAudioPlay(
                                                                diary,
                                                              ),
                                                          onCollapse:
                                                              _editingDiaryId ==
                                                                  id
                                                              ? _cancelEdit
                                                              : () =>
                                                                    _toggleExpand(
                                                                      id,
                                                                    ),
                                                          onCollapseLongPress:
                                                              _editingDiaryId ==
                                                                      id ||
                                                                  isArchived
                                                              ? null
                                                              : () =>
                                                                    _toggleDiaryPin(
                                                                      diary,
                                                                    ),
                                                          editing:
                                                              _editingDiaryId ==
                                                              id,
                                                          editController:
                                                              _editingDiaryId ==
                                                                  id
                                                              ? _editController
                                                              : null,
                                                          editFocusNode:
                                                              _editingDiaryId ==
                                                                  id
                                                              ? _editFocusNode
                                                              : null,
                                                          onTextTap:
                                                              ((diary['content']
                                                                          as String?) ??
                                                                      '')
                                                                  .isEmpty
                                                              ? null
                                                              : (offset) =>
                                                                    _enterEdit(
                                                                      diary,
                                                                      offset,
                                                                    ),
                                                          onLongPressText:
                                                              ((diary['content']
                                                                              as String?) ??
                                                                          '')
                                                                      .isEmpty ||
                                                                  _isLockedHidden(
                                                                    diary,
                                                                  )
                                                              ? null
                                                              : () => _openBigBang(
                                                                  (diary['content']
                                                                          as String?) ??
                                                                      '',
                                                                ),
                                                          onLinkTap:
                                                              _isLockedHidden(
                                                                diary,
                                                              )
                                                              ? null
                                                              : _onCardLinkTap,
                                                          onEditSave: _saveEdit,
                                                          onEditCancel:
                                                              _cancelEdit,
                                                          onEditInsertChecklist:
                                                              _insertChecklistInEdit,
                                                          isDeleteConfirming:
                                                              _deleteConfirmIds
                                                                  .contains(id),
                                                          isSwipeDeleteConfirming:
                                                              _swipeDeleteConfirmIds
                                                                  .contains(id),
                                                          onSwipeDeleteCancel: () =>
                                                              _cancelSwipeDeleteConfirm(
                                                                id,
                                                              ),
                                                          onDelete: () =>
                                                              _onCardDelete(
                                                                diary,
                                                              ),
                                                          onDeleteCancel: () =>
                                                              _onCardDeleteCancel(
                                                                id,
                                                              ),
                                                          onCopy: () =>
                                                              _onCardCopy(
                                                                diary,
                                                              ),
                                                          onCopyLongPress: () =>
                                                              _onCardCopyLongPress(
                                                                diary,
                                                              ),
                                                          onImageTap: () =>
                                                              _openImagePreview(
                                                                diary,
                                                              ),
                                                          onAlarm: () =>
                                                              _onCardAlarm(
                                                                diary,
                                                              ),
                                                          onAiChat: () =>
                                                              _onCardShareToAI(
                                                                diary,
                                                              ),
                                                          onAiChatLongPress: () =>
                                                              _onCardShareImage(
                                                                diary,
                                                              ),
                                                          onLockToggle:
                                                              _noteLockEnabled
                                                              ? () =>
                                                                    _toggleDiaryLock(
                                                                      diary,
                                                                    )
                                                              : null,
                                                          onTagToggle: (tag) =>
                                                              _setDiaryTag(
                                                                id,
                                                                tag,
                                                              ),
                                                        ),
                                                      ),
                                                    ],
                                                  );
                                                  if (isArchived ||
                                                      _expandedIds.contains(
                                                        id,
                                                      ) ||
                                                      _editingDiaryId != null) {
                                                    return item;
                                                  }
                                                  return ReorderableDelayedDragStartListener(
                                                    key: ValueKey(id),
                                                    index: index,
                                                    child: item,
                                                  );
                                                },
                                              ),
                                            ),
                                    ),
                            ),
                            if (buttonsBottom) _buildHeader(),
                          ],
                        ),
                      ),
                    ),
                  ),
                  builder: (context, panelChild) => FractionalTranslation(
                    translation: Offset(
                      (1 - _panelAnimCurve.value) * (_sideLeft ? -1 : 1),
                      0,
                    ),
                    child: Opacity(
                      opacity: _panelAnimCurve.value,
                      child: panelChild,
                    ),
                  ),
                ),
              ),
            ),
            if (_panelAnimPhase == _PanelAnimPhase.expanding &&
                !_handleOverlaySuppressed)
              AnimatedBuilder(
                animation: _panelAnimCurve,
                child: _buildHandle(),
                builder: (context, handleChild) => Align(
                  alignment: _sideLeft
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  child: Opacity(
                    opacity: 1 - _panelAnimCurve.value,
                    child: handleChild,
                  ),
                ),
              ),
            if (_bigBangText != null)
              Positioned.fill(
                child: BigBangLayer(
                  text: _bigBangText!,
                  fontSizeStep: _fontSizeStep,
                  isDark: _bigBangDark,
                  topInset:
                      OverlayConstants.panelHeaderTopPadding +
                      (_panelButtonsBottom
                          ? 0
                          : OverlayConstants.panelTopOffsetFor(_panelMaxCards)),
                  onClose: () => setState(() => _bigBangText = null),
                  onCopy: AccessibilityOverlay.copyText,
                  onSearch: (text) async {
                    final cfg = await loadSearchConfig();
                    final ok = await AccessibilityOverlay.openUrl(
                      url: buildSearchUrl(cfg.engine, text),
                      packageName: cfg.browserPackage,
                    );
                    if (ok) _collapse(source: '大爆炸搜索');
                    return ok;
                  },
                ),
              ),
            if (_previewImagePaths.isNotEmpty)
              Positioned.fill(
                child: OverlayImagePreview(
                  imagePaths: _previewImagePaths,
                  initialIndex: _previewImageIndex,
                  onClose: () => setState(() {
                    _previewImagePaths = const [];
                    _previewImageIndex = 0;
                    _previewDiaryId = null;
                    _previewOwnImagePath = null;
                    _shareImageData = null;
                  }),
                  ownImagePath: _previewOwnImagePath,
                  onOwnImageDelete: _onDeleteOwnPreviewImage,
                  onForeignImageTap: _onForeignPreviewImageTap,
                ),
              ),
            if (_shareImageData != null)
              Positioned.fill(
                child: ShareImagePreviewLayer(
                  data: _shareImageData!,
                  initialTemplate: _shareImageTemplateForMount,
                  onClose: () => setState(() => _shareImageData = null),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildBlankArea(AppThemeExtension ext) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (_dismissKeyboardIfEditing()) return;
        _collapse(source: '空白区点击');
      },
      onHorizontalDragUpdate: (details) {
        if (_dismissKeyboardIfEditing()) return;
        if (details.primaryDelta != null &&
            details.primaryDelta!.abs() > OverlayConstants.edgeSwipeThreshold) {
          _willCollapse = true;
        }
      },
      onHorizontalDragEnd: (_) {
        if (_dismissKeyboardIfEditing()) return;
        if (_willCollapse) {
          _willCollapse = false;
          _collapse(source: '空白区滑动');
        }
      },
      onHorizontalDragCancel: () => _willCollapse = false,
      child: const SizedBox.expand(),
    );
  }

  Widget _buildHeader() {
    final allIds = _diaries.map((d) => d['id'] as int).toSet();
    return Padding(
      padding: OverlayConstants.panelHeaderPadding(
        dockLeft: _sideLeft,
        buttonsBottom: _panelButtonsBottom,
      ),
      child: OverlayPanelHeader(
        dockLeft: _sideLeft,
        diariesNotEmpty: _diaries.isNotEmpty,
        allExpanded: allIds.isNotEmpty && _expandedIds.containsAll(allIds),
        onNewNote: _startNewNote,
        onSaveClipboard: _saveClipboardToNote,
        onToggleExpandAll: _toggleExpandAll,
        onOpenDiaryPage: _openDiaryPage,
        onStartVoiceMemo: _startVoiceMemoFromHeader,
      ),
    );
  }

  void _startVoiceMemoFromHeader() {
    unawaited(AccessibilityOverlay.startVoiceMemo());
  }

  Widget _buildRefreshablePlaceholder(Widget child) {
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 120),
        child: child,
      ),
    );
  }

  Widget _buildEmptyView(AppThemeExtension ext) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          '暂无随手记',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: _fs(14), color: ext.textHint),
        ),
      ),
    );
  }

  Widget _buildErrorView(AppThemeExtension ext) {
    return GestureDetector(
      onTap: _loadDiaries,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            '⚠️ 加载失败 · 点击重试',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: _fs(14), color: ext.textHint),
          ),
        ),
      ),
    );
  }
}

class _PendingSwipeDelete {
  final Map<String, dynamic> row;
  final Timer timer;

  _PendingSwipeDelete({required this.row, required this.timer});
}
