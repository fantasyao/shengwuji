import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AlarmRingtone {
  AlarmRingtone._();

  static const _prefsKey = 'alarm_ringtone_uri';
  static const _channel = MethodChannel('com.shengwuji.app/app');
  static const _builtinScheme = 'builtin:';

  static const kBuiltinTones = [
    (key: 'classic', name: '经典滴滴'),
    (key: 'chime', name: '清脆风铃'),
    (key: 'rise', name: '渐强晨光'),
    (key: 'pulse', name: '轻快节拍'),
  ];

  static Future<String> selectedSource() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefsKey) ?? '';
  }

  static Future<void> setSelectedSource(String source) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, source);
    print('🎵 [AlarmRingtone] 铃声已切换: $source');
  }

  static String displayName(String source) {
    if (source.isEmpty) return '跟随系统默认';
    if (source.startsWith(_builtinScheme)) {
      final key = source.substring(_builtinScheme.length);
      for (final tone in kBuiltinTones) {
        if (tone.key == key) return tone.name;
      }
      return '内置铃声';
    }
    return '自定义铃声';
  }

  static Future<String?> openSystemPicker() async {
    try {
      return await _channel.invokeMethod<String>('openAlarmRingtonePicker');
    } catch (e) {
      print('⚠️ [AlarmRingtone] 拉起系统铃声选择器失败: $e');
      return null;
    }
  }

  static Future<void> preview(String source) async {
    try {
      await _channel.invokeMethod('previewAlarmTone', {'source': source});
    } catch (e) {
      print('⚠️ [AlarmRingtone] 试听失败: $e');
    }
  }

  static Future<String?> customTitle(String source) async {
    try {
      return await _channel.invokeMethod<String>('getRingtoneTitle', {
        'uri': source,
      });
    } catch (e) {
      print('⚠️ [AlarmRingtone] 取铃声标题失败: $e');
      return null;
    }
  }

  static Future<void> stopPreview() async {
    try {
      await _channel.invokeMethod('stopAlarmTonePreview');
    } catch (e) {}
  }
}
