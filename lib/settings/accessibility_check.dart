import 'dart:developer' as dev;

import 'package:flutter/services.dart';

const MethodChannel _platform = MethodChannel('com.shengwuji.app/app');

Future<bool?> checkAccessibilityServiceEnabled() async {
  try {
    final enabled =
        await _platform.invokeMethod<bool>('isAccessibilityServiceEnabled') ??
        false;
    return enabled;
  } catch (e) {
    dev.log('检查无障碍服务状态失败: $e');
    return null;
  }
}

Future<void> openAccessibilitySettings() async {
  try {
    await _platform.invokeMethod<bool>('openAccessibilitySettings');
  } catch (e) {
    dev.log('打开无障碍设置失败: $e');
  }
}

Future<void> openAppDetailsSettings() async {
  try {
    await _platform.invokeMethod<bool>('openAppDetailsSettings');
  } catch (e) {
    dev.log('打开应用详情设置失败: $e');
  }
}
