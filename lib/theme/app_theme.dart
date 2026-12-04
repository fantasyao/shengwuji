import 'package:flutter/material.dart';
import 'app_font.dart';
import 'app_theme_extension.dart';

class AppThemeDefinition {
  final String id;

  final String name;

  final Color seedColor;

  final bool isPro;

  final Brightness brightness;

  final AppThemeExtension extension;

  const AppThemeDefinition({
    required this.id,
    required this.name,
    required this.seedColor,
    this.isPro = false,
    this.brightness = Brightness.light,
    required this.extension,
  });

  ThemeData toThemeData({AppFontChoice font = kDefaultAppFontChoice}) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
    );
    final family = font.fontFamily;

    return ThemeData(
      fontFamily: family,
      textTheme: _buildTextTheme(family),
      colorScheme: colorScheme,
      useMaterial3: true,
      extensions: [extension],
    );
  }

  static TextTheme _buildTextTheme(String? family) => TextTheme(
    bodyLarge: TextStyle(fontFamily: family),
    bodyMedium: TextStyle(fontFamily: family),
    bodySmall: TextStyle(fontFamily: family),
    displayLarge: TextStyle(fontFamily: family),
    displayMedium: TextStyle(fontFamily: family),
    displaySmall: TextStyle(fontFamily: family),
    headlineLarge: TextStyle(fontFamily: family),
    headlineMedium: TextStyle(fontFamily: family),
    headlineSmall: TextStyle(fontFamily: family),
    titleLarge: TextStyle(fontFamily: family),
    titleMedium: TextStyle(fontFamily: family),
    titleSmall: TextStyle(fontFamily: family),
    labelLarge: TextStyle(fontFamily: family),
    labelMedium: TextStyle(fontFamily: family),
    labelSmall: TextStyle(fontFamily: family),
  );
}

class AppThemes {
  static const all = [
    defaultTeal,
    warmOrange,
    forestGreen,
    skyBlue,
    neumorphism,
  ];

  static const defaultTheme = defaultTeal;

  static AppThemeDefinition? findById(String? id) {
    if (id == null) return null;
    for (final t in all) {
      if (t.id == id) return t;
    }
    return null;
  }

  static const defaultTeal = AppThemeDefinition(
    id: 'default_teal',
    name: '默认青',
    seedColor: Color(0xFF009688),
    isPro: false,
    extension: AppThemeExtension(
      primary: Color(0xFF009688),
      primaryLight: Color(0xFFB2DFDB),
      primaryDark: Color(0xFF00796B),
      surface: Colors.white,
      cardBackground: Colors.white,
      scaffoldBackground: Color(0xFFF5F5F5),
      textPrimary: Color(0xDD000000),
      textSecondary: Color(0x8A000000),
      textHint: Colors.grey,
      textOnPrimary: Colors.white,
      positiveAccent: Color(0xFFE0F2F1),
      positiveText: Color(0xFF00796B),
      warningAccent: Color(0xFFFFF3E0),
      warningText: Color(0xFFE65100),
      dangerAccent: Color(0xFFE57373),
      timeHighlight: Color(0xFF1976D2),
      timeHighlightBg: Color(0xFFBBDEFB),
      splashBackground: Color(0xFF13253C),
      splashGradient: [Color(0xFF0D1B2E), Color(0xFF13253C), Color(0xFF16304A)],
      splashGlow: Color(0x5A5E9EDC),
      goldAccent: Color(0xFFD4A437),
      goldLight: Color(0xFFFFF8E7),
      goldBorder: Color(0xFFE6C158),
      fabReady: Color(0xFF009688),
      fabRecording: Color(0xFFFF5252),
      fabProcessing: Color(0xFFFFAB40),
      fabDisabled: Colors.grey,
      divider: Color(0x14000000),
      isDarkOverlay: false,
    ),
  );

  static const warmOrange = AppThemeDefinition(
    id: 'warm_orange',
    name: '暖橙',
    seedColor: Color(0xFFE65100),
    isPro: false,
    extension: AppThemeExtension(
      primary: Color(0xFFE65100),
      primaryLight: Color(0xFFFFCC80),
      primaryDark: Color(0xFFBF360C),
      surface: Colors.white,
      cardBackground: Color(0xFFFFFBF5),
      scaffoldBackground: Color(0xFFFFF8E1),
      textPrimary: Color(0xDD000000),
      textSecondary: Color(0x8A000000),
      textHint: Colors.grey,
      textOnPrimary: Colors.white,
      positiveAccent: Color(0xFFFFF3E0),
      positiveText: Color(0xFFE65100),
      warningAccent: Color(0xFFFFF8E1),
      warningText: Color(0xFFBF360C),
      dangerAccent: Color(0xFFEF5350),
      timeHighlight: Color(0xFFE65100),
      timeHighlightBg: Color(0xFFFFE0B2),
      splashBackground: Color(0xFF3E2723),
      goldAccent: Color(0xFFD4A437),
      goldLight: Color(0xFFFFF8E7),
      goldBorder: Color(0xFFE6C158),
      fabReady: Color(0xFFE65100),
      fabRecording: Color(0xFFFF5252),
      fabProcessing: Color(0xFFFFAB40),
      fabDisabled: Colors.grey,
      divider: Color(0x14000000),
      isDarkOverlay: false,
    ),
  );

  static const forestGreen = AppThemeDefinition(
    id: 'forest_green',
    name: '墨绿',
    seedColor: Color(0xFF2E7D32),
    isPro: false,
    extension: AppThemeExtension(
      primary: Color(0xFF2E7D32),
      primaryLight: Color(0xFFA5D6A7),
      primaryDark: Color(0xFF1B5E20),
      surface: Colors.white,
      cardBackground: Color(0xFFF1F8E9),
      scaffoldBackground: Color(0xFFF5F5F0),
      textPrimary: Color(0xDD000000),
      textSecondary: Color(0x8A000000),
      textHint: Colors.grey,
      textOnPrimary: Colors.white,
      positiveAccent: Color(0xFFE8F5E9),
      positiveText: Color(0xFF2E7D32),
      warningAccent: Color(0xFFFFF3E0),
      warningText: Color(0xFFE65100),
      dangerAccent: Color(0xFFEF5350),
      timeHighlight: Color(0xFF2E7D32),
      timeHighlightBg: Color(0xFFC8E6C9),
      splashBackground: Color(0xFF1B5E20),
      goldAccent: Color(0xFFD4A437),
      goldLight: Color(0xFFFFF8E7),
      goldBorder: Color(0xFFE6C158),
      fabReady: Color(0xFF2E7D32),
      fabRecording: Color(0xFFFF5252),
      fabProcessing: Color(0xFFFFAB40),
      fabDisabled: Colors.grey,
      divider: Color(0x14000000),
      isDarkOverlay: false,
    ),
  );

  static const skyBlue = AppThemeDefinition(
    id: 'sky_blue',
    name: '晴空蓝',
    seedColor: Color(0xFF7CCAF4),
    isPro: true,
    extension: AppThemeExtension(
      primary: Color(0xFF7CCAF4),
      primaryLight: Color(0xFFBFE2F9),
      primaryDark: Color(0xFF4FA6E0),
      surface: Colors.white,
      cardBackground: Color(0xFFF8FBFE),
      scaffoldBackground: Color(0xFFF0F6FB),
      textPrimary: Color(0xDD000000),
      textSecondary: Color(0x8A000000),
      textHint: Colors.grey,
      textOnPrimary: Color(0xFF0D2A40),
      positiveAccent: Color(0xFFE0F2FB),
      positiveText: Color(0xFF1976D2),
      warningAccent: Color(0xFFFFF3E0),
      warningText: Color(0xFFE65100),
      dangerAccent: Color(0xFFE57373),
      timeHighlight: Color(0xFF1976D2),
      timeHighlightBg: Color(0xFFBBDEFB),
      splashBackground: Color(0xFF2C5A7C),
      goldAccent: Color(0xFFD4A437),
      goldLight: Color(0xFFFFF8E7),
      goldBorder: Color(0xFFE6C158),
      fabReady: Color(0xFF7CCAF4),
      fabRecording: Color(0xFFFF5252),
      fabProcessing: Color(0xFFFFAB40),
      fabDisabled: Colors.grey,
      divider: Color(0x14000000),
      isDarkOverlay: false,
    ),
  );

  static const neumorphism = AppThemeDefinition(
    id: 'neumorphism',
    name: '新拟物',
    seedColor: Color(0xFF009688),
    isPro: true,
    extension: AppThemeExtension(
      primary: Color(0xFF009688),
      primaryLight: Color(0xFFB2DFDB),
      primaryDark: Color(0xFF00806F),
      surface: Color(0xFFE0E5EC),
      cardBackground: Color(0xFFE0E5EC),
      scaffoldBackground: Color(0xFFE0E5EC),
      textPrimary: Color(0xFF3D4A5C),
      textSecondary: Color(0xFF7D8AA0),
      textHint: Color(0xFF9DABBD),
      textOnPrimary: Colors.white,
      positiveAccent: Color(0xFFDEEBE8),
      positiveText: Color(0xFF00806F),
      warningAccent: Color(0xFFF0E8DC),
      warningText: Color(0xFFE65100),
      dangerAccent: Color(0xFFE57373),
      timeHighlight: Color(0xFF1976D2),
      timeHighlightBg: Color(0xFFD6E4F5),
      splashBackground: Color(0xFF2C3E50),
      goldAccent: Color(0xFFD4A437),
      goldLight: Color(0xFFFFF8E7),
      goldBorder: Color(0xFFE6C158),
      fabReady: Color(0xFF009688),
      fabRecording: Color(0xFFFF5252),
      fabProcessing: Color(0xFFFFAB40),
      fabDisabled: Colors.grey,
      divider: Color(0x1F3D4A5C),
      isDarkOverlay: false,
      neuShadowDark: Color(0xFFAEB9C9),
      neuShadowLight: Color(0xFFFFFFFF),
      isNeumorphic: true,
    ),
  );

  static const dark = AppThemeDefinition(
    id: 'dark_standard',
    name: '深色',
    seedColor: Color(0xFF009688),
    isPro: false,
    brightness: Brightness.dark,
    extension: AppThemeExtension(
      primary: Color(0xFF009688),
      primaryLight: Color(0xFF1E3A38),
      primaryDark: Color(0xFF80CBC4),
      surface: Color(0xFF1E1E1E),
      cardBackground: Color(0xFF1E1E1E),
      scaffoldBackground: Color(0xFF121212),
      textPrimary: Color(0xDEFFFFFF),
      textSecondary: Color(0x99FFFFFF),
      textHint: Color(0x61FFFFFF),
      textOnPrimary: Colors.white,
      positiveAccent: Color(0xFF1B3A37),
      positiveText: Color(0xFF80CBC4),
      warningAccent: Color(0xFF3D2E1A),
      warningText: Color(0xFFFFCC80),
      dangerAccent: Color(0xFFEF5350),
      timeHighlight: Color(0xFF90CAF9),
      timeHighlightBg: Color(0xFF1A2E44),
      splashBackground: Color(0xFF13253C),
      splashGradient: [Color(0xFF0D1B2E), Color(0xFF13253C), Color(0xFF16304A)],
      splashGlow: Color(0x5A5E9EDC),
      goldAccent: Color(0xFFD4A437),
      goldLight: Color(0xFFFFF8E7),
      goldBorder: Color(0xFFE6C158),
      fabReady: Color(0xFF009688),
      fabRecording: Color(0xFFFF5252),
      fabProcessing: Color(0xFFFFAB40),
      fabDisabled: Colors.grey,
      divider: Color(0x1FFFFFFF),
      isDarkOverlay: true,
    ),
  );
}

const kThemeModePrefKey = 'theme_mode';

ThemeMode parseThemeMode(String? raw) => switch (raw) {
  'light' => ThemeMode.light,
  'dark' => ThemeMode.dark,
  _ => ThemeMode.system,
};
