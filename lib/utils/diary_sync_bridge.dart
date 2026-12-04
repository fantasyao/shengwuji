import 'package:shared_preferences/shared_preferences.dart';

class DiarySyncBridge {
  DiarySyncBridge._();

  static const String counterKey = 'diary_change_counter';

  static Future<void> bump() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final current = prefs.getInt(counterKey) ?? 0;
      await prefs.setInt(counterKey, current + 1);
    } catch (e) {
      print('⚠️ [DiarySyncBridge] bump 失败（不影响写库结果）: $e');
    }
  }

  static int current(SharedPreferences prefs) => prefs.getInt(counterKey) ?? 0;
}
