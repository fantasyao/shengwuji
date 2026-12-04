import 'package:flutter/services.dart';

class NoteLockAuth {
  NoteLockAuth._();

  static Future<bool> requestFromApp() async {
    try {
      return await MethodChannel(
            'com.shengwuji.app/app',
          ).invokeMethod('requestUnlockAuth') ==
          true;
    } catch (e) {
      print('❌ [NoteLockAuth] 发起认证失败: $e');
      return false;
    }
  }

  static Future<bool> isDeviceSecure() async {
    try {
      return await MethodChannel(
            'com.shengwuji.app/app',
          ).invokeMethod('isDeviceSecure') ==
          true;
    } catch (e) {
      print('❌ [NoteLockAuth] 查询锁屏凭据失败: $e');
      return false;
    }
  }

  static Future<bool> openSecuritySettings() async {
    try {
      return await MethodChannel(
            'com.shengwuji.app/app',
          ).invokeMethod('openSecuritySettings') ==
          true;
    } catch (e) {
      print('❌ [NoteLockAuth] 拉起安全设置页失败: $e');
      return false;
    }
  }
}
