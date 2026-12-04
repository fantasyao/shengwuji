import 'package:shared_preferences/shared_preferences.dart';

const String kLockedMaskText = '＊＊＊＊＊＊';

class NoteUnlockSession {
  NoteUnlockSession._();

  static const String key = 'notes_unlock_until_ms';

  static const Duration sessionDuration = Duration(minutes: 5);

  static Future<bool> isUnlocked() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final until = prefs.getInt(key) ?? 0;
      return until > DateTime.now().millisecondsSinceEpoch;
    } catch (e) {
      print('⚠️ [NoteUnlockSession] 读会话失败（按未解锁兜底）: $e');
      return false;
    }
  }

  static Future<void> extend() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      await prefs.setInt(
        key,
        DateTime.now().millisecondsSinceEpoch + sessionDuration.inMilliseconds,
      );
    } catch (e) {
      print('⚠️ [NoteUnlockSession] 写会话失败（下次认证重新生效）: $e');
    }
  }

  static Future<void> revoke() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      await prefs.setInt(key, 0);
    } catch (e) {
      print('⚠️ [NoteUnlockSession] 重锁失败: $e');
    }
  }
}
