import '../app_logger.dart';
import 'package:flutter/services.dart';

class RecentsVisibility {
  static const _channel = MethodChannel('com.shengwuji.app/app');

  static Future<bool> setExcludeFromRecents(bool enable) async {
    try {
      final r = await _channel.invokeMethod<bool>('setExcludeFromRecents', {
        'enable': enable,
      });
      return r ?? false;
    } on PlatformException catch (e) {
      log('❌ [RecentsVisibility] 设置失败: ${e.message}');
      return false;
    }
  }
}
