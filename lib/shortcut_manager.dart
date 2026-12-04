import 'package:flutter/material.dart';
import 'package:quick_actions/quick_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ShortcutManager {
  static final ShortcutManager _instance = ShortcutManager._internal();
  factory ShortcutManager() => _instance;
  ShortcutManager._internal();

  static const String _shortcutLaunchKey = 'shortcut_launch_record';
  static const String _shortcutTypeRecord = 'action_quick_record';

  final QuickActions _quickActions = const QuickActions();

  Future<void> initialize(VoidCallback onQuickRecord) async {
    _quickActions.initialize((shortcutType) {
      if (shortcutType == _shortcutTypeRecord) {
        _markShortcutLaunch();
        onQuickRecord();
      }
    });
  }

  Future<void> _markShortcutLaunch() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_shortcutLaunchKey, true);
  }

  Future<bool> checkAndClearShortcutLaunch() async {
    final prefs = await SharedPreferences.getInstance();
    final launched = prefs.getBool(_shortcutLaunchKey) ?? false;
    if (launched) {
      await prefs.remove(_shortcutLaunchKey);
    }
    return launched;
  }
}
