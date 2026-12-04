import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shengwuji_app/utils/debug_log_capture.dart';

/// 调试模式 logcat 抓取开关回归：prefs 是开关真值源（原生侧
/// ShengwujiApplication.resumeIfEnabled 冷启按它重放续抓），setEnabled 先
/// 落盘再经通道执行；通道失败回滚 prefs——残留「开启」会让下次冷启误续抓。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.shengwuji.app/app');

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    // 宿主测试跑在 Windows 上，Platform.isAndroid 恒 false，置 true 走正常分支
    DebugLogCapture.platformIsAndroidForTest = true;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    DebugLogCapture.platformIsAndroidForTest = Platform.isAndroid;
  });

  test('isEnabled：prefs 无值默认关闭', () async {
    expect(await DebugLogCapture.isEnabled(), isFalse);
  });

  test('setEnabled(true)：先落盘 prefs，再经通道转发 enable=true', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return true;
        });

    expect(await DebugLogCapture.setEnabled(true), isTrue);
    expect(await DebugLogCapture.isEnabled(), isTrue);
    expect(calls, hasLength(1));
    expect(calls.single.method, 'setDebugLogCapture');
    expect(calls.single.arguments, {'enable': true});
  });

  test('setEnabled(false)：关闭也走通道，prefs 同步落 false', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return true;
        });
    await DebugLogCapture.setEnabled(true);
    calls.clear();

    expect(await DebugLogCapture.setEnabled(false), isTrue);
    expect(await DebugLogCapture.isEnabled(), isFalse);
    expect(calls.single.arguments, {'enable': false});
  });

  test('通道失败回滚 prefs：不残留「开启」导致下次冷启误续抓', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          throw PlatformException(code: 'failed');
        });

    expect(await DebugLogCapture.setEnabled(true), isFalse);
    expect(await DebugLogCapture.isEnabled(), isFalse, reason: 'prefs 已回滚为关闭');
  });

  test('重复设置同值短路：不再发通道调用', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return true;
        });
    await DebugLogCapture.setEnabled(true);
    expect(calls, hasLength(1));

    expect(await DebugLogCapture.setEnabled(true), isTrue);
    expect(calls, hasLength(1), reason: '同值重复设置直接短路');
  });

  test('非 Android 平台一律返回 false，不写 prefs 不发通道', () async {
    DebugLogCapture.platformIsAndroidForTest = false;
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return true;
        });

    expect(await DebugLogCapture.isEnabled(), isFalse);
    expect(await DebugLogCapture.setEnabled(true), isFalse);
    expect(calls, isEmpty);
    expect(await DebugLogCapture.isEnabled(), isFalse);
  });
}
