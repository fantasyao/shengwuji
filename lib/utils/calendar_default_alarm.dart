import 'package:shared_preferences/shared_preferences.dart';

class CalendarDefaultAlarm {
  CalendarDefaultAlarm._();

  static const _prefsKey = 'calendar_default_alarm_on';

  static Future<bool> defaultEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      return prefs.getBool(_prefsKey) ?? true;
    } catch (e) {
      print('⚠️ [CalendarDefaultAlarm] 读默认响铃设置失败，兜底开: $e');
      return true;
    }
  }

  static Future<void> setDefaultEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefsKey, enabled);
    print('🔔 [CalendarDefaultAlarm] 新建提醒默认响铃=$enabled');
  }
}
