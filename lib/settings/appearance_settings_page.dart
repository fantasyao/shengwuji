import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../main.dart';
import '../theme/app_font.dart';
import '../theme/app_theme.dart';
import '../theme/app_theme_extension.dart';
import '../theme/custom_theme.dart';
import '../utils/icon_pack_switcher.dart';
import '../utils/pro_gate.dart';
import 'custom_theme_page.dart';
import 'settings_widgets.dart';
import 'tag_style_settings_page.dart';

class AppearanceSettingsPage extends StatefulWidget {
  const AppearanceSettingsPage({super.key});

  @override
  State<AppearanceSettingsPage> createState() => _AppearanceSettingsPageState();
}

class _AppearanceSettingsPageState extends State<AppearanceSettingsPage> {
  String _currentIconPackId = 'default';
  double _fontScale = 1.0;
  AppFontChoice _fontChoice = kDefaultAppFontChoice;
  ThemeMode _themeMode = ThemeMode.system;

  @override
  void initState() {
    super.initState();
    _loadCurrentIconPack();
    _loadFontScale();
    _loadFontChoice();
    _loadThemeMode();
  }

  Future<void> _loadCurrentIconPack() async {
    final packId = await IconPackSwitcher.getCurrentPackId();
    if (mounted) {
      setState(() => _currentIconPackId = packId);
    }
  }

  Future<void> _loadFontScale() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _fontScale = prefs.getDouble('font_size_scale') ?? 1.0;
      });
    }
  }

  Future<void> _saveFontScale(double scale) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('font_size_scale', scale);
    AppRoot.fontScaleNotifier.value = scale;
    setState(() => _fontScale = scale);
  }

  Future<void> _loadFontChoice() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _fontChoice = parseAppFontChoice(prefs.getString(kAppFontPrefKey));
      });
    }
  }

  Future<void> _saveFontChoice(AppFontChoice choice) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kAppFontPrefKey, choice.id);
    AppRoot.fontChoiceNotifier.value = choice;
    setState(() => _fontChoice = choice);
  }

  Future<void> _loadThemeMode() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _themeMode = parseThemeMode(prefs.getString(kThemeModePrefKey));
      });
    }
  }

  Future<void> _saveThemeMode(ThemeMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kThemeModePrefKey, mode.name);
    AppRoot.themeModeNotifier.value = mode;
    setState(() => _themeMode = mode);
  }

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    return Scaffold(
      backgroundColor: ext.scaffoldBackground,
      appBar: AppBar(
        title: Text(
          '外观',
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
          const SettingsSectionTitle('外观'),
          SettingsCard(
            child: Column(
              children: [
                _buildThemeEntry(),
                const Divider(height: 1),
                _buildDarkModeEntry(),
                const Divider(height: 1),
                _buildIconPackEntry(),
                const Divider(height: 1),
                _buildFontSizeEntry(),
                const Divider(height: 1),
                _buildFontFamilyEntry(),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const SettingsSectionTitle('标签'),
          SettingsCard(
            padding: EdgeInsets.zero,
            child: SettingsEntryRow(
              icon: Icons.label_outline,
              title: '标签外观',
              subtitle: '自定义 4 个标注的图标与颜色（悬浮窗、随手记、网页端同步）',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const TagStyleSettingsPage()),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildThemeEntry() {
    final ext = AppThemeExtension.of(context);
    final currentTheme = AppRoot.themeNotifier.value;
    return InkWell(
      onTap: _showThemePicker,
      borderRadius: BorderRadius.circular(15),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(Icons.palette_outlined, color: ext.primary, size: 22),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '主题',
                    style: TextStyle(fontSize: 15, color: ext.textPrimary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    currentTheme.name,
                    style: TextStyle(fontSize: 12, color: ext.textSecondary),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: ext.textHint, size: 22),
          ],
        ),
      ),
    );
  }

  Future<void> _showThemePicker() async {
    final customConfig = await CustomThemeConfig.load();
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppThemeExtension.of(context).cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: AppThemeExtension.of(
                    sheetCtx,
                  ).textHint.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Text(
              '选择主题',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppThemeExtension.of(sheetCtx).textPrimary,
              ),
            ),
            const SizedBox(height: 16),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.1,
              children: [
                ...AppThemes.all.map((t) => _buildThemeCard(sheetCtx, t)),
                _buildCustomThemeCard(sheetCtx, customConfig),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildThemeCard(
    BuildContext sheetCtx,
    AppThemeDefinition theme, {
    VoidCallback? onTap,
  }) {
    final currentExt = AppThemeExtension.of(sheetCtx);
    final previewExt = theme.extension;
    final isCurrent = AppRoot.themeNotifier.value.id == theme.id;

    return GestureDetector(
      onTap: onTap ?? () => _onThemeTap(theme),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: previewExt.isNeumorphic
            ? BoxDecoration(
                color: previewExt.scaffoldBackground,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: previewExt.neuShadowDark,
                    offset: const Offset(3, 3),
                    blurRadius: 6,
                  ),
                  BoxShadow(
                    color: previewExt.neuShadowLight,
                    offset: const Offset(-3, -3),
                    blurRadius: 6,
                  ),
                ],
              )
            : BoxDecoration(
                color: previewExt.scaffoldBackground,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isCurrent
                      ? previewExt.primary
                      : currentExt.textHint.withValues(alpha: 0.2),
                  width: isCurrent ? 2 : 1,
                ),
              ),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  theme.name,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: previewExt.textPrimary,
                  ),
                ),
                const Spacer(),
                Row(
                  children: [
                    _colorDot(previewExt.primary),
                    const SizedBox(width: 6),
                    _colorDot(previewExt.positiveAccent),
                    const SizedBox(width: 6),
                    _colorDot(previewExt.warningAccent),
                    const SizedBox(width: 6),
                    _colorDot(previewExt.cardBackground, withBorder: true),
                  ],
                ),
              ],
            ),
            if (theme.isPro)
              Positioned(
                top: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: previewExt.goldAccent,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'Pro',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            if (isCurrent)
              Positioned(
                bottom: 0,
                right: 0,
                child: Icon(
                  Icons.check_circle,
                  color: previewExt.primary,
                  size: 22,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _colorDot(Color color, {bool withBorder = false}) {
    return Container(
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: withBorder
            ? Border.all(color: Colors.grey.shade400, width: 0.5)
            : null,
      ),
    );
  }

  Widget _buildCustomThemeCard(
    BuildContext sheetCtx,
    CustomThemeConfig? config,
  ) {
    if (config != null) {
      final customTheme = generateCustomTheme(config);
      return _buildThemeCard(
        sheetCtx,
        customTheme,
        onTap: () => _onCustomThemeTap(),
      );
    }
    final currentExt = AppThemeExtension.of(sheetCtx);
    final isCurrent = AppRoot.themeNotifier.value.id == kCustomThemeId;
    return GestureDetector(
      onTap: () => _onCustomThemeTap(),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: currentExt.cardBackground,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isCurrent ? currentExt.primary : currentExt.divider,
            width: isCurrent ? 2 : 1,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.add_circle_outline, color: currentExt.primary, size: 30),
            const SizedBox(height: 8),
            Text(
              '创建自定义主题',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: currentExt.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Pro · 选色盘搭配',
              style: TextStyle(fontSize: 11, color: currentExt.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _onCustomThemeTap() async {
    final active = await ProGate.tryAccess(context);
    if (!active) return;
    if (!mounted) return;
    final applied = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const CustomThemePage()),
    );
    if (applied == true && mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _onThemeTap(AppThemeDefinition theme) async {
    if (theme.isPro) {
      final active = await ProGate.tryAccess(context);
      if (!active) return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('selected_theme', theme.id);
    AppRoot.themeNotifier.value = theme;

    if (mounted) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已切换到「${theme.name}」主题'),
          backgroundColor: theme.extension.primary,
        ),
      );
    }
  }

  Widget _buildIconPackEntry() {
    final ext = AppThemeExtension.of(context);
    final currentPack =
        IconPacks.findById(_currentIconPackId) ?? IconPacks.defaultPack;
    return InkWell(
      onTap: _showIconPackPicker,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(Icons.app_shortcut_outlined, color: ext.primary, size: 22),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '图标',
                    style: TextStyle(fontSize: 15, color: ext.textPrimary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    currentPack.name,
                    style: TextStyle(fontSize: 12, color: ext.textSecondary),
                  ),
                ],
              ),
            ),
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: Color(currentPack.backgroundColor),
                shape: BoxShape.circle,
                border: currentPack.id == 'minimal'
                    ? Border.all(
                        color: ext.textHint.withValues(alpha: 0.3),
                        width: 0.5,
                      )
                    : null,
              ),
              child: Image.asset(
                'assets/icon/icon2_fg_white.png',
                width: 14,
                height: 14,
                color: Color(currentPack.foregroundColor),
                colorBlendMode: BlendMode.srcIn,
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right, color: ext.textHint, size: 22),
          ],
        ),
      ),
    );
  }

  Widget _buildFontSizeEntry() {
    final ext = AppThemeExtension.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.format_size, color: ext.primary, size: 22),
              const SizedBox(width: 14),
              Text(
                '字号',
                style: TextStyle(fontSize: 15, color: ext.textPrimary),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _buildFontSizeSelector(),
        ],
      ),
    );
  }

  Widget _buildFontSizeSelector() {
    final options = [(0.85, '小'), (1.0, '中'), (1.15, '大'), (1.3, '特大')];
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: options.map((opt) {
        final (scale, label) = opt;
        final selected = _fontScale == scale;
        return buildSettingsChoiceChip(
          context,
          label: Text(label),
          labelPadding: const EdgeInsets.symmetric(horizontal: 8),
          showCheckmark: false,
          selected: selected,
          onTap: () => _saveFontScale(scale),
        );
      }).toList(),
    );
  }

  Widget _buildFontFamilyEntry() {
    final ext = AppThemeExtension.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.text_format, color: ext.primary, size: 22),
              const SizedBox(width: 14),
              Text(
                '字体',
                style: TextStyle(fontSize: 15, color: ext.textPrimary),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _buildFontFamilySelector(),
          const SizedBox(height: 6),
          Text(
            '系统默认为 Android 平台字体，不跟随手机自定义字体。',
            style: TextStyle(fontSize: 11, color: ext.textHint),
          ),
        ],
      ),
    );
  }

  Widget _buildFontFamilySelector() {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: AppFontChoice.values.map((choice) {
        final selected = _fontChoice == choice;
        return buildSettingsChoiceChip(
          context,
          label: Text(
            choice.label,
            style: TextStyle(fontFamily: choice.fontFamily),
          ),
          labelPadding: const EdgeInsets.symmetric(horizontal: 8),
          showCheckmark: false,
          selected: selected,
          onTap: () => _saveFontChoice(choice),
        );
      }).toList(),
    );
  }

  Widget _buildDarkModeEntry() {
    final ext = AppThemeExtension.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.dark_mode_outlined, color: ext.primary, size: 22),
              const SizedBox(width: 14),
              Text(
                '深色模式',
                style: TextStyle(fontSize: 15, color: ext.textPrimary),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _buildDarkModeSelector(),
        ],
      ),
    );
  }

  Widget _buildDarkModeSelector() {
    final options = [
      (ThemeMode.system, '跟随系统'),
      (ThemeMode.light, '浅色'),
      (ThemeMode.dark, '深色'),
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: options.map((opt) {
        final (mode, label) = opt;
        final selected = _themeMode == mode;
        return buildSettingsChoiceChip(
          context,
          label: Text(label),
          labelPadding: const EdgeInsets.symmetric(horizontal: 8),
          showCheckmark: false,
          selected: selected,
          onTap: () => _saveThemeMode(mode),
        );
      }).toList(),
    );
  }

  void _showIconPackPicker() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppThemeExtension.of(context).cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: AppThemeExtension.of(
                    sheetCtx,
                  ).textHint.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Text(
              '选择图标',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppThemeExtension.of(sheetCtx).textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '切换后应用会短暂重启',
              style: TextStyle(
                fontSize: 12,
                color: AppThemeExtension.of(sheetCtx).textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.1,
              children: IconPacks.all
                  .map((p) => _buildIconPackCard(sheetCtx, p))
                  .toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIconPackCard(BuildContext sheetCtx, IconPack pack) {
    final currentExt = AppThemeExtension.of(sheetCtx);
    final isCurrent = _currentIconPackId == pack.id;

    return GestureDetector(
      onTap: () => _onIconPackTap(pack),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: currentExt.scaffoldBackground,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isCurrent
                ? currentExt.primary
                : currentExt.textHint.withValues(alpha: 0.2),
            width: isCurrent ? 2 : 1,
          ),
        ),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pack.name,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: currentExt.textPrimary,
                  ),
                ),
                const Spacer(),
                Center(
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: Color(pack.backgroundColor),
                      shape: BoxShape.circle,
                      border: pack.id == 'minimal'
                          ? Border.all(
                              color: currentExt.textHint.withValues(alpha: 0.3),
                              width: 0.5,
                            )
                          : null,
                    ),
                    child: Image.asset(
                      'assets/icon/icon2_fg_white.png',
                      width: 26,
                      height: 26,
                      color: Color(pack.foregroundColor),
                      colorBlendMode: BlendMode.srcIn,
                    ),
                  ),
                ),
              ],
            ),
            if (pack.isPro)
              Positioned(
                top: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: currentExt.goldAccent,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'Pro',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            if (isCurrent)
              Positioned(
                bottom: 0,
                right: 0,
                child: Icon(
                  Icons.check_circle,
                  color: currentExt.primary,
                  size: 22,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _onIconPackTap(IconPack pack) async {
    if (_currentIconPackId == pack.id) {
      if (mounted) Navigator.of(context).pop();
      return;
    }

    if (pack.isPro) {
      final active = await ProGate.tryAccess(context);
      if (!active) return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('selected_icon_pack', pack.id);

    final success = await IconPackSwitcher.switchTo(pack.id);

    if (!mounted) return;

    if (success) {
      setState(() => _currentIconPackId = pack.id);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 12),
              Text('正在切换到「${pack.name}」图标...'),
            ],
          ),
          duration: const Duration(seconds: 3),
        ),
      );

      await Future.delayed(const Duration(seconds: 3));
      if (mounted) {
        Navigator.of(context).pop();
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('图标切换失败，请重试'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
}
