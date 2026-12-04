import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DebugLogCapture {
  static const _channel = MethodChannel('com.shengwuji.app/app');
  static const _prefKey = 'debug_log_capture';

  @visibleForTesting
  static bool platformIsAndroidForTest = Platform.isAndroid;

  static bool get _isAndroid => platformIsAndroidForTest;

  static Future<bool> isEnabled() async {
    if (!_isAndroid) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_prefKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> setEnabled(bool enable) async {
    if (!_isAndroid) return false;
    final prefs = await SharedPreferences.getInstance();
    final prev = prefs.getBool(_prefKey) ?? false;
    if (prev == enable) return true;
    await prefs.setBool(_prefKey, enable);
    try {
      final ok = await _channel.invokeMethod<bool>('setDebugLogCapture', {
        'enable': enable,
      });
      if (ok != true) throw PlatformException(code: 'failed');
      return true;
    } catch (_) {
      await prefs.setBool(_prefKey, prev);
      return false;
    }
  }
}
