import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_theme.dart';
import 'app_theme_extension.dart';

const kCustomThemeId = 'custom';

const kCustomThemeDataKey = 'custom_theme_data';

class CustomThemeConfig {
  final int seed;
  final int? scaffoldBackground;
  final int? fabReady;
  final int? selectionBackground;

  const CustomThemeConfig({
    required this.seed,
    this.scaffoldBackground,
    this.fabReady,
    this.selectionBackground,
  });

  Map<String, dynamic> toJson() => {
    'seed': seed,
    if (scaffoldBackground != null) 'scaffoldBackground': scaffoldBackground,
    if (fabReady != null) 'fabReady': fabReady,
    if (selectionBackground != null) 'selectionBackground': selectionBackground,
  };

  static CustomThemeConfig? tryParseJson(String raw) {
    try {
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return null;
      final seed = map['seed'];
      if (seed is! int) return null;
      return CustomThemeConfig(
        seed: seed,
        scaffoldBackground: _optionalColor(map['scaffoldBackground']),
        fabReady: _optionalColor(map['fabReady']),
        selectionBackground: _optionalColor(map['selectionBackground']),
      );
    } catch (_) {
      return null;
    }
  }

  static int? _optionalColor(dynamic v) => v is int ? v : null;

  static Future<CustomThemeConfig?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(kCustomThemeDataKey);
    if (raw == null || raw.isEmpty) return null;
    return tryParseJson(raw);
  }

  static Future<void> save(CustomThemeConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kCustomThemeDataKey, jsonEncode(config.toJson()));
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(kCustomThemeDataKey);
  }

  static Future<bool> exists() async => await load() != null;

  CustomThemeConfig copyWith({
    int? seed,
    bool clearScaffoldBackground = false,
    int? scaffoldBackground,
    bool clearFabReady = false,
    int? fabReady,
    bool clearSelectionBackground = false,
    int? selectionBackground,
  }) {
    return CustomThemeConfig(
      seed: seed ?? this.seed,
      scaffoldBackground: clearScaffoldBackground
          ? null
          : (scaffoldBackground ?? this.scaffoldBackground),
      fabReady: clearFabReady ? null : (fabReady ?? this.fabReady),
      selectionBackground: clearSelectionBackground
          ? null
          : (selectionBackground ?? this.selectionBackground),
    );
  }
}

double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

AppThemeDefinition generateCustomTheme(CustomThemeConfig config) {
  final seed = Color(config.seed);
  final hsl = HSLColor.fromColor(seed);
  final s = hsl.saturation;
  final l = hsl.lightness;

  final primary = seed;
  final primaryLight = hsl
      .withSaturation((s * 0.55).clamp(0.0, 0.55))
      .withLightness(0.82)
      .toColor();
  final primaryDark = hsl.withLightness((l * 0.72).clamp(0.15, 0.45)).toColor();
  final recScaffoldBackground = hsl
      .withSaturation((s * 0.2).clamp(0.0, 0.12))
      .withLightness(0.965)
      .toColor();
  final positiveAccent = hsl
      .withSaturation((s * 0.35).clamp(0.0, 0.35))
      .withLightness(0.93)
      .toColor();
  final splashBackground = hsl
      .withSaturation((s * 0.8).clamp(0.0, 0.45))
      .withLightness((l * 0.55).clamp(0.14, 0.30))
      .toColor();
  final timeHighlightBg = hsl
      .withSaturation((s * 0.5).clamp(0.0, 0.5))
      .withLightness(0.88)
      .toColor();
  final white = Colors.white;
  final textOnPrimary = contrastRatio(primary, white) >= 3.0
      ? white
      : hsl.withLightness(0.13).toColor();
  final recFabReady = l > 0.55 ? primaryDark : primary;

  final scaffoldBackground = config.scaffoldBackground != null
      ? Color(config.scaffoldBackground!)
      : recScaffoldBackground;
  final fabReady = config.fabReady != null
      ? Color(config.fabReady!)
      : recFabReady;
  final selectionBackground = config.selectionBackground != null
      ? Color(config.selectionBackground!)
      : primaryLight;

  return AppThemeDefinition(
    id: kCustomThemeId,
    name: '自定义',
    seedColor: seed,
    isPro: true,
    extension: AppThemeExtension(
      primary: primary,
      primaryLight: selectionBackground,
      primaryDark: primaryDark,
      surface: Colors.white,
      cardBackground: Colors.white,
      scaffoldBackground: scaffoldBackground,
      textPrimary: const Color(0xDD000000),
      textSecondary: const Color(0x8A000000),
      textHint: Colors.grey,
      textOnPrimary: textOnPrimary,
      positiveAccent: positiveAccent,
      positiveText: primaryDark,
      warningAccent: const Color(0xFFFFF3E0),
      warningText: const Color(0xFFE65100),
      dangerAccent: const Color(0xFFE57373),
      timeHighlight: primaryDark,
      timeHighlightBg: timeHighlightBg,
      splashBackground: splashBackground,
      goldAccent: const Color(0xFFD4A437),
      goldLight: const Color(0xFFFFF8E7),
      goldBorder: const Color(0xFFE6C158),
      fabReady: fabReady,
      fabRecording: const Color(0xFFFF5252),
      fabProcessing: const Color(0xFFFFAB40),
      fabDisabled: Colors.grey,
      divider: const Color(0x14000000),
      isDarkOverlay: false,
    ),
  );
}

Future<AppThemeDefinition?> loadThemeById(String? themeId) async {
  if (themeId == kCustomThemeId) {
    final config = await CustomThemeConfig.load();
    if (config == null) return null;
    return generateCustomTheme(config);
  }
  return AppThemes.findById(themeId);
}
