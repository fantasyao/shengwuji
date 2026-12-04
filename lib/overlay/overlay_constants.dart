import 'package:flutter/material.dart';

enum HandleTheme { duo, bluePurple, pill3d }

enum VoiceMemoCapsuleStyle { black, blue }

enum ScreenOffAction { keepHandle, enterEdgeLine, closeOverlay }

extension HandleThemeVisuals on HandleTheme {
  Color get capsuleTopColor => switch (this) {
    HandleTheme.duo => OverlayConstants.handleCapsuleTopColor,
    HandleTheme.bluePurple => OverlayConstants.defaultCardColor,
    HandleTheme.pill3d => const Color(0xFFF7F8F6),
  };

  Color get capsuleBottomColor => switch (this) {
    HandleTheme.duo => OverlayConstants.handleCapsuleBottomColor,
    HandleTheme.bluePurple => const Color(0xFFAE82E4),
    HandleTheme.pill3d => const Color(0xFFE0524E),
  };

  Color get iconColor => switch (this) {
    HandleTheme.duo => capsuleBottomColor,
    _ => Colors.white,
  };

  Color get labelColor => Colors.white;

  bool get showsIcon => this != HandleTheme.pill3d;

  bool get isPill3d => this == HandleTheme.pill3d;
}

class OverlayConstants {
  OverlayConstants._();

  static const int handleWidth = 28;

  static const int handleHeight = 88;

  static double get handleWindowHeightThreshold =>
      (handleHeight + voiceMemoWindowHeight) / 2;

  static bool isCapsuleHeightWindow(double maxHeight) =>
      maxHeight < handleWindowHeightThreshold;

  static const String handleSizePrefKey = 'overlay_handle_size_percent';
  static const int handleSizeDefaultPercent = 100;

  static const List<int> handleSizePercents = [100, 75, 50];

  static int parseHandleSizePercent(int? raw) =>
      raw != null && handleSizePercents.contains(raw)
      ? raw
      : handleSizeDefaultPercent;

  static bool isMiniHandleSize(int percent) =>
      percent <= handleSizePercents.last;

  static bool handleShowsLabel(int percent, HandleTheme theme) =>
      percent >= handleSizePercents.first && theme != HandleTheme.pill3d;

  static const String fontSizeStepPrefKey = 'overlay_font_size_step';
  static const int fontSizeStepMin = -2;
  static const int fontSizeStepMax = 2;
  static const int fontSizeStepDefault = 0;

  static const String expandAllCardsPrefKey = 'overlay_expand_all_cards';

  static int parseFontSizeStep(int? raw) => raw == null
      ? fontSizeStepDefault
      : raw.clamp(fontSizeStepMin, fontSizeStepMax);

  static double fontScaled(double base, int step) => base + step;

  static const String handleThemePrefKey = 'overlay_handle_theme';

  static HandleTheme parseHandleTheme(String? raw) =>
      raw != null && HandleTheme.values.asNameMap().containsKey(raw)
      ? HandleTheme.values.byName(raw)
      : HandleTheme.duo;

  static const double _handleCapsuleBaseWidth = 24.0;
  static const double _handleCapsuleBaseHeight = 80.0;

  static double handleCapsuleWidth(int percent) =>
      _handleCapsuleBaseWidth * percent / 100;
  static double handleCapsuleHeight(int percent) =>
      _handleCapsuleBaseHeight * percent / 100;

  static double handleInsetHorizontalOf(int percent) =>
      (handleWidth - handleCapsuleWidth(percent)) / 2;
  static double handleInsetVerticalOf(int percent) =>
      (handleHeight - handleCapsuleHeight(percent)) / 2;

  static const double handleIconSizeMini = 9.0;

  static const String handleLabel = '闪记';

  static const double handleIconSize = 13.0;

  static const double handleFontSize = 10.0;

  static const Color handleCapsuleTopColor = Color(0xFFF5F6F3);
  static const Color handleCapsuleBottomColor = Color(0xFF2E9F5C);

  static const Color handleSeamColor = Color(0x24000000);

  static const double handleRestingOpacity = 0.93;

  static const double edgeSwipeThreshold = 4;

  static bool swipeExceeds(
    double? primaryDelta, {
    required bool towardLeft,
    double threshold = edgeSwipeThreshold,
  }) {
    if (primaryDelta == null) return false;
    return towardLeft ? primaryDelta < -threshold : primaryDelta > threshold;
  }

  static const double expandedWidthRatio = 0.72;

  static const double expandedPanelWidthRatio = 0.92;

  static const Duration animationDuration = Duration(milliseconds: 200);

  static const Interval cardFadeInInterval = Interval(0.5, 1.0);

  static const Interval cardFadeOutInterval = Interval(0.5, 1.0);

  static const Duration cardEditFadeDuration = Duration(milliseconds: 120);

  static const Curve cardResizeCurve = Curves.linear;

  static const double cardHeight = 46.0;

  static const double cardMinWidth = 60.0;

  static const double cardSpacing = 10.0;

  static const double cardHPadding = 10.0;

  static const double cardFontSize = 13.0;

  static const double bigBangFontSize = 17.0;

  static const Color bigBangBackground = Color(0xFAFFFFFF);

  static const Color bigBangBackgroundDark = Color(0xFA101319);

  static const Color bigBangScrimColor = Color(0x59000000);

  static const double bigBangCornerRadius = 20.0;

  static const double cardCollapsedFontSize = 12.0;

  static const double cardExpandedRadius = 16.0;

  static const double cardBorderWidth = 1.5;

  static const double cardPlayButtonSize = 30.0;

  static const double cardPlayIconSize = 20.0;

  static const double cardPlayButtonHitSize = 40.0;

  static const Duration archiveRefreshDelay = Duration(milliseconds: 250);

  static const Duration panelSlideDuration = Duration(milliseconds: 240);

  static const Duration postResizeFadeDuration = Duration(milliseconds: 480);

  static const int maxVisibleDiaryCards = 10;

  static const double panelListMaxHeight =
      maxVisibleDiaryCards * (cardHeight + cardSpacing) + 8;

  static const String panelMaxCardsPrefKey = 'overlay_panel_max_cards';

  static const double panelHeaderTopPadding = 40.0;

  static const int panelMaxCardsMin = 6;

  static const int panelMaxCardsMax = maxVisibleDiaryCards;
  static const int panelMaxCardsDefault = maxVisibleDiaryCards;

  static int parsePanelMaxCards(int? raw) => raw == null
      ? panelMaxCardsDefault
      : raw.clamp(panelMaxCardsMin, panelMaxCardsMax);

  static double panelListMaxHeightFor(int cards) =>
      cards * (cardHeight + cardSpacing) + 8;

  static double panelTopOffsetFor(int cards) =>
      (panelMaxCardsDefault - cards) * (cardHeight + cardSpacing);

  static const String panelButtonsBottomPrefKey =
      'overlay_panel_buttons_bottom';

  static const double panelHeaderBottomPadding = 48.0;

  static Alignment panelAlignment({
    required bool dockLeft,
    required bool buttonsBottom,
  }) {
    if (buttonsBottom) {
      return dockLeft ? Alignment.bottomLeft : Alignment.bottomRight;
    }
    return dockLeft ? Alignment.topLeft : Alignment.topRight;
  }

  static EdgeInsets panelHeaderPadding({
    required bool dockLeft,
    required bool buttonsBottom,
  }) => buttonsBottom
      ? EdgeInsets.fromLTRB(
          dockLeft ? 8 : 16,
          4,
          dockLeft ? 16 : 8,
          panelHeaderBottomPadding,
        )
      : EdgeInsets.fromLTRB(
          dockLeft ? 8 : 16,
          panelHeaderTopPadding,
          dockLeft ? 16 : 8,
          4,
        );

  static double panelListBottomPadding(bool buttonsBottom) =>
      buttonsBottom ? 8.0 : 48.0;

  static const int bigBangMainAppRefCards = 8;

  static double get bigBangMainAppTopInset =>
      panelHeaderTopPadding + panelTopOffsetFor(bigBangMainAppRefCards);

  static const Color defaultCardColor = Color(0xFF6F9AF0);

  static const EdgeInsets panelPadding = EdgeInsets.symmetric(horizontal: 8);

  static const double bodyFontSize = 14.0;

  static const double bodyLineHeight = 1.5;

  static const double checklistFontSize = 13.0;

  static const double checklistLineHeight = 1.4;

  static const double voiceMemoBaseWidth = 150.0;

  static const double voiceMemoGrowthPerSec = 40.0;

  static const double voiceMemoMaxWidth = 300.0;

  static const double voiceMemoCapsuleHeight = 44.0;

  static const double voiceMemoTailReach = 5.0;

  static const double voiceMemoTailHalfBase = 6.0;

  static const double voiceMemoStopZoneWidth = 44.0;

  static const double voiceMemoStopVisualSize = 28.0;

  static const double voiceMemoEdgeMargin = 12.0;

  static const double voiceMemoContentInset = 10.0;

  static const int voiceMemoTimerRevealSeconds = 10;

  static const double voiceMemoTimerFontSize = 13.0;

  static const double voiceMemoTimerOpacity = 0.7;

  static const double voiceMemoTimerSlotWidth = 30.0;

  static const Duration voiceMemoTimerFadeDuration = Duration(
    milliseconds: 600,
  );

  static const double voiceMemoAutoStopMinWidth = 170.0;

  static const int voiceMemoStopHintMaxShows = 2;

  static const String voiceMemoStopHintCountPrefKey =
      'overlay_voice_memo_hint_shown_count';

  static const String voiceMemoCapsuleStylePrefKey =
      'overlay_voice_memo_capsule_style';

  static VoiceMemoCapsuleStyle parseVoiceMemoCapsuleStyle(String? raw) =>
      raw != null && VoiceMemoCapsuleStyle.values.asNameMap().containsKey(raw)
      ? VoiceMemoCapsuleStyle.values.byName(raw)
      : VoiceMemoCapsuleStyle.black;

  static const Color voiceMemoBlueBorderColor = Color(0xEBFFFFFF);

  static const double voiceMemoBlueBorderWidth = 1.5;

  static const double voiceMemoHintBorderWidth = 1.0;

  static const double voiceMemoHintGap = 3.0;

  static const int voiceMemoWindowWidth = 312;

  static const int voiceMemoWindowHeight = 84;

  static const double voiceMemoTranscribingWidth = 140.0;

  static const int voiceMemoMaxSeconds = 300;

  static const double voiceMemoWaveHeight = 24.0;

  static const double voiceMemoWaveGain = 8.0;

  static const double voiceMemoWaveCurve = 0.65;

  static const double voiceMemoWaveFloor = 0.1;

  static const int voiceMemoWaveSeedBars = 2;

  static const int voiceMemoWaveMaxSamples = 80;

  static const int voiceMemoWorkerIdleSeconds = 120;

  static const int voiceMemoSuccessHapticMinSeconds = 30;

  static const int autoHideDefaultSeconds = 10;

  static const int autoHideNeverSeconds = -1;

  static ScreenOffAction screenOffActionFor(
    int autoHideSeconds, {
    required bool edgeLineEnabled,
  }) {
    if (autoHideSeconds == autoHideNeverSeconds) {
      return ScreenOffAction.keepHandle;
    }
    return edgeLineEnabled
        ? ScreenOffAction.enterEdgeLine
        : ScreenOffAction.closeOverlay;
  }

  static const double edgeLineWidth = 4.0;

  static const double edgeLineWindowWidth = 20.0;

  static const double edgeLineHeight = 64.0;

  static double edgeLineVisualHeight(int percent) =>
      edgeLineHeight * percent / 100;

  static const Color edgeLineGradientDeep = Color(0xD9464646);
  static const Color edgeLineGradientLight = Color(0xD9C8C8C8);

  static const String edgeLineEnabledPrefKey = 'overlay_edge_line_enabled';

  static const String edgeLineTapEnabledPrefKey =
      'overlay_edge_line_tap_enabled';

  static const String edgeLineMarginPrefKey = 'overlay_edge_line_margin_dp';

  static const int edgeLineMarginDefault = 0;

  static const List<int> edgeLineMarginChoices = [0, 4, 8];

  static int parseEdgeLineMargin(int? raw) =>
      raw != null && edgeLineMarginChoices.contains(raw)
      ? raw
      : edgeLineMarginDefault;

  static EdgeInsets edgeLinePadding({
    required bool sideLeft,
    required int marginDp,
  }) => sideLeft
      ? EdgeInsets.only(left: marginDp.toDouble())
      : EdgeInsets.only(right: marginDp.toDouble());

  static const String overlaySideLeftPrefKey = 'overlay_side_left';

  static const String swipeDeletePrefKey = 'overlay_swipe_delete_enabled';

  static const Duration swipeDeleteUndoWindow = Duration(seconds: 3);

  static const String swipeDeleteConfirmPrefKey =
      'overlay_swipe_delete_confirm_enabled';

  static const Duration swipeDeleteConfirmWindow = Duration(seconds: 8);

  static const String swipeDeleteConfirmText = '确定要删除？再滑一次';

  static const String screenshotExpandCardPrefKey =
      'overlay_screenshot_expand_card';
}

extension VoiceMemoCapsuleStyleVisuals on VoiceMemoCapsuleStyle {
  bool get isBlue => this == VoiceMemoCapsuleStyle.blue;

  Color get backgroundColor => isBlue
      ? OverlayConstants.defaultCardColor
      : Colors.black.withValues(alpha: 0.72);

  Color? get borderColor =>
      isBlue ? OverlayConstants.voiceMemoBlueBorderColor : null;

  double get borderWidth =>
      isBlue ? OverlayConstants.voiceMemoBlueBorderWidth : 0;

  Color get stopCircleColor =>
      Colors.white.withValues(alpha: isBlue ? 0.22 : 0.18);

  Color get dividerColor =>
      Colors.white.withValues(alpha: isBlue ? 0.32 : 0.25);
}
