import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shengwuji_app/settings/volume_key_settings_page.dart';
import 'package:shengwuji_app/theme/app_theme.dart';
import 'package:shengwuji_app/utils/volume_gesture_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 「调音量方式」三态选择器（widget 测试）
///
/// 背景（2026-11-14 用户要求）：服务会自检 + 确认失败自动切「放行式调音量」
/// （交给系统原生），但自检在极端情况下可能误判，需要给用户一个手动出口。
/// 本测试锁定：
/// - 默认「自动」，三个选项与对应说明文案都在
/// - 选「系统原生」落盘 native，并撤掉「被拦截」引导卡（原生路径一击即恢复）
/// - 选「本服务代调」落盘 synth
/// - 切回「自动」清掉上次自动判定的放行态、撤掉「被拦截」引导卡，并通知服务
///   立即复检（否则「自动」会沿用旧结果、卡片还挂着，用户感受不到切换）
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final List<String> invokedMethods = [];

  setUp(() {
    invokedMethods.clear();
    // 无障碍服务状态检测通道返回 true，让手势区与「调音量」区渲染
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.shengwuji.app/app'),
          (call) async {
            invokedMethods.add(call.method);
            if (call.method == 'isAccessibilityServiceEnabled') return true;
            return true;
          },
        );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.shengwuji.app/app'),
          null,
        );
  });

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppThemes.neumorphism.toThemeData(),
        home: const VolumeKeySettingsPage(),
      ),
    );
    // 等 SharedPreferences 异步读取（_load* 系列）完成后 settle
    await tester.pumpAndSettle();
  }

  /// 三态选择器在页面靠下，需滚动到可见（ListView 懒构建）
  Future<void> scrollToSelector(WidgetTester tester) async {
    await tester.scrollUntilVisible(find.text('调音量方式'), 200);
    await tester.pumpAndSettle();
  }

  testWidgets('默认自动：三个选项齐全，说明文案为自动档', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpPage(tester);
    await scrollToSelector(tester);

    expect(find.text('自动（推荐）'), findsOneWidget);
    expect(find.text('系统原生'), findsOneWidget);
    expect(find.text('本服务代调'), findsOneWidget);
    expect(
      find.textContaining('检测到系统在拦截时自动改用'),
      findsOneWidget,
      reason: '默认档应说明「自动」的含义',
    );
    expect(
      find.textContaining('当前实际：代调（自动判定本机未被拦截）'),
      findsOneWidget,
      reason: '自动档 + 无放行标记 = 实际走代调（2026-11-15 用户要求可见）',
    );
  });

  testWidgets('自动档：原生探测置放行后，resume 能读到「当前实际：放行」', (tester) async {
    SharedPreferences.setMockInitialValues({
      VolumeAdjustMode.prefKey: VolumeAdjustMode.auto,
    });
    await pumpPage(tester);
    await scrollToSelector(tester);
    expect(find.textContaining('当前实际：代调'), findsOneWidget);

    // 模拟服务自检/失败探测写入放行标记，然后用户从系统设置回到本页
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kVolumePassthroughKey, true);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(
      find.textContaining('当前实际：放行（自动检测到本机拦截代调'),
      findsOneWidget,
      reason: 'resume 必须重读放行标记，否则用户永远只看到「自动」二字',
    );
  });

  testWidgets('选系统原生：落盘 native 并撤掉拦截引导卡', (tester) async {
    // 引导卡只在强制代调档展示（见 banner 测试），先从 synth 起步
    SharedPreferences.setMockInitialValues({
      kVolumeAdjustBlockedKey: true,
      VolumeAdjustMode.prefKey: VolumeAdjustMode.synth,
    });
    await pumpPage(tester);
    // 标记为真 + 出厂迁移默认有手势绑定 + 强制代调 → 引导卡显示
    expect(find.text('音量键调音量被系统拦截'), findsOneWidget);

    await scrollToSelector(tester);
    await tester.tap(find.text('系统原生'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString(VolumeAdjustMode.prefKey),
      VolumeAdjustMode.native,
      reason: 'Kotlin 每次按键实时读这个 key',
    );
    expect(
      prefs.getBool(kVolumeAdjustBlockedKey),
      isFalse,
      reason: '原生路径一击即恢复，引导卡不该继续误导',
    );
    expect(find.textContaining('单击一定有效'), findsOneWidget);
    expect(
      find.textContaining('当前实际：放行（系统原生处理'),
      findsOneWidget,
      reason: '档位本身就决定实际路径，不受自动探测标记影响',
    );
  });

  testWidgets('选本服务代调：落盘 synth，说明被拦机型单击会没反应', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpPage(tester);
    await scrollToSelector(tester);

    await tester.tap(find.text('本服务代调'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(VolumeAdjustMode.prefKey), VolumeAdjustMode.synth);
    expect(find.textContaining('单击音量键会没有反应'), findsOneWidget);
    expect(find.textContaining('当前实际：代调（本服务模拟，不碰系统音量条）'), findsOneWidget);
  });

  testWidgets('切回自动：清放行态与拦截引导卡，并请求服务立即复检', (tester) async {
    SharedPreferences.setMockInitialValues({
      VolumeAdjustMode.prefKey: VolumeAdjustMode.native,
      kVolumePassthroughKey: true,
      kVolumeAdjustBlockedKey: true,
    });
    await pumpPage(tester);
    await scrollToSelector(tester);

    await tester.tap(find.text('自动（推荐）'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(VolumeAdjustMode.prefKey), VolumeAdjustMode.auto);
    expect(
      prefs.getBool(kVolumePassthroughKey),
      isNull,
      reason: '不清理的话「自动」会继续沿用上次自动判定的放行态',
    );
    expect(
      prefs.getBool(kVolumeAdjustBlockedKey),
      isFalse,
      reason: '自动档会重新自检/探测，误报过的引导卡不能继续挂着（2026-11-15 小米 15）',
    );
    expect(
      invokedMethods,
      contains('reprobeVolumeAdjust'),
      reason: '切回自动应让服务立即复检，而不是等下次连接',
    );
  });
}
