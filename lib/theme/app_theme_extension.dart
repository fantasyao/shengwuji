import 'package:flutter/material.dart';

@immutable
class AppThemeExtension extends ThemeExtension<AppThemeExtension> {
  final Color primary;

  final Color primaryLight;

  final Color primaryDark;

  final Color surface;

  final Color cardBackground;

  final Color scaffoldBackground;

  final Color textPrimary;

  final Color textSecondary;

  final Color textHint;

  final Color textOnPrimary;

  final Color positiveAccent;

  final Color positiveText;

  final Color warningAccent;

  final Color warningText;

  final Color dangerAccent;

  final Color timeHighlight;

  final Color timeHighlightBg;

  Color get linkColor => timeHighlight;

  final Color splashBackground;

  final List<Color>? splashGradient;

  final Color? splashGlow;

  final Color goldAccent;

  final Color goldLight;

  final Color goldBorder;

  final Color fabReady;

  final Color fabRecording;

  final Color fabProcessing;

  final Color fabDisabled;

  final Color divider;

  final bool isDarkOverlay;

  final Color neuShadowDark;

  final Color neuShadowLight;

  final bool isNeumorphic;

  const AppThemeExtension({
    required this.primary,
    required this.primaryLight,
    required this.primaryDark,
    required this.surface,
    required this.cardBackground,
    required this.scaffoldBackground,
    required this.textPrimary,
    required this.textSecondary,
    required this.textHint,
    required this.textOnPrimary,
    required this.positiveAccent,
    required this.positiveText,
    required this.warningAccent,
    required this.warningText,
    required this.dangerAccent,
    required this.timeHighlight,
    required this.timeHighlightBg,
    required this.splashBackground,
    this.splashGradient,
    this.splashGlow,
    required this.goldAccent,
    required this.goldLight,
    required this.goldBorder,
    required this.fabReady,
    required this.fabRecording,
    required this.fabProcessing,
    required this.fabDisabled,
    required this.divider,
    required this.isDarkOverlay,
    this.neuShadowDark = const Color(0x1A000000),
    this.neuShadowLight = Colors.white,
    this.isNeumorphic = false,
  });

  @override
  AppThemeExtension copyWith({
    Color? primary,
    Color? primaryLight,
    Color? primaryDark,
    Color? surface,
    Color? cardBackground,
    Color? scaffoldBackground,
    Color? textPrimary,
    Color? textSecondary,
    Color? textHint,
    Color? textOnPrimary,
    Color? positiveAccent,
    Color? positiveText,
    Color? warningAccent,
    Color? warningText,
    Color? dangerAccent,
    Color? timeHighlight,
    Color? timeHighlightBg,
    Color? splashBackground,
    List<Color>? splashGradient,
    Color? splashGlow,
    Color? goldAccent,
    Color? goldLight,
    Color? goldBorder,
    Color? fabReady,
    Color? fabRecording,
    Color? fabProcessing,
    Color? fabDisabled,
    Color? divider,
    bool? isDarkOverlay,
    Color? neuShadowDark,
    Color? neuShadowLight,
    bool? isNeumorphic,
  }) {
    return AppThemeExtension(
      primary: primary ?? this.primary,
      primaryLight: primaryLight ?? this.primaryLight,
      primaryDark: primaryDark ?? this.primaryDark,
      surface: surface ?? this.surface,
      cardBackground: cardBackground ?? this.cardBackground,
      scaffoldBackground: scaffoldBackground ?? this.scaffoldBackground,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textHint: textHint ?? this.textHint,
      textOnPrimary: textOnPrimary ?? this.textOnPrimary,
      positiveAccent: positiveAccent ?? this.positiveAccent,
      positiveText: positiveText ?? this.positiveText,
      warningAccent: warningAccent ?? this.warningAccent,
      warningText: warningText ?? this.warningText,
      dangerAccent: dangerAccent ?? this.dangerAccent,
      timeHighlight: timeHighlight ?? this.timeHighlight,
      timeHighlightBg: timeHighlightBg ?? this.timeHighlightBg,
      splashBackground: splashBackground ?? this.splashBackground,
      splashGradient: splashGradient ?? this.splashGradient,
      splashGlow: splashGlow ?? this.splashGlow,
      goldAccent: goldAccent ?? this.goldAccent,
      goldLight: goldLight ?? this.goldLight,
      goldBorder: goldBorder ?? this.goldBorder,
      fabReady: fabReady ?? this.fabReady,
      fabRecording: fabRecording ?? this.fabRecording,
      fabProcessing: fabProcessing ?? this.fabProcessing,
      fabDisabled: fabDisabled ?? this.fabDisabled,
      divider: divider ?? this.divider,
      isDarkOverlay: isDarkOverlay ?? this.isDarkOverlay,
      neuShadowDark: neuShadowDark ?? this.neuShadowDark,
      neuShadowLight: neuShadowLight ?? this.neuShadowLight,
      isNeumorphic: isNeumorphic ?? this.isNeumorphic,
    );
  }

  @override
  AppThemeExtension lerp(AppThemeExtension other, double t) {
    return AppThemeExtension(
      primary: Color.lerp(primary, other.primary, t)!,
      primaryLight: Color.lerp(primaryLight, other.primaryLight, t)!,
      primaryDark: Color.lerp(primaryDark, other.primaryDark, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      cardBackground: Color.lerp(cardBackground, other.cardBackground, t)!,
      scaffoldBackground: Color.lerp(
        scaffoldBackground,
        other.scaffoldBackground,
        t,
      )!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textHint: Color.lerp(textHint, other.textHint, t)!,
      textOnPrimary: Color.lerp(textOnPrimary, other.textOnPrimary, t)!,
      positiveAccent: Color.lerp(positiveAccent, other.positiveAccent, t)!,
      positiveText: Color.lerp(positiveText, other.positiveText, t)!,
      warningAccent: Color.lerp(warningAccent, other.warningAccent, t)!,
      warningText: Color.lerp(warningText, other.warningText, t)!,
      dangerAccent: Color.lerp(dangerAccent, other.dangerAccent, t)!,
      timeHighlight: Color.lerp(timeHighlight, other.timeHighlight, t)!,
      timeHighlightBg: Color.lerp(timeHighlightBg, other.timeHighlightBg, t)!,
      splashBackground: Color.lerp(
        splashBackground,
        other.splashBackground,
        t,
      )!,
      splashGradient: t < 0.5 ? splashGradient : other.splashGradient,
      splashGlow: t < 0.5 ? splashGlow : other.splashGlow,
      goldAccent: Color.lerp(goldAccent, other.goldAccent, t)!,
      goldLight: Color.lerp(goldLight, other.goldLight, t)!,
      goldBorder: Color.lerp(goldBorder, other.goldBorder, t)!,
      fabReady: Color.lerp(fabReady, other.fabReady, t)!,
      fabRecording: Color.lerp(fabRecording, other.fabRecording, t)!,
      fabProcessing: Color.lerp(fabProcessing, other.fabProcessing, t)!,
      fabDisabled: Color.lerp(fabDisabled, other.fabDisabled, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      isDarkOverlay: t < 0.5 ? isDarkOverlay : other.isDarkOverlay,
      neuShadowDark: Color.lerp(neuShadowDark, other.neuShadowDark, t)!,
      neuShadowLight: Color.lerp(neuShadowLight, other.neuShadowLight, t)!,
      isNeumorphic: t < 0.5 ? isNeumorphic : other.isNeumorphic,
    );
  }

  static AppThemeExtension of(BuildContext context) {
    return Theme.of(context).extension<AppThemeExtension>()!;
  }

  bool get isDarkSurface => scaffoldBackground.computeLuminance() < 0.2;

  Color get fabContentColor => isDarkSurface ? Colors.black87 : Colors.white;

  List<BoxShadow> get fabClayShadow {
    return isDarkSurface
        ? [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              offset: const Offset(0, 4),
              blurRadius: 10,
            ),
          ]
        : [
            BoxShadow(
              color: Colors.white.withValues(alpha: 0.4),
              offset: const Offset(-4, -4),
              blurRadius: 8,
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              offset: const Offset(4, 4),
              blurRadius: 10,
            ),
          ];
  }
}
