import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shengwuji_app/settings/recording_input_settings_page.dart';
import 'package:shengwuji_app/theme/app_theme.dart';
import 'package:shengwuji_app/utils/recording_input.dart';

/// 「录音输入」设置页（2026-11-24 用户要求）
///
/// 锁定：
/// - 默认自动档 + 遮挡时展示「当前实际：耳机麦克风」
/// - 选手机麦落盘 builtin，并立即刷新「当前实际」
/// - 无距离传感器时明确提示自动档固定手机麦
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  var sensorPresent = true;
  var sensorCovered = true;

  setUp(() {
    sensorPresent = true;
    sensorCovered = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.shengwuji.app/app'),
          (call) async {
            if (call.method == 'getProximityState') {
              return {'hasSensor': sensorPresent, 'covered': sensorCovered};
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
        home: const RecordingInputSettingsPage(),
      ),
    );
    await tester.pumpAndSettle(); // 等 prefs + 传感器状态读取
  }

  testWidgets('默认自动档：遮挡时当前实际为耳机麦克风', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpPage(tester);

    expect(find.text('自动（推荐）'), findsOneWidget);
    expect(find.text('手机麦克风'), findsOneWidget);
    expect(find.text('耳机麦克风'), findsOneWidget);
    expect(find.textContaining('已遮挡'), findsOneWidget);
    expect(
      find.text('当前实际：耳机麦克风'),
      findsOneWidget,
      reason: '默认自动档 + 遮挡 → 耳机麦，页面要能一眼验证',
    );
    expect(find.textContaining('自动（推荐）：手机被遮挡'), findsOneWidget);
  });

  testWidgets('选手机麦克风：落盘 builtin 并立即刷新当前实际', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpPage(tester);

    await tester.tap(find.text('手机麦克风'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString(RecordingInputMode.prefKey),
      RecordingInputMode.builtin.name,
      reason: '各录音入口开麦前读这个 key',
    );
    expect(find.text('当前实际：手机麦克风'), findsOneWidget);
    expect(find.textContaining('有线耳机在部分机型上系统会强制'), findsOneWidget);
  });

  testWidgets('无距离传感器：提示自动档固定手机麦', (tester) async {
    sensorPresent = false;
    SharedPreferences.setMockInitialValues({});
    await pumpPage(tester);

    expect(find.textContaining('本机没有距离传感器：自动档固定使用手机麦克风'), findsOneWidget);
    expect(find.text('当前实际：手机麦克风'), findsOneWidget);
  });
}
