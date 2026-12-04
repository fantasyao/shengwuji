import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shengwuji_app/overlay/accessibility_overlay.dart';

/// 系统分享文本静默落库的通道契约（2026-11-09）：
///
/// 用户需求：其他 App 分享文本到声物记不再打开主 App 界面，经无障碍服务的
/// 临时隐藏窗（复用音量键剪贴板笔记机制）直接落库一条随笔。
///
/// 1. 下发方法名必须是 `saveSharedNote`、携带 {text, ephemeral}——Kotlin
///    notifyDartSaveSharedNote 同名同负载，漂移会让分享静默丢失（临时窗 10s
///    超时才收，文本不落库）；
/// 2. 缺字段/null 负载按空文本 + 非临时窗兜底（Dart 侧空文本只回执不落库，
///    不会把 '' 写成一条空随笔）；
/// 3. 回执方法名必须是 `sharedNoteDone`——Kotlin 通道 handler 同名，漂移会让
///    临时隐藏窗挂满 10s 超时才收。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.shengwuji.app/accessibility_overlay');
  final invoked = <MethodCall>[];

  setUp(() {
    invoked.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          invoked.add(call);
          return true;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<void> deliver(String method, Object? args) async {
    final data = const StandardMethodCodec().encodeMethodCall(
      MethodCall(method, args),
    );
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(channel.name, data, (_) {});
  }

  void registerSharedNoteHandler(List<(String, bool)> seen) {
    AccessibilityOverlay.setupNativeChannel(
      onExpand: () {},
      onReset: () {},
      onStartVoiceMemo: (_, _) {},
      onStopVoiceMemo: () {},
      onSaveSharedNote: (text, ephemeral) => seen.add((text, ephemeral)),
    );
  }

  test('saveSharedNote：{text, ephemeral} 负载原样进回调', () async {
    final seen = <(String, bool)>[];
    registerSharedNoteHandler(seen);
    await deliver('saveSharedNote', {
      'text': '分享来的一段文字 https://example.com',
      'ephemeral': true,
    });
    expect(seen, hasLength(1));
    expect(seen.single.$1, '分享来的一段文字 https://example.com');
    expect(seen.single.$2, isTrue);
  });

  test('saveSharedNote：ephemeral=false（浮窗已在屏复用）原样进回调', () async {
    final seen = <(String, bool)>[];
    registerSharedNoteHandler(seen);
    await deliver('saveSharedNote', {'text': '第二条', 'ephemeral': false});
    expect(seen, [('第二条', false)]);
  });

  test(
    'saveSharedNote：null / 缺字段 / 非字符串 text → 空文本兜底，ephemeral 独立解析',
    () async {
      final seen = <(String, bool)>[];
      registerSharedNoteHandler(seen);
      await deliver('saveSharedNote', null);
      await deliver('saveSharedNote', <String, Object?>{});
      await deliver('saveSharedNote', {'text': 42, 'ephemeral': true});
      // text 兜空（Dart 侧空文本只回执不落库）；ephemeral 是独立字段，正常解析
      expect(seen, [('', false), ('', false), ('', true)]);
    },
  );

  test('sharedNoteDone：出站方法名与 Kotlin 通道 handler 一致', () async {
    await AccessibilityOverlay.sharedNoteDone();
    expect(invoked.single.method, 'sharedNoteDone');
  });
}
