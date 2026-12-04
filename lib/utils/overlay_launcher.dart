import 'package:flutter/services.dart';

import '../app_logger.dart';

class OverlayLauncher {
  static const _channel = MethodChannel('com.shengwuji.app/app');

  static Future<bool> showOverlay() async {
    try {
      final r = await _channel.invokeMethod<bool>('showOverlay');
      return r ?? false;
    } on PlatformException catch (e) {
      log('❌ [OverlayLauncher] 启动悬浮窗失败: ${e.message}');
      return false;
    }
  }
}
