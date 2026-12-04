import 'package:shared_preferences/shared_preferences.dart';

class ShareImageSettings {
  ShareImageSettings._();

  static const String nicknameKey = 'share_image_nickname';
  static const String templateKey = 'share_image_template';

  static Future<String> nickname() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      return prefs.getString(nicknameKey) ?? '';
    } catch (e) {
      print('⚠️ [ShareImageSettings] 读取昵称失败（按空串兜底）: $e');
      return '';
    }
  }

  static Future<void> setNickname(String value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      await prefs.setString(nicknameKey, value);
    } catch (e) {
      print('⚠️ [ShareImageSettings] 写昵称失败（下次打开仍按旧值）: $e');
    }
  }

  static Future<String> templateId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      return prefs.getString(templateKey) ?? '';
    } catch (e) {
      print('⚠️ [ShareImageSettings] 读取默认模板失败（按空串兜底）: $e');
      return '';
    }
  }

  static Future<void> setTemplateId(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      await prefs.setString(templateKey, id);
    } catch (e) {
      print('⚠️ [ShareImageSettings] 写默认模板失败: $e');
    }
  }
}
