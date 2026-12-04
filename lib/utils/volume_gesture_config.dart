library;

import 'package:shared_preferences/shared_preferences.dart';

class VolumeGestureAction {
  VolumeGestureAction._();

  static const String none = 'none';

  static const String showOverlay = 'show_overlay';

  static const String overlayRecord = 'overlay_record';

  static const String quickRecord = 'quick_record';

  static const String quickTextNote = 'quick_text_note';

  static const String overlayNewNote = 'overlay_new_note';

  static const String pttRecord = 'ptt_record';

  static const String overlayClipboardNote = 'overlay_clipboard_note';

  static const List<String> all = [
    none,
    showOverlay,
    overlayRecord,
    quickRecord,
    quickTextNote,
    overlayNewNote,
    pttRecord,
    overlayClipboardNote,
  ];

  static bool isValid(String v) => all.contains(v);
}

class VolumeGestureSlot {
  VolumeGestureSlot._();

  static const String longPressUp = 'volume_gesture_long_press_up';

  static const String longPressDown = 'volume_gesture_long_press_down';

  static const String doubleClickUp = 'volume_gesture_double_click_up';

  static const String doubleClickDown = 'volume_gesture_double_click_down';

  static const List<String> all = [
    longPressUp,
    longPressDown,
    doubleClickUp,
    doubleClickDown,
  ];
}

class VolumeLongPressMs {
  VolumeLongPressMs._();

  static const String prefKey = 'volume_long_press_ms';

  static const List<int> choices = [200, 300, 400, 700];

  static const int minMs = 50;
  static const int maxMs = 2000;

  static const int defaultMs = 400;

  static int normalize(int? value) =>
      (value != null && value >= minMs && value <= maxMs) ? value : defaultMs;

  static bool isCustom(int value) => !choices.contains(value);
}

const kSingleClickStopRecordingKey = 'single_click_stop_recording';

const kVolumeAdjustBlockedKey = 'volume_adjust_blocked';

const kVolumePassthroughKey = 'volume_key_passthrough';

class VolumeAdjustMode {
  VolumeAdjustMode._();

  static const String prefKey = 'volume_key_adjust_mode';

  static const String auto = 'auto';
  static const String native = 'native';
  static const String synth = 'synth';

  static const List<String> all = [auto, native, synth];

  static String normalize(String? value) =>
      (value != null && all.contains(value)) ? value : auto;
}

const _legacyKeyVolumeKeyMode = 'volume_key_mode';
const _legacyKeyOverlayVolumeUpLongPress = 'overlay_volume_up_long_press';
const _legacyKeyOverlayVolumeUpAction = 'overlay_volume_up_action';
const _legacyKeyDoubleClickTextNote = 'double_click_text_note';

Map<String, String> migrateVolumeGestures({
  String? volumeKeyMode,
  bool? overlayVolumeUpLongPress,
  String? overlayVolumeUpAction,
  bool? doubleClickTextNote,
}) {
  final mode = volumeKeyMode ?? 'down';
  final overlayUpEnabled = overlayVolumeUpLongPress ?? false;
  final overlayAction = overlayVolumeUpAction ?? 'show';
  final doubleClickEnabled = doubleClickTextNote ?? true;

  final modeHasUp = mode == 'up' || mode == 'both';
  final modeHasDown = mode == 'down' || mode == 'both';

  final String longPressUp;
  if (overlayUpEnabled) {
    longPressUp = overlayAction == 'record'
        ? VolumeGestureAction.overlayRecord
        : VolumeGestureAction.showOverlay;
  } else if (modeHasUp) {
    longPressUp = VolumeGestureAction.quickRecord;
  } else {
    longPressUp = VolumeGestureAction.none;
  }

  final String longPressDown = modeHasDown
      ? VolumeGestureAction.quickRecord
      : VolumeGestureAction.none;

  final String doubleClickUp = modeHasUp && doubleClickEnabled
      ? VolumeGestureAction.quickTextNote
      : VolumeGestureAction.none;

  final String doubleClickDown = modeHasDown && doubleClickEnabled
      ? VolumeGestureAction.quickTextNote
      : VolumeGestureAction.none;

  return {
    VolumeGestureSlot.longPressUp: longPressUp,
    VolumeGestureSlot.longPressDown: longPressDown,
    VolumeGestureSlot.doubleClickUp: doubleClickUp,
    VolumeGestureSlot.doubleClickDown: doubleClickDown,
  };
}

Future<Map<String, String>> loadVolumeGestureActions(
  SharedPreferences prefs,
) async {
  final result = <String, String>{};
  var hasGap = false;

  for (final slot in VolumeGestureSlot.all) {
    final value = prefs.getString(slot);
    if (value != null && VolumeGestureAction.isValid(value)) {
      result[slot] = value;
    } else {
      hasGap = true;
    }
  }

  if (hasGap) {
    final migrated = migrateVolumeGestures(
      volumeKeyMode: prefs.getString(_legacyKeyVolumeKeyMode),
      overlayVolumeUpLongPress: prefs.getBool(
        _legacyKeyOverlayVolumeUpLongPress,
      ),
      overlayVolumeUpAction: prefs.getString(_legacyKeyOverlayVolumeUpAction),
      doubleClickTextNote: prefs.getBool(_legacyKeyDoubleClickTextNote),
    );
    for (final slot in VolumeGestureSlot.all) {
      result[slot] ??= migrated[slot]!;
    }
  }

  return result;
}
