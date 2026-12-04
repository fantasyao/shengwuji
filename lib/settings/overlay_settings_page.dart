import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../overlay/overlay_constants.dart';
import '../theme/app_theme_extension.dart';
import '../utils/overlay_launcher.dart';
import '../utils/pro_gate.dart';
import '../utils/search_command_detector.dart';
import 'accessibility_check.dart';
import 'settings_widgets.dart';

class OverlaySettingsPage extends StatefulWidget {
  const OverlaySettingsPage({super.key});

  @override
  State<OverlaySettingsPage> createState() => _OverlaySettingsPageState();
}

class _OverlaySettingsPageState extends State<OverlaySettingsPage> {
  bool _isProUnlocked = false;
  int _autoHideSeconds = OverlayConstants.autoHideDefaultSeconds;
  bool _edgeLineEnabled = true;
  bool _edgeLineTapEnabled = true;
  bool _overlaySideLeft = false;
  int _handleSizePercent = OverlayConstants.handleSizeDefaultPercent;
  HandleTheme _handleTheme = HandleTheme.duo;
  VoiceMemoCapsuleStyle _voiceMemoCapsuleStyle = VoiceMemoCapsuleStyle.black;
  int _fontSizeStep = OverlayConstants.fontSizeStepDefault;
  int _panelMaxCards = OverlayConstants.panelMaxCardsDefault;
  bool _panelButtonsBottom = false;
  bool _swipeDeleteEnabled = false;
  bool _swipeDeleteConfirmEnabled = false;
  int _edgeLineMarginDp = OverlayConstants.edgeLineMarginDefault;
  bool _voiceSearchJumpEnabled = true;
  List<String> _voiceSearchTriggers = kDefaultVoiceSearchTriggers;
  bool _screenshotExpandCard = false;

  @override
  void initState() {
    super.initState();
    _loadProUnlockStatus();
    _loadOverlaySettings();
  }

  void _loadProUnlockStatus() async {
    final unlocked = await ProGate.isUnlocked();
    if (mounted) {
      setState(() => _isProUnlocked = unlocked);
    }
  }

  void _loadOverlaySettings() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _autoHideSeconds =
            prefs.getInt('overlay_auto_hide_seconds') ??
            OverlayConstants.autoHideDefaultSeconds;
        _edgeLineEnabled =
            prefs.getBool(OverlayConstants.edgeLineEnabledPrefKey) ?? true;
        _edgeLineTapEnabled =
            prefs.getBool(OverlayConstants.edgeLineTapEnabledPrefKey) ?? true;
        _overlaySideLeft =
            prefs.getBool(OverlayConstants.overlaySideLeftPrefKey) ?? false;
        _handleSizePercent = OverlayConstants.parseHandleSizePercent(
          prefs.getInt(OverlayConstants.handleSizePrefKey),
        );
        _handleTheme = OverlayConstants.parseHandleTheme(
          prefs.getString(OverlayConstants.handleThemePrefKey),
        );
        _voiceMemoCapsuleStyle = OverlayConstants.parseVoiceMemoCapsuleStyle(
          prefs.getString(OverlayConstants.voiceMemoCapsuleStylePrefKey),
        );
        _fontSizeStep = OverlayConstants.parseFontSizeStep(
          prefs.getInt(OverlayConstants.fontSizeStepPrefKey),
        );
        _swipeDeleteEnabled =
            prefs.getBool(OverlayConstants.swipeDeletePrefKey) ?? false;
        _swipeDeleteConfirmEnabled =
            _swipeDeleteEnabled &&
            (prefs.getBool(OverlayConstants.swipeDeleteConfirmPrefKey) ??
                false);
        _edgeLineMarginDp = OverlayConstants.parseEdgeLineMargin(
          prefs.getInt(OverlayConstants.edgeLineMarginPrefKey),
        );
        _panelMaxCards = OverlayConstants.parsePanelMaxCards(
          prefs.getInt(OverlayConstants.panelMaxCardsPrefKey),
        );
        _panelButtonsBottom =
            prefs.getBool(OverlayConstants.panelButtonsBottomPrefKey) ?? false;
        _voiceSearchJumpEnabled =
            prefs.getBool(kVoiceSearchJumpEnabledKey) ?? true;
        _voiceSearchTriggers = SearchCommandDetector.parseTriggers(
          prefs.getString(kVoiceSearchTriggersKey),
        );
        _screenshotExpandCard =
            prefs.getBool(OverlayConstants.screenshotExpandCardPrefKey) ??
            false;
      });
    }
  }

  Future<void> _saveOverlayAutoHide(int seconds) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('overlay_auto_hide_seconds', seconds);
    setState(() => _autoHideSeconds = seconds);
    print('🔧 [Settings] overlay_auto_hide_seconds=$seconds');
  }

  Future<void> _saveEdgeLineEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(OverlayConstants.edgeLineEnabledPrefKey, enabled);
    setState(() => _edgeLineEnabled = enabled);
    print('🔧 [Settings] overlay_edge_line_enabled=$enabled');
  }

  Future<void> _saveEdgeLineTapEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(OverlayConstants.edgeLineTapEnabledPrefKey, enabled);
    setState(() => _edgeLineTapEnabled = enabled);
    print('🔧 [Settings] overlay_edge_line_tap_enabled=$enabled');
  }

  Future<void> _saveOverlaySide(bool left) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(OverlayConstants.overlaySideLeftPrefKey, left);
    setState(() => _overlaySideLeft = left);
    print('🔧 [Settings] overlay_side_left=$left');
  }

  Future<void> _saveHandleSize(int percent) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(OverlayConstants.handleSizePrefKey, percent);
    setState(() => _handleSizePercent = percent);
    print('🔧 [Settings] overlay_handle_size_percent=$percent');
  }

  Future<void> _saveHandleTheme(HandleTheme theme) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(OverlayConstants.handleThemePrefKey, theme.name);
    setState(() => _handleTheme = theme);
    print('🔧 [Settings] overlay_handle_theme=${theme.name}');
  }

  Future<void> _saveVoiceMemoCapsuleStyle(VoiceMemoCapsuleStyle style) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      OverlayConstants.voiceMemoCapsuleStylePrefKey,
      style.name,
    );
    setState(() => _voiceMemoCapsuleStyle = style);
    print('🔧 [Settings] overlay_voice_memo_capsule_style=${style.name}');
  }

  Future<void> _saveFontSizeStep(int step) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(OverlayConstants.fontSizeStepPrefKey, step);
    setState(() => _fontSizeStep = step);
    print('🔧 [Settings] overlay_font_size_step=$step');
  }

  Future<void> _saveSwipeDeleteEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(OverlayConstants.swipeDeletePrefKey, enabled);
    if (!enabled) {
      await prefs.setBool(OverlayConstants.swipeDeleteConfirmPrefKey, false);
    }
    setState(() {
      _swipeDeleteEnabled = enabled;
      if (!enabled) _swipeDeleteConfirmEnabled = false;
    });
    print('🔧 [Settings] overlay_swipe_delete_enabled=$enabled');
  }

  Future<void> _saveSwipeDeleteConfirmEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(OverlayConstants.swipeDeleteConfirmPrefKey, enabled);
    setState(() => _swipeDeleteConfirmEnabled = enabled);
    print('🔧 [Settings] overlay_swipe_delete_confirm_enabled=$enabled');
  }

  Future<void> _saveEdgeLineMargin(int marginDp) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(OverlayConstants.edgeLineMarginPrefKey, marginDp);
    setState(() => _edgeLineMarginDp = marginDp);
    print('🔧 [Settings] overlay_edge_line_margin_dp=$marginDp');
  }

  Future<void> _savePanelMaxCards(int cards) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(OverlayConstants.panelMaxCardsPrefKey, cards);
    setState(() => _panelMaxCards = cards);
    print('🔧 [Settings] overlay_panel_max_cards=$cards');
  }

  Future<void> _savePanelButtonsBottom(bool bottom) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(OverlayConstants.panelButtonsBottomPrefKey, bottom);
    setState(() => _panelButtonsBottom = bottom);
    print('🔧 [Settings] overlay_panel_buttons_bottom=$bottom');
  }

  Future<void> _saveScreenshotExpandCard(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(OverlayConstants.screenshotExpandCardPrefKey, enabled);
    setState(() => _screenshotExpandCard = enabled);
    print('🔧 [Settings] screenshot_expand_card=$enabled');
  }

  Future<void> _saveVoiceSearchJumpEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kVoiceSearchJumpEnabledKey, enabled);
    setState(() => _voiceSearchJumpEnabled = enabled);
    print('🔧 [Settings] voice_search_jump_enabled=$enabled');
  }

  Future<void> _saveVoiceSearchTriggers(List<String> triggers) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kVoiceSearchTriggersKey, triggers.join('\n'));
    if (!mounted) return;
    setState(() => _voiceSearchTriggers = triggers);
    print('🔧 [Settings] voice_search_triggers=${triggers.join('/')}');
  }

  Future<void> _editVoiceSearchTriggers() async {
    if (!await _ensureOverlayPro()) return;
    if (!mounted) return;

    var input = _voiceSearchTriggers.join('\n');
    final result = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) {
        String? errorText;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('语音搜索触发词'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '每行一个触发词（也支持逗号/顿号分隔）。只有说在开头才触发搜索；'
                    '保存时自动去重并按长度从长到短匹配',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppThemeExtension.of(context).textHint,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    initialValue: input,
                    minLines: 3,
                    maxLines: 5,
                    onChanged: (v) => input = v,
                    decoration: InputDecoration(
                      hintText: kDefaultVoiceSearchTriggers.join('\n'),
                      errorText: errorText,
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () {
                    final triggers = SearchCommandDetector.normalize(input);
                    if (triggers.isEmpty) {
                      setDialogState(() => errorText = '至少保留一个触发词');
                      return;
                    }
                    Navigator.pop(dialogContext, triggers);
                  },
                  child: const Text('保存'),
                ),
              ],
            );
          },
        );
      },
    );
    if (result == null) return;
    await _saveVoiceSearchTriggers(result);
  }

  Future<bool> _ensureOverlayPro() async {
    final ok = await ProGate.tryAccess(context);
    if (!ok) {
      _loadProUnlockStatus();
      return false;
    }
    return true;
  }

  Future<void> _launchOverlay() async {
    if (!await _ensureOverlayPro()) return;
    final enabled = await checkAccessibilityServiceEnabled();
    if (!mounted) return;
    if (enabled != true) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('需要先开启无障碍服务'),
          content: const Text('悬浮窗寄生于无障碍服务。请前往系统设置开启「声物记」的无障碍服务，然后再回来启动。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                openAccessibilitySettings();
              },
              child: const Text('去开启'),
            ),
          ],
        ),
      );
      return;
    }
    final ok = await OverlayLauncher.showOverlay();
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('启动失败：无障碍服务未运行，请检查是否被系统关闭')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    return Scaffold(
      backgroundColor: ext.scaffoldBackground,
      appBar: AppBar(
        title: Text(
          "悬浮窗设置",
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
          SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.picture_in_picture_alt_outlined,
                      color: ext.primary,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      "屏幕边缘随手记面板",
                      style: TextStyle(color: ext.textSecondary, fontSize: 13),
                    ),
                    if (!_isProUnlocked) ...[
                      const SizedBox(width: 6),
                      const SettingsProBadge(),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '通过音量键手势召唤悬浮窗（见音量键快捷操作），或点击下方按钮直接启动',
                  style: TextStyle(fontSize: 12, color: ext.textHint),
                ),
                const SizedBox(height: 4),
                Text(
                  '收起态把手长按后可上下拖动调整位置；停靠侧可在下方切换屏幕左缘或右缘（滑动方向随侧镜像）',
                  style: TextStyle(fontSize: 12, color: ext.textHint),
                ),
                const SizedBox(height: 10),
                buildSettingsPrimaryButton(
                  context,
                  icon: Icons.rocket_launch_outlined,
                  label: '立即启动悬浮窗',
                  expand: false,
                  onPressed: _launchOverlay,
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          const SettingsSectionTitle("把手大小"),
          SettingsCard(child: _buildHandleSizeSelector()),
          const SizedBox(height: 24),

          const SettingsSectionTitle("把手主题"),
          SettingsCard(child: _buildHandleThemeSelector()),
          const SizedBox(height: 24),

          const SettingsSectionTitle("录音胶囊配色"),
          SettingsCard(child: _buildVoiceMemoCapsuleStyleSelector()),
          const SizedBox(height: 24),

          const SettingsSectionTitle("字体大小"),
          SettingsCard(child: _buildFontSizeSelector()),
          const SizedBox(height: 24),

          const SettingsSectionTitle("面板高度"),
          SettingsCard(child: _buildPanelHeightSelector()),
          const SizedBox(height: 24),

          const SettingsSectionTitle("按钮位置"),
          SettingsCard(child: _buildPanelButtonsPositionSelector()),
          const SizedBox(height: 24),

          const SettingsSectionTitle("收起后自动隐藏"),
          SettingsCard(child: _buildAutoHideSelector()),
          const SizedBox(height: 24),

          const SettingsSectionTitle("停靠侧"),
          SettingsCard(child: _buildOverlaySideSelector()),
          const SizedBox(height: 24),

          const SettingsSectionTitle("贴边竖线"),
          SettingsCard(
            child: Column(
              children: [
                buildSettingsSwitchTile(
                  context,
                  title: const Text(
                    '隐藏后保留贴边竖线',
                    style: TextStyle(fontSize: 13),
                  ),
                  subtitle: Text(
                    '自动隐藏后在停靠侧边缘留一条半透明细线（触摸区已加宽易点中），点按回把手、朝屏幕内侧滑动直接展开面板；自动隐藏选「永久」时不生效',
                    style: TextStyle(fontSize: 11, color: ext.textHint),
                  ),
                  value: _edgeLineEnabled,
                  onChanged: (v) async {
                    if (!await _ensureOverlayPro()) return;
                    _saveEdgeLineEnabled(v);
                  },
                ),
                buildSettingsSwitchTile(
                  context,
                  title: const Text('点按竖线展开把手', style: TextStyle(fontSize: 13)),
                  subtitle: Text(
                    '开启后点按贴边竖线回到把手，再点把手展开面板；关闭后点按无反应，仅朝屏幕内侧滑动或音量键可展开',
                    style: TextStyle(fontSize: 11, color: ext.textHint),
                  ),
                  value: _edgeLineTapEnabled,
                  onChanged: (v) async {
                    if (!await _ensureOverlayPro()) return;
                    _saveEdgeLineTapEnabled(v);
                  },
                ),
                const SizedBox(height: 8),
                _buildEdgeLineMarginSelector(),
              ],
            ),
          ),
          const SizedBox(height: 24),

          const SettingsSectionTitle("滑动操作"),
          SettingsCard(
            child: Column(
              children: [
                buildSettingsSwitchTile(
                  context,
                  title: const Text('滑动直接删除笔记', style: TextStyle(fontSize: 13)),
                  subtitle: Text(
                    '开启后活跃卡片朝屏幕内侧滑动直接删除（面板顶部提示 3 秒内可撤销）；归档仍可点卡片顶端圆圈。关闭则维持默认：滑动=归档',
                    style: TextStyle(fontSize: 11, color: ext.textHint),
                  ),
                  value: _swipeDeleteEnabled,
                  onChanged: (v) async {
                    if (!await _ensureOverlayPro()) return;
                    _saveSwipeDeleteEnabled(v);
                  },
                ),
                const SizedBox(height: 8),
                buildSettingsSwitchTile(
                  context,
                  title: Text(
                    '滑动删除需要二次确认',
                    style: TextStyle(
                      fontSize: 13,
                      color: _swipeDeleteEnabled ? null : ext.textHint,
                    ),
                  ),
                  subtitle: Text(
                    _swipeDeleteEnabled
                        ? '开启后第一次滑动不删除，卡片原地变成「确定要删除？再滑一次」提示，再滑一次才真删；点 ✗ 或 8 秒不操作自动取消。顶部 3 秒撤销提示仍保留'
                        : '需先开启上面的「滑动直接删除笔记」',
                    style: TextStyle(fontSize: 11, color: ext.textHint),
                  ),
                  value: _swipeDeleteConfirmEnabled,
                  onChanged: _swipeDeleteEnabled
                      ? (v) async {
                          if (!await _ensureOverlayPro()) return;
                          _saveSwipeDeleteConfirmEnabled(v);
                        }
                      : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          const SettingsSectionTitle("截图附件"),
          SettingsCard(
            child: buildSettingsSwitchTile(
              context,
              title: const Text('截图后展开笔记卡片', style: TextStyle(fontSize: 13)),
              subtitle: Text(
                '开启后长按复制按钮截图成功，会重新唤出悬浮窗并展开这张笔记，方便核对截图效果或继续编辑；关闭则只提示「截图已保存为附件」并保持收起',
                style: TextStyle(fontSize: 11, color: ext.textHint),
              ),
              value: _screenshotExpandCard,
              onChanged: (v) async {
                if (!await _ensureOverlayPro()) return;
                _saveScreenshotExpandCard(v);
              },
            ),
          ),
          const SizedBox(height: 24),

          const SettingsSectionTitle("语音搜索跳转"),
          SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                buildSettingsSwitchTile(
                  context,
                  title: const Text(
                    '说完触发词自动搜索',
                    style: TextStyle(fontSize: 13),
                  ),
                  subtitle: Text(
                    '语音速记或按住说话转写完成后，内容以触发词开头时自动打开浏览器搜索关键词（日记照常保存）；浏览器与搜索引擎在「大爆炸搜索」里选择',
                    style: TextStyle(fontSize: 11, color: ext.textHint),
                  ),
                  value: _voiceSearchJumpEnabled,
                  onChanged: (v) async {
                    if (!await _ensureOverlayPro()) return;
                    _saveVoiceSearchJumpEnabled(v);
                  },
                ),
                Divider(height: 20, color: ext.textHint.withValues(alpha: 0.2)),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '触发词',
                            style: TextStyle(
                              fontSize: 13,
                              color: ext.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _voiceSearchTriggers.join(' / '),
                            style: TextStyle(fontSize: 11, color: ext.textHint),
                          ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _editVoiceSearchTriggers,
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('编辑', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHandleThemeSelector() {
    final ext = AppThemeExtension.of(context);
    final options = [
      (HandleTheme.duo, '双色药丸'),
      (HandleTheme.bluePurple, '蓝紫'),
      (HandleTheme.pill3d, '拟物胶囊'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: options.map((opt) {
            final (theme, label) = opt;
            final selected = _handleTheme == theme;
            return buildSettingsChoiceChip(
              context,
              avatar: Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      theme.capsuleTopColor,
                      theme.capsuleTopColor,
                      theme.capsuleBottomColor,
                      theme.capsuleBottomColor,
                    ],
                    stops: const [0.0, 0.5, 0.5, 1.0],
                  ),
                ),
              ),
              label: Text(label),
              selected: selected,
              onTap: () async {
                if (!await _ensureOverlayPro()) return;
                _saveHandleTheme(theme);
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 6),
        Text(
          '切换把手胶囊配色：蓝紫与悬浮窗笔记卡片同色系；拟物胶囊为纯造型（无图标文字）。改动在悬浮窗下一次展开/收起后生效',
          style: TextStyle(fontSize: 11, color: ext.textHint),
        ),
      ],
    );
  }

  Widget _buildVoiceMemoCapsuleStyleSelector() {
    final ext = AppThemeExtension.of(context);
    final options = [
      (VoiceMemoCapsuleStyle.black, '黑色'),
      (VoiceMemoCapsuleStyle.blue, '蓝色'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: options.map((opt) {
            final (style, label) = opt;
            final selected = _voiceMemoCapsuleStyle == style;
            return buildSettingsChoiceChip(
              context,
              avatar: Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1),
                  color: style.backgroundColor,
                ),
              ),
              label: Text(label),
              selected: selected,
              onTap: () async {
                if (!await _ensureOverlayPro()) return;
                _saveVoiceMemoCapsuleStyle(style);
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 6),
        Text(
          '切换录音胶囊、停止提示与转写胶囊的配色；蓝色取笔记卡片默认蓝并加白色描边。改动在悬浮窗下次打开或展开后生效',
          style: TextStyle(fontSize: 11, color: ext.textHint),
        ),
      ],
    );
  }

  Widget _buildFontSizeSelector() {
    final ext = AppThemeExtension.of(context);
    final options = [(-2, '特小'), (-1, '小'), (0, '标准'), (1, '大'), (2, '特大')];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: options.map((opt) {
            final (step, label) = opt;
            final selected = _fontSizeStep == step;
            return buildSettingsChoiceChip(
              context,
              icon: Icons.format_size,
              iconSize: 14.0 + step * 2,
              label: Text(label),
              selected: selected,
              onTap: () async {
                if (!await _ensureOverlayPro()) return;
                _saveFontSizeStep(step);
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 6),
        Text(
          '缩放随手记面板的文字大小（每档 ±1pt，不影响把手与录音胶囊）。改动在悬浮窗下一次展开/收起后生效',
          style: TextStyle(fontSize: 11, color: ext.textHint),
        ),
      ],
    );
  }

  Widget _buildPanelButtonsPositionSelector() {
    final ext = AppThemeExtension.of(context);
    final options = [
      (false, '顶部', Icons.vertical_align_top),
      (true, '底部', Icons.vertical_align_bottom),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: options.map((opt) {
            final (bottom, label, icon) = opt;
            final selected = _panelButtonsBottom == bottom;
            return buildSettingsChoiceChip(
              context,
              icon: icon,
              label: Text(label),
              selected: selected,
              onTap: () async {
                if (!await _ensureOverlayPro()) return;
                _savePanelButtonsBottom(bottom);
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 6),
        Text(
          '把新增/展开/打开随手记等按钮条放到面板底部（面板整体贴屏幕下角），'
          '单手拇指更好按。改动在悬浮窗下一次展开/收起后生效',
          style: TextStyle(fontSize: 11, color: ext.textHint),
        ),
      ],
    );
  }

  Widget _buildPanelHeightSelector() {
    final ext = AppThemeExtension.of(context);
    final options = [10, 9, 8, 7, 6];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: options.map((cards) {
            final selected = _panelMaxCards == cards;
            return buildSettingsChoiceChip(
              context,
              icon: Icons.view_agenda_outlined,
              iconSize: 8.0 + cards,
              label: Text('$cards 条'),
              selected: selected,
              onTap: () async {
                if (!await _ensureOverlayPro()) return;
                _savePanelMaxCards(cards);
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 6),
        Text(
          '降低面板一次可见的笔记条数；按钮位置为「顶部」时按钮条随之下移、'
          '底部位置不变，单手更好按。改动在悬浮窗下一次展开/收起后生效',
          style: TextStyle(fontSize: 11, color: ext.textHint),
        ),
      ],
    );
  }

  Widget _buildHandleSizeSelector() {
    final ext = AppThemeExtension.of(context);
    final options = [(100, '标准', 16.0), (75, '小', 12.0), (50, '迷你', 8.0)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: options.map((opt) {
            final (percent, label, dotSize) = opt;
            final selected = _handleSizePercent == percent;
            return buildSettingsChoiceChip(
              context,
              icon: Icons.circle,
              iconSize: dotSize,
              label: Text(label),
              selected: selected,
              onTap: () async {
                if (!await _ensureOverlayPro()) return;
                _saveHandleSize(percent);
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 6),
        Text(
          '缩小收起态把手与贴边竖线的视觉大小，触控区域不变；迷你档把手只显示闪电图标。改动在悬浮窗下一次展开/收起后生效',
          style: TextStyle(fontSize: 11, color: ext.textHint),
        ),
      ],
    );
  }

  Widget _buildAutoHideSelector() {
    final options = [
      (5, '5 秒', Icons.timer_outlined),
      (10, '10 秒', Icons.timer_outlined),
      (30, '30 秒', Icons.timer_outlined),
      (OverlayConstants.autoHideNeverSeconds, '永久', Icons.all_inclusive),
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: options.map((opt) {
        final (seconds, label, icon) = opt;
        final selected = _autoHideSeconds == seconds;
        return buildSettingsChoiceChip(
          context,
          icon: icon,
          label: Text(label),
          selected: selected,
          onTap: () async {
            if (!await _ensureOverlayPro()) return;
            _saveOverlayAutoHide(seconds);
          },
        );
      }).toList(),
    );
  }

  Widget _buildOverlaySideSelector() {
    final options = [
      (false, '屏幕右缘', Icons.chevron_right),
      (true, '屏幕左缘', Icons.chevron_left),
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: options.map((opt) {
        final (left, label, icon) = opt;
        final selected = _overlaySideLeft == left;
        return buildSettingsChoiceChip(
          context,
          icon: icon,
          label: Text(label),
          selected: selected,
          onTap: () async {
            if (!await _ensureOverlayPro()) return;
            _saveOverlaySide(left);
          },
        );
      }).toList(),
    );
  }

  Widget _buildEdgeLineMarginSelector() {
    final ext = AppThemeExtension.of(context);
    final options = [(0, '贴边'), (4, '内移'), (8, '最里')];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('距屏幕边缘间距', style: TextStyle(fontSize: 13, color: ext.textPrimary)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: options.map((opt) {
            final (margin, label) = opt;
            final selected = _edgeLineMarginDp == margin;
            return buildSettingsChoiceChip(
              context,
              icon: Icons.vertical_align_center,
              iconSize: 12.0 + margin / 2,
              label: Text(label),
              selected: selected,
              onTap: () async {
                if (!await _ensureOverlayPro()) return;
                _saveEdgeLineMargin(margin);
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 6),
        Text(
          '贴了带黑边的钢化膜、竖线被膜边遮住时调大；只移动竖线视觉位置，触控区域不变。改动在悬浮窗下一次展开/收起后生效',
          style: TextStyle(fontSize: 11, color: ext.textHint),
        ),
      ],
    );
  }
}
