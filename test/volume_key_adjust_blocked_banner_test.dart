import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shengwuji_app/settings/volume_key_settings_page.dart';
import 'package:shengwuji_app/theme/app_theme.dart';
import 'package:shengwuji_app/utils/volume_gesture_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 「音量键调音量被系统拦截」引导卡的显示条件与跳转（widget 测试）
///
/// 背景（2026-11-13 vivo X200 Pro 用户反馈）：音量键上绑了任何手势后，无障碍
/// 服务必须消费全部按键事件，调音量靠服务代调；厂商管控（不在 Android 权限
/// 体系内，无法弹窗申请/查询状态）把代调请求静默吞掉时，单击音量键彻底没反应。
/// Kotlin 侧行为探测（连续 3 次整链调完两路均未变化）写 prefs 标记
/// （kVolumeAdjustBlockedKey），本页据此显示引导卡。
/// 本测试锁定：
/// - 无标记默认不显示（出厂/正常手机零打扰）
/// - 标记为真 + 「本服务代调」档 + 有手势绑定 → 引导卡显示，「前往系统设置」
///   按钮走 openAppDetailsSettings 通道（Kotlin 侧跳本 App 详情设置页）
/// - 标记为真但全部手势已解绑 → 不显示（解绑后按键走系统原生路径，无从被拦）
/// - 标记为真但调音量方式不是「本服务代调」→ 不显示（2026-11-15 小米 15 误报：
///   自动档会自动切放行、原生档本来交给系统，卡片既无用又会因采样盲区误报）
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final List<String> invokedMethods = [];

  setUp(() {
    invokedMethods.clear();
    // 无障碍服务状态检测通道：返回 true 让手势槽位区渲染；openAppDetailsSettings
    // 记录调用以断言跳转出口
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.shengwuji.app/app'),
          (call) async {
            if (call.method == 'isAccessibilityServiceEnabled') return true;
            if (call.method == 'openAppDetailsSettings') {
              invokedMethods.add(call.method);
              return true;
            }
            return null;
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

  testWidgets('默认无标记：不显示引导卡', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpPage(tester);

    expect(find.text('音量键调音量被系统拦截'), findsNothing);
  });

  testWidgets('标记为真 + 本服务代调 + 有手势绑定：显示引导卡，按钮跳 App 详情设置页', (tester) async {
    // 出厂迁移默认下 longPressDown=quick_record、doubleClickDown=quick_text_note，
    // 满足「仍有手势绑定」条件；卡片只在强制代调档参与展示
    SharedPreferences.setMockInitialValues({
      kVolumeAdjustBlockedKey: true,
      VolumeAdjustMode.prefKey: VolumeAdjustMode.synth,
    });
    await pumpPage(tester);

    expect(find.text('音量键调音量被系统拦截'), findsOneWidget);
    expect(find.textContaining('静默拦截'), findsWidgets, reason: '正文说明后果与解法');
    expect(
      find.textContaining('媒体音量控制'),
      findsWidgets,
      reason: '正文给出可操作的权限开关名称',
    );

    await tester.tap(find.text('前往系统设置'));
    await tester.pumpAndSettle();
    expect(
      invokedMethods,
      contains('openAppDetailsSettings'),
      reason: '跳转出口是本 App 详情设置页（无直达厂商权限页的可编程入口）',
    );
  });

  testWidgets('标记为真但全部手势已解绑：不显示引导卡', (tester) async {
    SharedPreferences.setMockInitialValues({
      kVolumeAdjustBlockedKey: true,
      VolumeAdjustMode.prefKey: VolumeAdjustMode.synth,
      VolumeGestureSlot.longPressUp: VolumeGestureAction.none,
      VolumeGestureSlot.longPressDown: VolumeGestureAction.none,
      VolumeGestureSlot.doubleClickUp: VolumeGestureAction.none,
      VolumeGestureSlot.doubleClickDown: VolumeGestureAction.none,
    });
    await pumpPage(tester);

    expect(
      find.text('音量键调音量被系统拦截'),
      findsNothing,
      reason: '全解绑后按键走系统原生路径，不再有「被拦」一说',
    );
    expect(find.text('前往系统设置'), findsNothing);
  });

  testWidgets('标记为真但调音量方式为自动/系统原生：不显示引导卡', (tester) async {
    for (final mode in [VolumeAdjustMode.auto, VolumeAdjustMode.native]) {
      // 先把上一轮页面卸载，确保 State.initState 重新读盘（同类型 widget 会复用 State）
      await tester.pumpWidget(const SizedBox());
      SharedPreferences.setMockInitialValues({
        kVolumeAdjustBlockedKey: true,
        VolumeAdjustMode.prefKey: mode,
      });
      await pumpPage(tester);

      expect(
        find.text('音量键调音量被系统拦截'),
        findsNothing,
        reason:
            '$mode 档下卡片帮不上忙（自动会切放行、原生本就交给系统），'
            '还会因服务只能采样媒体/铃声而误报',
      );
    }
  });
}
