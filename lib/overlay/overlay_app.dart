import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_font.dart';
import '../theme/app_theme.dart';
import '../theme/custom_theme.dart';
import 'overlay_home.dart';

class OverlayApp extends StatefulWidget {
  const OverlayApp({super.key});

  @override
  State<OverlayApp> createState() => _OverlayAppState();
}

class _OverlayAppState extends State<OverlayApp> {
  AppThemeDefinition _theme = AppThemes.defaultTheme;
  AppFontChoice _font = kDefaultAppFontChoice;

  String? _loadedPrefsKey;

  @override
  void initState() {
    super.initState();
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final themeId = prefs.getString('selected_theme');
      final fontId = prefs.getString(kAppFontPrefKey);
      final prefsKey = '${themeId ?? ''}|${fontId ?? ''}';
      if (prefsKey == _loadedPrefsKey) return;
      var theme = await loadThemeById(themeId) ?? AppThemes.defaultTheme;
      if (theme.id == 'neumorphism') {
        theme = AppThemes.defaultTheme;
        print('🎨 [OverlayApp] 拟物主题不适用于悬浮窗，降级为默认青');
      }
      _loadedPrefsKey = prefsKey;
      if (mounted) {
        setState(() {
          _theme = theme;
          _font = parseAppFontChoice(fontId);
        });
      }
      print('🎨 [OverlayApp] 加载主题: ${theme.name}，字体: ${_font.label}');
    } catch (e) {
      print('⚠️ [OverlayApp] 加载主题失败: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: _theme.toThemeData(font: _font),
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: OverlayHome(
        onThemePrefsChanged: () {
          _loadTheme();
        },
      ),
    );
  }
}
