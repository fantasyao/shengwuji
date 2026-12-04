import 'package:flutter/services.dart';
import '../app_logger.dart';

class LicenseService {
  static const _channel = MethodChannel('com.shengwuji.app/app');

  static const kSupportEmail = 'fantasyao@foxmail.com';

  static Future<String?> getAndroidId() async {
    try {
      return await _channel.invokeMethod<String>('getAndroidId');
    } on PlatformException catch (e) {
      log('✗ 获取安卓 ID 失败：${e.code} ${e.message}');
      return null;
    }
  }

  static Future<bool> verifyLicense(String code) async {
    try {
      final ok = await _channel.invokeMethod<bool>('verifyLicense', {
        'code': code,
      });
      return ok ?? false;
    } on PlatformException catch (e) {
      log('✗ 授权码校验 channel 异常：${e.code} ${e.message}');
      return false;
    }
  }
}

String normalizeLicenseCode(String raw) =>
    raw.toUpperCase().replaceAll(RegExp(r'[-\s]'), '');

bool looksLikeLicenseCode(String raw) {
  final normalized = normalizeLicenseCode(raw);
  if (normalized.length != 16) return false;
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  for (final c in normalized.runes) {
    if (!alphabet.contains(String.fromCharCode(c))) return false;
  }
  return true;
}
