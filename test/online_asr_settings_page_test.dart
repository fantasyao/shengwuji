// 「在线识别」二级页回归（2026-11-04，2026-11-05 国内化扩充）：说明文案/
// 服务商下拉/获取 Key 引导（国内三家，Groq/OpenAI 已移除）/开关/三个输入框
// 渲染、默认值预填硅基流动、切服务商预填该家默认值、开关与输入防抖保存落 prefs。
// 安全存储平台通道在测试里用假应答（一律 null = 未配置 Key），否则 read 的
// Future 在 fake async 下不落地，页面初载会卡在读 Key、后续配置/用量都不渲染。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shengwuji_app/online_asr/online_asr_config.dart';
import 'package:shengwuji_app/settings/online_asr_settings_page.dart';
import 'package:shengwuji_app/theme/app_theme.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pumpPage(WidgetTester tester) async {
    // 安全存储没有平台实现时 read 的 Future 在 fake async 下不落地，
    // _loadConfig 会卡在读 Key 一步（后续用量也不显示）。给通道一个假应答，
    // 让页面加载链路完整跑通（所有 Key 读成 null = 未配置态）
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppThemes.defaultTheme.toThemeData(),
        home: const OnlineAsrSettingsPage(),
      ),
    );
    await tester.pump();
    await tester.pump();
    // _loadConfig 里配置与本月用量是两段 await，多给一帧让用量 setState 落到树上
    await tester.pump();
  }

  testWidgets('渲染说明卡 + 获取 Key 引导 + 开关 + 服务商下拉 + 三个输入框', (tester) async {
    await pumpPage(tester);

    expect(find.text('本地兜底，在线升级'), findsOneWidget);
    expect(find.text('如何获取 API Key'), findsOneWidget);
    // 国内三家服务商引导行（可点击拉起浏览器；Groq/OpenAI 已按用户要求移除）
    expect(find.text('硅基流动（默认 · 注册送免费额度 · 国内直连）'), findsOneWidget);
    expect(find.text('阿里云百炼（qwen3-asr-flash · 有免费额度）'), findsOneWidget);
    expect(find.text('火山引擎（豆包录音识别 · 语音控制台创建应用取 Key）'), findsOneWidget);
    expect(find.text('Groq（免费额度 · 速度快）'), findsNothing);
    expect(find.text('OpenAI（付费）'), findsNothing);
    expect(find.text('启用在线识别'), findsOneWidget);
    expect(find.byType(DropdownButton<OnlineAsrProvider>), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(3));
    expect(find.byType(Switch), findsOneWidget);
  });

  testWidgets('未配置时输入框预填硅基流动默认地址与模型', (tester) async {
    await pumpPage(tester);

    // 用 controller 内容断言（widgetWithText 在文本与 hint 同值时重复命中）
    final textFields = tester
        .widgetList<TextField>(find.byType(TextField))
        .toList();
    expect(
      textFields.any((f) => f.controller!.text == kDefaultOnlineAsrBaseUrl),
      isTrue,
    );
    expect(
      textFields.any((f) => f.controller!.text == kDefaultOnlineAsrModel),
      isTrue,
    );
  });

  testWidgets('切换服务商自动预填该家默认地址/模型并落 prefs', (tester) async {
    await pumpPage(tester);

    // 服务商下拉在开关卡下方，默认测试面（600×800）可能放不下：先滚到可见
    await tester.scrollUntilVisible(
      find.byType(DropdownButton<OnlineAsrProvider>),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<OnlineAsrProvider>));
    await tester.pumpAndSettle();
    // 下拉菜单是路由浮层，列表里和菜单里各有一份同名 Text，取菜单里那份（.last）
    await tester.tap(find.text('阿里云百炼（qwen3-asr-flash）').last);
    await tester.pumpAndSettle();

    // 用 controller 内容断言（widgetWithText 在此页面会重复命中同一
    // TextField 两份，原因见 flutter_test 的 ancestor finder 行为，不纠结）
    final textFields = tester
        .widgetList<TextField>(find.byType(TextField))
        .toList();
    expect(
      textFields.any(
        (f) => f.controller!.text == OnlineAsrProvider.aliyun.defaultBaseUrl,
      ),
      isTrue,
      reason: '地址已预填阿里默认值',
    );
    expect(
      textFields.any((f) => f.controller!.text == 'qwen3-asr-flash'),
      isTrue,
      reason: '模型已预填 qwen3-asr-flash',
    );
    // 600ms 防抖 Timer 在 FakeAsync 区：pump 推进假时钟触发
    await tester.pump(const Duration(milliseconds: 700));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kOnlineAsrProviderKey), 'aliyun');
    expect(prefs.getString(kOnlineAsrModelKey), 'qwen3-asr-flash');
  });

  testWidgets('切换腾讯云显示 APPID/SecretId/SecretKey 三件套输入框', (tester) async {
    await pumpPage(tester);

    await tester.scrollUntilVisible(
      find.byType(DropdownButton<OnlineAsrProvider>),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<OnlineAsrProvider>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('腾讯云（录音文件识别极速版）').last);
    await tester.pumpAndSettle();

    expect(find.text('APPID'), findsOneWidget);
    expect(find.text('SecretId'), findsOneWidget);
    expect(find.text('SecretKey（加密存储在本机，不上传）'), findsOneWidget);
    expect(find.text('识别引擎'), findsOneWidget);
    // 三件套 + 识别引擎 = 4 个输入框；API Key/接口地址已隐藏
    expect(find.byType(TextField), findsNWidgets(4));
    expect(find.text('API Key（加密存储在本机）'), findsNothing);
    expect(find.text('接口地址'), findsNothing);
  });

  testWidgets('打开开关写 prefs（防抖落盘后可读回）', (tester) async {
    await pumpPage(tester);

    await tester.tap(find.byType(Switch));
    // 600ms 防抖 Timer 在 FakeAsync 区：pump 推进假时钟触发
    await tester.pump(const Duration(milliseconds: 700));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(kOnlineAsrEnabledKey), isTrue);
  });

  testWidgets('输入 Key/地址/模型经防抖保存落到 prefs', (tester) async {
    await pumpPage(tester);

    await tester.enterText(
      find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == kDefaultOnlineAsrModel,
      ),
      'whisper-large-v3',
    );
    await tester.pump(const Duration(milliseconds: 700));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kOnlineAsrModelKey), 'whisper-large-v3');
  });

  testWidgets('本月用量卡默认显示无记录', (tester) async {
    await pumpPage(tester);

    await tester.scrollUntilVisible(
      find.text('本月用量'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('本月还没有在线识别记录'), findsOneWidget);
    expect(find.text('当前服务商：硅基流动（OpenAI 兼容格式，默认）'), findsOneWidget);
  });

  testWidgets('本月用量卡展示当前服务商累计次数与音频时长', (tester) async {
    final now = DateTime.now();
    final month = '${now.year}${now.month.toString().padLeft(2, '0')}';
    SharedPreferences.setMockInitialValues({
      'online_asr_usage_${month}_openai_count': 3,
      'online_asr_usage_${month}_openai_seconds': 125,
    });
    await pumpPage(tester);

    await tester.scrollUntilVisible(
      find.text('本月用量'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('已识别 3 次 · 音频累计 2 分 5 秒'), findsOneWidget);
  });
}
