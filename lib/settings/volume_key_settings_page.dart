import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme_extension.dart';
import '../utils/pro_gate.dart';
import '../utils/quick_record_auto_stop.dart';
import '../utils/volume_gesture_config.dart';
import 'accessibility_check.dart';
import 'accessibility_keepalive_page.dart';
import 'settings_widgets.dart';

class VolumeKeySettingsPage extends StatefulWidget {
  const VolumeKeySettingsPage({super.key});

  @override
  State<VolumeKeySettingsPage> createState() => _VolumeKeySettingsPageState();
}

class _VolumeKeySettingsPageState extends State<VolumeKeySettingsPage>
    with WidgetsBindingObserver {
  bool? _isAccessibilityEnabled = false;
  bool _isProUnlocked = false;
  bool _keepMutedOnVolumeDownEnabled = true;
  bool _singleClickStopEnabled = false;
  bool _quickRecordAutoStopEnabled = false;
  int _quickRecordAutoStopSeconds = quickRecordAutoStopDefaultSeconds;
  Map<String, String> _gestureActions = {};
  int _longPressMs = VolumeLongPressMs.defaultMs;
  bool _volumeAdjustBlocked = false;
  String _adjustMode = VolumeAdjustMode.auto;
  bool _volumePassthrough = false;

  final List<Timer> _passthroughReloadTimers = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkAccessibilityStatus();
    _loadProUnlockStatus();
    _loadVolumeGestureActions();
    _loadLongPressMs();
    _loadKeepMutedOnVolumeDown();
    _loadSingleClickStop();
    _loadQuickRecordAutoStop();
    _loadVolumeAdjustBlocked();
    _loadAdjustMode();
    _loadVolumePassthrough();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final timer in _passthroughReloadTimers) {
      timer.cancel();
    }
    _passthroughReloadTimers.clear();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkAccessibilityStatus();
      _loadVolumeAdjustBlocked();
      _loadVolumePassthrough();
    }
  }

  void _loadProUnlockStatus() async {
    final unlocked = await ProGate.isUnlocked();
    if (mounted) {
      setState(() => _isProUnlocked = unlocked);
    }
  }

  Future<bool> _ensureOverlayPro() async {
    final ok = await ProGate.tryAccess(context);
    if (!ok) {
      _loadProUnlockStatus();
      return false;
    }
    return true;
  }

  void _checkAccessibilityStatus() async {
    final enabled = await checkAccessibilityServiceEnabled();
    if (mounted) {
      setState(() => _isAccessibilityEnabled = enabled);
    }
  }

  void _loadVolumeAdjustBlocked() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(
        () => _volumeAdjustBlocked =
            prefs.getBool(kVolumeAdjustBlockedKey) ?? false,
      );
    }
  }

  Widget _buildVolumeAdjustBlockedBanner() {
    final ext = AppThemeExtension.of(context);
    return SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                color: ext.warningAccent,
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                '音量键调音量被系统拦截',
                style: TextStyle(
                  color: ext.warningText,
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '系统把本 App 的调音量请求当成后台操作静默拦截了，表现为：绑定手势后单击音量键不再调音量（快捷手势本身不受影响）。',
            style: TextStyle(color: ext.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 6),
          Text(
            '最省事的办法：把下方「调音量方式」改为「系统原生」，单击立即恢复（系统自己调音量不会被拦）。也可以去系统设置的本应用页把「媒体音量控制」等权限设为始终允许、关闭「智能音量调节」，改完回到本页自动重新检测。若不想折腾，解绑全部音量键手势即可恢复普通调音量。',
            style: TextStyle(color: ext.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 12),
          buildSettingsSecondaryButton(
            context,
            icon: Icons.launch,
            label: '前往系统设置',
            onPressed: openAppDetailsSettings,
          ),
        ],
      ),
    );
  }

  void _loadAdjustMode() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(
        () => _adjustMode = VolumeAdjustMode.normalize(
          prefs.getString(VolumeAdjustMode.prefKey),
        ),
      );
    }
  }

  void _loadVolumePassthrough() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(
        () =>
            _volumePassthrough = prefs.getBool(kVolumePassthroughKey) ?? false,
      );
    }
  }

  Future<void> _saveAdjustMode(String mode) async {
    setState(() => _adjustMode = mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(VolumeAdjustMode.prefKey, mode);
    if (mode == VolumeAdjustMode.auto) {
      await prefs.remove(kVolumePassthroughKey);
      await prefs.setBool(kVolumeAdjustBlockedKey, false);
      if (mounted) {
        setState(() {
          _volumeAdjustBlocked = false;
          _volumePassthrough = false;
        });
      }
      await _requestVolumeAdjustProbe();
      _schedulePassthroughReload();
    } else if (mode == VolumeAdjustMode.native) {
      await prefs.setBool(kVolumeAdjustBlockedKey, false);
      if (mounted) setState(() => _volumeAdjustBlocked = false);
    }
    print('🔧 [Settings] volume_key_adjust_mode=$mode');
  }

  void _schedulePassthroughReload() {
    for (final timer in _passthroughReloadTimers) {
      timer.cancel();
    }
    _passthroughReloadTimers.clear();
    for (final delay in const [Duration(seconds: 1), Duration(seconds: 3)]) {
      _passthroughReloadTimers.add(
        Timer(delay, () {
          if (mounted) _loadVolumePassthrough();
        }),
      );
    }
  }

  Future<void> _requestVolumeAdjustProbe() async {
    try {
      await const MethodChannel(
        'com.shengwuji.app/app',
      ).invokeMethod('reprobeVolumeAdjust');
    } catch (_) {}
  }

  String get _actualRoutingLabel {
    switch (_adjustMode) {
      case VolumeAdjustMode.native:
        return '当前实际：放行（系统原生处理，手势会闪一下系统音量条）';
      case VolumeAdjustMode.synth:
        return '当前实际：代调（本服务模拟，不碰系统音量条）';
      default:
        return _volumePassthrough
            ? '当前实际：放行（自动检测到本机拦截代调，已交给系统原生，手势会闪一下系统音量条）'
            : '当前实际：代调（自动判定本机未被拦截）';
    }
  }

  Widget _buildAdjustModeSelector() {
    final ext = AppThemeExtension.of(context);
    const options = [
      (VolumeAdjustMode.auto, '自动（推荐）', Icons.auto_awesome),
      (VolumeAdjustMode.native, '系统原生', Icons.android),
      (VolumeAdjustMode.synth, '本服务代调', Icons.tune),
    ];
    final hint = switch (_adjustMode) {
      VolumeAdjustMode.native =>
        '音量键完全交给系统：单击一定有效、按住可连调。代价是双击/长按手势会先让音量跳一格、'
            '闪一下系统音量条，动作触发后再写回原值',
      VolumeAdjustMode.synth =>
        '始终由本服务模拟调音量：手势不会碰音量。但在做拦截的机型上单击音量键会没有反应'
            '（连续 3 次失败后本页会提示改回「系统原生」）',
      _ =>
        '由本服务代调，检测到系统在拦截时自动改用「系统原生」：正常机型保持原有手感，'
            '被拦截机型自动恢复单击调音量（最坏只会白按一次）',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: options.map((opt) {
            final (mode, label, icon) = opt;
            return buildSettingsChoiceChip(
              context,
              icon: icon,
              label: Text(label),
              selected: _adjustMode == mode,
              onTap: () => _saveAdjustMode(mode),
            );
          }).toList(),
        ),
        const SizedBox(height: 6),
        Text(hint, style: TextStyle(color: ext.textHint, fontSize: 11)),
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.route, size: 14, color: ext.textSecondary),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                _actualRoutingLabel,
                style: TextStyle(
                  color: ext.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _loadVolumeGestureActions() async {
    final prefs = await SharedPreferences.getInstance();
    final actions = await loadVolumeGestureActions(prefs);
    if (mounted) setState(() => _gestureActions = actions);
  }

  Future<void> _saveGestureAction(String slot, String action) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(slot, action);
    setState(() => _gestureActions[slot] = action);
    print('🔧 [Settings] 手势动作 $slot=$action');
  }

  Future<void> _loadLongPressMs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _longPressMs = VolumeLongPressMs.normalize(
        prefs.getInt(VolumeLongPressMs.prefKey),
      );
    });
  }

  Future<void> _saveLongPressMs(int ms) async {
    setState(() => _longPressMs = ms);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(VolumeLongPressMs.prefKey, ms);
    print('🔧 [Settings] volume_long_press_ms=$ms');
  }

  String _formatSeconds(int ms) => (ms % 100 == 0)
      ? (ms / 1000).toStringAsFixed(1)
      : (ms / 1000).toStringAsFixed(2);

  Future<void> _showCustomLongPressDialog() async {
    final ext = AppThemeExtension.of(context);
    final controller = TextEditingController(
      text: VolumeLongPressMs.isCustom(_longPressMs) ? '$_longPressMs' : '',
    );
    final saved = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            final value = int.tryParse(controller.text.trim());
            final valid =
                value != null &&
                value >= VolumeLongPressMs.minMs &&
                value <= VolumeLongPressMs.maxMs;
            return AlertDialog(
              title: const Text('自定义长按时长'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: controller,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      hintText:
                          '${VolumeLongPressMs.minMs}–${VolumeLongPressMs.maxMs}',
                      suffixText: '毫秒',
                    ),
                    onChanged: (_) => setDialogState(() {}),
                    onSubmitted: valid
                        ? (_) => Navigator.of(dialogContext).pop(value)
                        : null,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    controller.text.trim().isEmpty
                        ? '两个「长按」手势共用的按住时长'
                        : valid
                        ? '设得过短（低于0.1秒）可能把单击误判为长按'
                        : '请输入 ${VolumeLongPressMs.minMs}–${VolumeLongPressMs.maxMs} 之间的整数',
                    style: TextStyle(fontSize: 11, color: ext.textHint),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('取消'),
                ),
                TextButton(
                  onPressed: valid
                      ? () => Navigator.of(dialogContext).pop(value)
                      : null,
                  child: const Text('确定'),
                ),
              ],
            );
          },
        );
      },
    );
    if (!mounted || saved == null) return;
    await _saveLongPressMs(saved);
  }

  Future<void> _loadKeepMutedOnVolumeDown() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _keepMutedOnVolumeDownEnabled =
            prefs.getBool('keep_muted_on_volume_down') ?? true;
      });
    }
  }

  Future<void> _saveKeepMutedOnVolumeDown(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('keep_muted_on_volume_down', enabled);
    if (!enabled) {
      await prefs.setBool('mute_hint_enabled', false);
    }
    if (enabled && _singleClickStopEnabled) {
      await prefs.setBool(kSingleClickStopRecordingKey, false);
      if (mounted) setState(() => _singleClickStopEnabled = false);
    }
    if (mounted) {
      setState(() {
        _keepMutedOnVolumeDownEnabled = enabled;
      });
    }
  }

  Future<void> _loadSingleClickStop() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _singleClickStopEnabled =
            prefs.getBool(kSingleClickStopRecordingKey) ?? false;
      });
    }
  }

  Future<void> _saveSingleClickStop(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kSingleClickStopRecordingKey, enabled);
    if (enabled && _keepMutedOnVolumeDownEnabled) {
      await prefs.setBool('keep_muted_on_volume_down', false);
      await prefs.setBool('mute_hint_enabled', false);
      if (mounted) setState(() => _keepMutedOnVolumeDownEnabled = false);
    }
    if (mounted) setState(() => _singleClickStopEnabled = enabled);
    print('🔧 [Settings] single_click_stop_recording=$enabled');
  }

  Future<void> _loadQuickRecordAutoStop() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _quickRecordAutoStopEnabled =
          prefs.getBool(quickRecordAutoStopEnabledPrefKey) ?? false;
      final seconds =
          prefs.getInt(quickRecordAutoStopSecondsPrefKey) ??
          quickRecordAutoStopDefaultSeconds;
      _quickRecordAutoStopSeconds =
          quickRecordAutoStopSecondsChoices.contains(seconds)
          ? seconds
          : quickRecordAutoStopDefaultSeconds;
    });
  }

  Future<void> _saveQuickRecordAutoStopEnabled(bool value) async {
    setState(() => _quickRecordAutoStopEnabled = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(quickRecordAutoStopEnabledPrefKey, value);
    print('🔧 [Settings] quick_record_auto_stop_enabled=$value');
  }

  Future<void> _saveQuickRecordAutoStopSeconds(int seconds) async {
    setState(() => _quickRecordAutoStopSeconds = seconds);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(quickRecordAutoStopSecondsPrefKey, seconds);
    print('🔧 [Settings] quick_record_auto_stop_seconds=$seconds');
  }

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    final showBlockedBanner =
        _isAccessibilityEnabled == true &&
        _adjustMode == VolumeAdjustMode.synth &&
        _volumeAdjustBlocked &&
        _gestureActions.values.any(
          (action) => action != VolumeGestureAction.none,
        );
    return Scaffold(
      backgroundColor: ext.scaffoldBackground,
      appBar: AppBar(
        title: Text(
          "音量键快捷操作",
          style: TextStyle(color: ext.textPrimary, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        systemOverlayStyle: ext.isDarkOverlay
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (showBlockedBanner) _buildVolumeAdjustBlockedBanner(),
          if (showBlockedBanner) const SizedBox(height: 24),

          SettingsCard(
            padding: EdgeInsets.zero,
            child: SettingsEntryRow(
              icon: Icons.help_outline,
              title: '音量键没反应？看这里',
              subtitle: '无障碍服务经常被系统自动关闭的解决办法',
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const AccessibilityKeepAlivePage(),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 24),

          SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      _isAccessibilityEnabled == true
                          ? Icons.check_circle
                          : _isAccessibilityEnabled == null
                          ? Icons.help_outline
                          : Icons.cancel_outlined,
                      color: _isAccessibilityEnabled == true
                          ? ext.positiveText
                          : ext.textHint,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _isAccessibilityEnabled == true
                          ? "已开启"
                          : _isAccessibilityEnabled == null
                          ? "检测失败"
                          : "未开启",
                      style: TextStyle(
                        color: _isAccessibilityEnabled == true
                            ? ext.positiveText
                            : ext.textHint,
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _isAccessibilityEnabled == true
                      ? "在任意界面通过音量键手势快速唤起录音、笔记或悬浮窗"
                      : _isAccessibilityEnabled == null
                      ? "无法确认服务状态，可前往系统设置查看或回到本页自动重试"
                      : "开启后，长按或双击音量键即可快速唤起对应功能",
                  style: TextStyle(color: ext.textSecondary, fontSize: 13),
                ),
                if (_isAccessibilityEnabled == true) ...[
                  const SizedBox(height: 12),
                  _buildGestureSelectorRow(
                    '长按音量加（约${_formatSeconds(_longPressMs)}秒）',
                    VolumeGestureSlot.longPressUp,
                  ),
                  const SizedBox(height: 14),
                  _buildGestureSelectorRow(
                    '长按音量减（约${_formatSeconds(_longPressMs)}秒）',
                    VolumeGestureSlot.longPressDown,
                  ),
                  const SizedBox(height: 14),
                  _buildGestureSelectorRow(
                    '双击音量加（0.3秒内）',
                    VolumeGestureSlot.doubleClickUp,
                  ),
                  const SizedBox(height: 14),
                  _buildGestureSelectorRow(
                    '双击音量减（0.3秒内）',
                    VolumeGestureSlot.doubleClickDown,
                  ),
                  const SizedBox(height: 14),
                  _buildLongPressMsSelector(),
                ],
              ],
            ),
          ),
          const SizedBox(height: 24),

          if (_isAccessibilityEnabled == true) ...[
            const SettingsSectionTitle("调音量方式"),
            SettingsCard(child: _buildAdjustModeSelector()),
            const SizedBox(height: 24),
          ],

          if (_isAccessibilityEnabled == true) ...[
            const SettingsSectionTitle("录音静音"),
            SettingsCard(
              child: Column(
                children: [
                  buildSettingsSwitchTile(
                    context,
                    title: const Text(
                      '单击键结束录音',
                      style: TextStyle(fontSize: 13),
                    ),
                    subtitle: Text(
                      '录音中单击音量键/耳机线控键/相机键立即停止并转写，无需再长按；与「按音量减保持静音」二选一',
                      style: TextStyle(fontSize: 11, color: ext.textHint),
                    ),
                    value: _singleClickStopEnabled,
                    onChanged: (val) => _saveSingleClickStop(val),
                  ),
                  buildSettingsSwitchTile(
                    context,
                    title: const Text(
                      '按音量减保持静音',
                      style: TextStyle(fontSize: 13),
                    ),
                    subtitle: Text(
                      '快捷录音/悬浮窗录音期间按音量减键，录音结束后继续保持静音（与单击键结束录音二选一）',
                      style: TextStyle(fontSize: 11, color: ext.textHint),
                    ),
                    value: _keepMutedOnVolumeDownEnabled,
                    onChanged: (val) => _saveKeepMutedOnVolumeDown(val),
                  ),
                  FutureBuilder<bool>(
                    future: SharedPreferences.getInstance().then(
                      (prefs) => prefs.getBool('mute_hint_enabled') ?? true,
                    ),
                    builder: (context, snapshot) {
                      return buildSettingsSwitchTile(
                        context,
                        title: const Text('静音提示'),
                        subtitle: const Text('快速录音静音时显示提示文案'),
                        value: snapshot.data ?? true,
                        onChanged: _keepMutedOnVolumeDownEnabled
                            ? (value) async {
                                final prefs =
                                    await SharedPreferences.getInstance();
                                await prefs.setBool('mute_hint_enabled', value);
                                setState(() {});
                              }
                            : null,
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            const SettingsSectionTitle("说完自动停止"),
            SettingsCard(
              child: Column(
                children: [
                  buildSettingsSwitchTile(
                    context,
                    title: const Text('说完自动停止', style: TextStyle(fontSize: 13)),
                    subtitle: Text(
                      '快速录音（音量键/悬浮窗速记）检测到说完话后静音，自动停止并转写；一次都没说话不自动停',
                      style: TextStyle(fontSize: 11, color: ext.textHint),
                    ),
                    value: _quickRecordAutoStopEnabled,
                    onChanged: (val) => _saveQuickRecordAutoStopEnabled(val),
                  ),
                  if (_quickRecordAutoStopEnabled)
                    Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 8),
                      child: _buildQuickRecordAutoStopSecondsSelector(),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],

          buildSettingsPrimaryButton(
            context,
            icon: _isAccessibilityEnabled == true
                ? Icons.settings
                : Icons.launch,
            label: _isAccessibilityEnabled == true
                ? "已开启，前往系统设置"
                : _isAccessibilityEnabled == null
                ? "前往系统设置确认"
                : "前往系统设置开启",
            minHeight: 50,
            onPressed: openAccessibilitySettings,
          ),
          const SizedBox(height: 6),
          Text(
            "提示：在无障碍设置中找到「声物记」并开启服务",
            style: TextStyle(color: ext.textSecondary, fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _buildGestureSelectorRow(String title, String slot) {
    final isLongPressSlot =
        slot == VolumeGestureSlot.longPressUp ||
        slot == VolumeGestureSlot.longPressDown;
    final options = [
      (VolumeGestureAction.none, '无动作', Icons.block),
      (VolumeGestureAction.showOverlay, '显示悬浮窗', Icons.picture_in_picture_alt),
      (VolumeGestureAction.overlayRecord, '悬浮窗录音', Icons.mic),
      (VolumeGestureAction.quickRecord, 'APP内录音', Icons.fiber_manual_record),
      (VolumeGestureAction.quickTextNote, 'APP内笔记', Icons.edit_note),
      (VolumeGestureAction.overlayNewNote, '悬浮窗笔记', Icons.note_add_outlined),
      (VolumeGestureAction.overlayClipboardNote, '剪贴板笔记', Icons.content_paste),
      if (isLongPressSlot)
        (VolumeGestureAction.pttRecord, '按住说话', Icons.record_voice_over),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: options.map((opt) {
            final (action, label, icon) = opt;
            final selected =
                (_gestureActions[slot] ?? VolumeGestureAction.none) == action;
            final isOverlayAction =
                action == VolumeGestureAction.showOverlay ||
                action == VolumeGestureAction.overlayRecord ||
                action == VolumeGestureAction.overlayNewNote ||
                action == VolumeGestureAction.overlayClipboardNote ||
                action == VolumeGestureAction.pttRecord;
            return buildSettingsChoiceChip(
              context,
              icon: icon,
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label),
                  if (isOverlayAction && !_isProUnlocked) ...[
                    const SizedBox(width: 4),
                    const SettingsProBadge(),
                  ],
                ],
              ),
              selected: selected,
              onTap: () async {
                if (isOverlayAction && !await _ensureOverlayPro()) return;
                _saveGestureAction(slot, action);
              },
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildLongPressMsSelector() {
    final ext = AppThemeExtension.of(context);
    const options = [
      (200, '很快 · 0.2秒'),
      (300, '快 · 0.3秒'),
      (400, '标准 · 0.4秒'),
      (700, '慢 · 0.7秒'),
    ];
    final isCustom = VolumeLongPressMs.isCustom(_longPressMs);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '长按触发时长',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ...options.map((opt) {
              final (ms, label) = opt;
              final selected = _longPressMs == ms;
              return buildSettingsChoiceChip(
                context,
                icon: Icons.timer_outlined,
                label: Text(label),
                selected: selected,
                onTap: () => _saveLongPressMs(ms),
              );
            }),
            buildSettingsChoiceChip(
              context,
              icon: Icons.tune,
              label: Text(
                isCustom ? '自定义 · ${_formatSeconds(_longPressMs)}秒' : '自定义…',
              ),
              selected: isCustom,
              onTap: _showCustomLongPressDialog,
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '两个「长按」手势共用的按住时长。设得过短可能把按得偏重的单击误判为长按',
          style: TextStyle(color: ext.textHint, fontSize: 11),
        ),
        if (_longPressMs < 100) ...[
          const SizedBox(height: 4),
          Text(
            '当前时长低于正常单击的按压时长（约0.1~0.3秒）：绑定动作的键上，单击调音量、双击手势与「按音量减保持静音」都将不再生效，每次按下会直接触发长按动作',
            style: TextStyle(color: ext.warningText, fontSize: 11),
          ),
        ],
      ],
    );
  }

  Widget _buildQuickRecordAutoStopSecondsSelector() {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: quickRecordAutoStopSecondsChoices.map((seconds) {
        final selected = _quickRecordAutoStopSeconds == seconds;
        return buildSettingsChoiceChip(
          context,
          icon: Icons.timer_outlined,
          label: Text('$seconds 秒'),
          selected: selected,
          onTap: () => _saveQuickRecordAutoStopSeconds(seconds),
        );
      }).toList(),
    );
  }
}
