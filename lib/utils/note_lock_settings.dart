import 'package:shared_preferences/shared_preferences.dart';

class NoteLockSettings {
  NoteLockSettings._();

  static const String enabledKey = 'note_lock_enabled';

  static Future<bool> isEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      return prefs.getBool(enabledKey) ?? true;
    } catch (e) {
      print('⚠️ [NoteLockSettings] 读取开关失败（按开启兜底）: $e');
      return true;
    }
  }

  static Future<void> setEnabled(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      await prefs.setBool(enabledKey, enabled);
    } catch (e) {
      print('⚠️ [NoteLockSettings] 写开关失败（下次启动仍按旧值）: $e');
    }
  }
}
