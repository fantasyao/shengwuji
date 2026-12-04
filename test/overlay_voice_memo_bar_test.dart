import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_platform_interface/record_platform_interface.dart';
import 'package:shengwuji_app/overlay/overlay_constants.dart';
import 'package:shengwuji_app/overlay/overlay_voice_memo.dart';
import 'package:shengwuji_app/overlay/widgets/overlay_voice_memo_bar.dart';
import 'package:shengwuji_app/overlay/widgets/voice_memo_capsule_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 语音速记录音胶囊：
/// 录音态已去掉闪烁红点，计时前 10 秒隐藏、到点淡入且只占固定槽宽；
/// 转写态三点跳动控制器随分支挂载/销毁，离开转写即释放，不空转驱动逐帧。
///
/// 事件语义：胶囊切换依赖父层重建（生产中 OverlayHome 监听 controller 后
/// setState；测试里用重新 pumpWidget 等价模拟）。查找全部限定在胶囊子树内
/// （MaterialApp 路由过渡自带 FadeTransition/Transform，不能按类型全局找）。
/// record 插件的测试假实现。
///
/// ⚠️ 真实插件在 widget test 环境里 `AudioRecorder.stop()` **永不完成**（非抛错，
/// 是挂起——实测 pump 多轮 done 仍为 false），会把停录链路卡死在
/// `await _recorder.stop()`。假实现的 stop 立即正常返回 null，链路才能走到
/// 收尾。其余方法仅占位（本测试只触发 stop 一条路径）
class _FakeRecordPlatform extends RecordPlatform {
  @override
  Future<void> create(String recorderId) async {}

  @override
  Future<void> start(
    String recorderId,
    RecordConfig config, {
    required String path,
  }) async {}

  @override
  Future<Stream<Uint8List>> startStream(
    String recorderId,
    RecordConfig config,
  ) async => const Stream.empty();

  @override
  Future<String?> stop(String recorderId) async => null;

  @override
  Future<void> pause(String recorderId) async {}

  @override
  Future<void> resume(String recorderId) async {}

  @override
  Future<bool> isRecording(String recorderId) async => false;

  @override
  Future<bool> isPaused(String recorderId) async => false;

  @override
  Future<bool> hasPermission(String recorderId, {bool request = true}) async =>
      true;

  @override
  Future<void> dispose(String recorderId) async {}

  @override
  Future<Amplitude> getAmplitude(String recorderId) async =>
      Amplitude(current: 0, max: 0);

  @override
  Future<bool> isEncoderSupported(String recorderId, AudioEncoder encoder) =>
      Future.value(true);

  @override
  Future<List<InputDevice>> listInputDevices(String recorderId) async =>
      const [];

  @override
  Future<void> cancel(String recorderId) async {}

  @override
  Stream<RecordState> onStateChanged(String recorderId) => const Stream.empty();
}

void main() {
  final bar = find.byType(OverlayVoiceMemoBar);

  Future<void> pumpBar(
    WidgetTester tester,
    OverlayVoiceMemoController c, {
    bool dockLeft = false,
    VoiceMemoCapsuleStyle capsuleStyle = VoiceMemoCapsuleStyle.black,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OverlayVoiceMemoBar(
            controller: c,
            dockLeft: dockLeft,
            capsuleStyle: capsuleStyle,
          ),
        ),
      ),
    );
  }

  testWidgets('录音态：红点已移除，计时前 10 秒隐藏', (tester) async {
    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.recording);
    await pumpBar(tester, c);
    await tester.pump();

    expect(
      find.descendant(of: bar, matching: find.text('转写中')),
      findsNothing,
      reason: '录音态不渲染转写胶囊',
    );
    expect(
      find.descendant(
        of: bar,
        matching: find.ancestor(
          of: find.text('0:00'),
          matching: find.byType(FadeTransition),
        ),
      ),
      findsOneWidget,
      reason: '胶囊内唯一淡入动画属于计时，红点闪烁动画已删除',
    );
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.descendant(of: bar, matching: find.byType(AnimatedOpacity)),
          )
          .opacity,
      0,
      reason: '开录 10 秒内计时不可见',
    );
    final clockSlot = tester
        .widgetList<AnimatedContainer>(
          find.ancestor(
            of: find.text('0:00'),
            matching: find.byType(AnimatedContainer),
          ),
        )
        .first;
    expect(clockSlot.constraints?.maxWidth, 0, reason: '计时槽为零宽，声纹占满内容区');
    await tester.pump(const Duration(milliseconds: 150));
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.descendant(of: bar, matching: find.byType(AnimatedOpacity)),
          )
          .opacity,
      0,
      reason: '10 秒前不会因重建提前显形',
    );
  });

  testWidgets('10 秒后计时淡入：13 号字、70% 透明度、槽宽让位', (tester) async {
    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.recording)
      ..setElapsedForTest(10);
    await pumpBar(tester, c);
    await tester.pump();

    final clock = find.descendant(of: bar, matching: find.text('0:10'));
    expect(clock, findsOneWidget);
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.descendant(of: bar, matching: find.byType(AnimatedOpacity)),
          )
          .opacity,
      1,
      reason: '到 10 秒后计时开始淡入',
    );
    final style = tester.widget<Text>(clock).style!;
    expect(style.fontSize, 13, reason: '计时字号降到 13');
    expect(style.color!.a, closeTo(0.7, 0.01), reason: '计时白色 70%');
    final clockSlot = tester
        .widgetList<AnimatedContainer>(
          find.ancestor(of: clock, matching: find.byType(AnimatedContainer)),
        )
        .first;
    expect(
      clockSlot.constraints?.maxWidth,
      OverlayConstants.voiceMemoTimerSlotWidth,
      reason: '计时出现后占用固定槽宽，声纹只收掉最旧柱',
    );

    // 冲完 600ms 淡入/让位动画，确认无溢出或异常
    await tester.pump(const Duration(milliseconds: 700));
    expect(tester.takeException(), isNull);
  });

  testWidgets('9.9 秒仍不显示计时（阈值边界）', (tester) async {
    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.recording)
      ..setElapsedForTest(9.9);
    await pumpBar(tester, c);
    await tester.pump();

    expect(
      tester
          .widget<AnimatedOpacity>(
            find.descendant(of: bar, matching: find.byType(AnimatedOpacity)),
          )
          .opacity,
      0,
      reason: '未到 10 秒保持隐藏',
    );
  });

  testWidgets('录音→转写：胶囊切换，计时随分支卸载、三点跳动接管', (tester) async {
    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.recording)
      ..setElapsedForTest(12);
    await pumpBar(tester, c);
    await tester.pump();
    expect(
      find.descendant(of: bar, matching: find.byType(AnimatedOpacity)),
      findsOneWidget,
    );

    c.setStateForTest(OverlayVoiceMemoState.transcribing);
    await pumpBar(tester, c); // 父层重建 → 分支切换
    await tester.pump();

    expect(
      find.descendant(of: bar, matching: find.text('转写中')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: bar, matching: find.byType(AnimatedOpacity)),
      findsNothing,
      reason: '录音胶囊卸载，计时一起消失',
    );

    // 三点跳动：三个 Transform 的 y 偏移随帧变化（波浪相位推进）
    List<double> dotOffsets() => tester
        .widgetList<Transform>(
          find.descendant(of: bar, matching: find.byType(Transform)),
        )
        .map((t) => t.transform.getTranslation().y)
        .toList();
    expect(dotOffsets().length, 3, reason: '三个跳动点');
    final y1 = dotOffsets();
    await tester.pump(const Duration(milliseconds: 150));
    final y2 = dotOffsets();
    expect(y2, isNot(y1), reason: '转写态三点跳动动画持续运行');
  });

  testWidgets('转写→录音：三点动画随分支销毁，计时重新从隐藏开始', (tester) async {
    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.transcribing);
    await pumpBar(tester, c);
    await tester.pump();
    expect(
      find.descendant(of: bar, matching: find.text('转写中')),
      findsOneWidget,
    );

    c.setStateForTest(OverlayVoiceMemoState.recording);
    await pumpBar(tester, c);
    await tester.pump();

    expect(find.descendant(of: bar, matching: find.text('转写中')), findsNothing);
    expect(
      find.descendant(of: bar, matching: find.byType(Transform)),
      findsNothing,
      reason: '转写胶囊卸载，三点跳动控制器随分支销毁',
    );
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.descendant(of: bar, matching: find.byType(AnimatedOpacity)),
          )
          .opacity,
      0,
      reason: '新一次录音计时重新从隐藏开始',
    );
  });

  testWidgets('录音态：停止按钮钉在胶囊贴屏端，命中区 44×44', (tester) async {
    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.recording);
    await pumpBar(tester, c);
    await tester.pump();

    final icon = find.descendant(of: bar, matching: find.byIcon(Icons.stop));
    expect(icon, findsOneWidget, reason: '录音态渲染停止按钮');
    // 命中区 = 图标外层的 GestureDetector（bar 子树内唯一一个）
    final hit = tester.getRect(
      find.ancestor(of: icon, matching: find.byType(GestureDetector)).first,
    );
    expect(
      hit.width,
      OverlayConstants.voiceMemoStopZoneWidth,
      reason: '命中区宽度 = 停止钮区常量',
    );
    expect(
      hit.height,
      OverlayConstants.voiceMemoCapsuleHeight,
      reason: '命中区高度 = 胶囊全高（贴屏端整列）',
    );
    // 钉在贴屏端：命中区右缘与胶囊右缘重合（Stack 内 Positioned right:0）。
    // AnimatedContainer 的盒子含 12dp 右 margin，先扣掉才是胶囊本体的右缘
    final capsule = tester.getRect(
      find.descendant(of: bar, matching: find.byType(AnimatedContainer)).first,
    );
    expect(
      hit.right,
      closeTo(capsule.right - OverlayConstants.voiceMemoEdgeMargin, 0.5),
      reason: '停止钮右缘 = 胶囊右缘（屏幕端），不随胶囊变长移动',
    );
  });

  testWidgets('停靠左缘（dockLeft）：停止钮钉在胶囊左端（贴屏端镜像）', (tester) async {
    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.recording);
    await pumpBar(tester, c, dockLeft: true);
    await tester.pump();

    final icon = find.descendant(of: bar, matching: find.byIcon(Icons.stop));
    expect(icon, findsOneWidget, reason: '录音态渲染停止按钮');
    final hit = tester.getRect(
      find.ancestor(of: icon, matching: find.byType(GestureDetector)).first,
    );
    expect(
      hit.width,
      OverlayConstants.voiceMemoStopZoneWidth,
      reason: '命中区宽度 = 停止钮区常量',
    );
    // 钉在贴屏端（左缘）：命中区左缘 = 胶囊本体左缘（AnimatedContainer 含
    // 12dp 左 margin，先扣掉；镜像后 Positioned left:0）
    final capsule = tester.getRect(
      find.descendant(of: bar, matching: find.byType(AnimatedContainer)).first,
    );
    expect(
      hit.left,
      closeTo(capsule.left + OverlayConstants.voiceMemoEdgeMargin, 0.5),
      reason: '停止钮左缘 = 胶囊左缘（屏幕端），镜像后不随胶囊变长移动',
    );
    // 胶囊整体贴停靠侧：Align.centerLeft 使胶囊靠窗口左侧
    final barRect = tester.getRect(bar);
    expect(
      (capsule.left - OverlayConstants.voiceMemoEdgeMargin) - barRect.left,
      lessThan(1.0),
      reason: '胶囊（含距屏边距）贴窗口左缘',
    );
  });

  testWidgets('计时贴内容内边距（右停靠，不随胶囊变宽漂移）', (tester) async {
    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.recording)
      ..setElapsedForTest(12);
    await pumpBar(tester, c);
    await tester.pump();

    final clockSlot = find
        .ancestor(
          of: find.text('0:12'),
          matching: find.byType(AnimatedContainer),
        )
        .first;
    final slot = tester.getRect(clockSlot);
    final capsule = tester.getRect(
      find.descendant(of: bar, matching: find.byType(AnimatedContainer)).first,
    );
    expect(
      slot.left - capsule.left,
      closeTo(OverlayConstants.voiceMemoContentInset, 0.5),
      reason: '右停靠：计时槽左边距 = 内容内边距，胶囊变宽也不漂移',
    );
    expect(
      slot.width,
      OverlayConstants.voiceMemoTimerSlotWidth,
      reason: '计时槽固定宽，增宽的宽度留给声纹',
    );
  });

  testWidgets('计时镜像：左停靠时距胶囊右缘同样为内容边距', (tester) async {
    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.recording)
      ..setElapsedForTest(12);
    await pumpBar(tester, c, dockLeft: true);
    await tester.pump();

    final clockSlot = find
        .ancestor(
          of: find.text('0:12'),
          matching: find.byType(AnimatedContainer),
        )
        .first;
    final slot = tester.getRect(clockSlot);
    final capsule = tester.getRect(
      find.descendant(of: bar, matching: find.byType(AnimatedContainer)).first,
    );
    expect(
      capsule.right - slot.right,
      closeTo(OverlayConstants.voiceMemoContentInset, 0.5),
      reason: '左停靠镜像后计时仍距胶囊本体右缘一个内容内边距',
    );
  });

  testWidgets('转写态：无停止按钮（仅录音阶段展示）', (tester) async {
    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.transcribing);
    await pumpBar(tester, c);
    await tester.pump();

    expect(
      find.descendant(of: bar, matching: find.byIcon(Icons.stop)),
      findsNothing,
      reason: '转写开始后无法中断，胶囊上无停止钮',
    );
  });

  testWidgets('点击停止按钮 → heavy 震感 + controller.stop() 走完整停录链路', (tester) async {
    // 停录收尾链路的通道 mock：performHaptic（停止按钮震感，捕获断言用）+
    // voiceMemoStopped / voiceMemoFinished 回执 + restoreMedia（都走
    // accessibility_overlay 通道）。不 mock 会以 MissingPluginException 炸测试
    // （voiceMemoStopped 未 try-catch）。本版本 mock handler 直接返回解码后的
    // 响应对象：null = 成功空响应
    final hapticCalls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.shengwuji.app/accessibility_overlay'),
      (call) async {
        if (call.method == 'performHaptic') hapticCalls.add(call);
        return null;
      },
    );
    // 互斥桥（is_recording 置 false）：SharedPreferences 测试内存实现
    SharedPreferences.setMockInitialValues({});
    // record 插件换假实现（真实插件 stop() 在测试环境永不完成，见类注释）
    final prevRecordPlatform = RecordPlatform.instance;
    RecordPlatform.instance = _FakeRecordPlatform();
    addTearDown(() => RecordPlatform.instance = prevRecordPlatform);

    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.recording);
    await pumpBar(tester, c);
    await tester.pump();

    await tester.tap(
      find.descendant(of: bar, matching: find.byIcon(Icons.stop)),
    );
    // 不 pump 直接断言：stop 入口在首个 await 前同步置 transcribing；
    // 一旦 pump，假 record 平台会让整条链路瞬时跑完直达 idle
    expect(
      c.state,
      OverlayVoiceMemoState.transcribing,
      reason: '证明按钮点击已接入 controller.stop()',
    );
    expect(hapticCalls, hasLength(1), reason: '停止按钮发一次触觉反馈');
    expect(
      hapticCalls.single.arguments['type'],
      'tick',
      reason:
          '「开始嗡、停止清脆」定版（2026-09-17）：停止档 tick，与 Kotlin '
          'toggle 停录的 performHaptic("tick") 同档',
    );

    // 冲完整条异步收尾（recorder.stop 异常被吞 → 清互斥桥 → 回执 → 空录音
    // 丢弃路径 _finishTranscribe 回 idle）
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    expect(c.state, OverlayVoiceMemoState.idle, reason: '收尾完成回到 idle');

    // 冲掉 _finishTranscribe 排定的 worker idle 释放 Timer（120s），
    // 否则测试收尾报 pending timer
    await tester.pump(const Duration(minutes: 3));
  });

  test('shouldShowStopHint 纯函数：未达上限展示、达到 2 次上限后永不再展示', () {
    expect(
      OverlayVoiceMemoController.shouldShowStopHint(0),
      isTrue,
      reason: '首次速记展示提示',
    );
    expect(
      OverlayVoiceMemoController.shouldShowStopHint(1),
      isTrue,
      reason: '第二次速记仍展示',
    );
    expect(
      OverlayVoiceMemoController.shouldShowStopHint(
        OverlayConstants.voiceMemoStopHintMaxShows,
      ),
      isFalse,
      reason: '展示满 2 次后不再打扰',
    );
  });

  testWidgets('停止提示：showStopHint=true 渲染在录音胶囊正下方，贴屏端边缘对齐', (tester) async {
    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.recording)
      ..setShowStopHintForTest(true);
    await pumpBar(tester, c);
    await tester.pump();

    final hint = find.descendant(
      of: bar,
      matching: find.text('再次长按音量上键，停止并转写'),
    );
    expect(hint, findsOneWidget, reason: '前 2 次速记录音展示提示胶囊');
    // 胶囊盒（AnimatedContainer 的 rect 含 12dp 停靠侧 margin）与提示胶囊盒
    //（同样自带 12dp margin）都贴 Align 的停靠侧：右缘停靠时两盒右缘重合
    final capsuleRect = tester.getRect(
      find.descendant(of: bar, matching: find.byType(AnimatedContainer)).first,
    );
    final hintRect = tester.getRect(
      find.ancestor(of: hint, matching: find.byType(Container)).first,
    );
    expect(
      hintRect.top,
      greaterThanOrEqualTo(capsuleRect.bottom),
      reason: '提示在胶囊正下方（窗口下部条带），不遮挡计时/停止钮',
    );
    expect(
      hintRect.right,
      closeTo(capsuleRect.right, 0.5),
      reason: '贴屏端边缘与录音胶囊对齐，不随胶囊变长移动',
    );
  });

  testWidgets('停止提示：停靠左缘镜像——贴屏端（左）边缘与胶囊对齐', (tester) async {
    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.recording)
      ..setShowStopHintForTest(true);
    await pumpBar(tester, c, dockLeft: true);
    await tester.pump();

    final hint = find.descendant(
      of: bar,
      matching: find.text('再次长按音量上键，停止并转写'),
    );
    expect(hint, findsOneWidget);
    final capsuleRect = tester.getRect(
      find.descendant(of: bar, matching: find.byType(AnimatedContainer)).first,
    );
    final hintRect = tester.getRect(
      find.ancestor(of: hint, matching: find.byType(Container)).first,
    );
    expect(
      hintRect.left,
      closeTo(capsuleRect.left, 0.5),
      reason: '左缘停靠镜像后贴屏端 = 左端，提示与胶囊左缘对齐',
    );
  });

  testWidgets('停止提示:「单击键结束录音」开启 → 文案切「单击音量键」(短按已被拦截停录)', (tester) async {
    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.recording)
      ..setShowStopHintForTest(true)
      ..singleClickStopEnabled = true;
    await pumpBar(tester, c);
    await tester.pump();

    expect(
      find.descendant(of: bar, matching: find.text('单击音量键，停止并转写')),
      findsOneWidget,
      reason: '单击停录开启后短按音量键就是停录,提示与实际交互一致',
    );
    expect(
      find.descendant(of: bar, matching: find.text('再次长按音量上键，停止并转写')),
      findsNothing,
      reason: '「再次长按」旧文案在单击停录模式下不准确,不再展示',
    );
  });

  testWidgets('停止提示：按住说话会话 → 文案切「松开音量键」（松手即停，优先级高于单击停录）', (tester) async {
    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.recording)
      ..setShowStopHintForTest(true)
      ..isPttSession = true
      // 故意同时开单击停录：PTT 的主停录路径是松手，文案必须以松手为准
      ..singleClickStopEnabled = true;
    await pumpBar(tester, c);
    await tester.pump();

    expect(
      find.descendant(of: bar, matching: find.text('松开音量键，停止并转写')),
      findsOneWidget,
      reason: 'PTT 会话松手即停，提示与实际交互一致',
    );
    expect(
      find.descendant(of: bar, matching: find.text('单击音量键，停止并转写')),
      findsNothing,
      reason: '松手才是 PTT 主停录路径，单击文案会让用户照错的操作做',
    );
  });

  testWidgets('停止提示：showStopHint=false 不渲染（展示满 2 次后回归纯胶囊）', (tester) async {
    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.recording);
    await pumpBar(tester, c);
    await tester.pump();

    expect(
      find.descendant(of: bar, matching: find.text('再次长按音量上键，停止并转写')),
      findsNothing,
      reason: '计数达上限后录音态只有胶囊本体',
    );
  });

  testWidgets('停止提示：转写态不渲染（停止提示只在录音阶段有意义）', (tester) async {
    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.transcribing)
      ..setShowStopHintForTest(true);
    await pumpBar(tester, c);
    await tester.pump();

    expect(
      find.descendant(of: bar, matching: find.text('再次长按音量上键，停止并转写')),
      findsNothing,
      reason: '转写已无法中断，提示无意义不展示',
    );
  });

  test('录音胶囊配色解析：缺省/坏串黑色，blue 命中蓝色，蓝色取卡片默认蓝', () {
    expect(
      OverlayConstants.parseVoiceMemoCapsuleStyle(null),
      VoiceMemoCapsuleStyle.black,
    );
    expect(
      OverlayConstants.parseVoiceMemoCapsuleStyle('blue'),
      VoiceMemoCapsuleStyle.blue,
    );
    expect(
      OverlayConstants.parseVoiceMemoCapsuleStyle('red'),
      VoiceMemoCapsuleStyle.black,
    );
    expect(
      VoiceMemoCapsuleStyle.blue.backgroundColor,
      OverlayConstants.defaultCardColor,
      reason: '蓝色与笔记卡片默认蓝同源',
    );
    expect(
      VoiceMemoCapsuleStyle.blue.borderColor,
      OverlayConstants.voiceMemoBlueBorderColor,
    );
    expect(VoiceMemoCapsuleStyle.black.borderColor, isNull);
    expect(VoiceMemoCapsuleStyle.black.backgroundColor.a, closeTo(0.72, 0.01));
  });

  testWidgets('蓝色胶囊：外壳取蓝色样式；黑色保持黑色（底色/描边/阴影统一由外壳画笔绘制）', (tester) async {
    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.recording);
    await pumpBar(tester, c, capsuleStyle: VoiceMemoCapsuleStyle.blue);
    await tester.pump();

    VoiceMemoCapsuleShell shell() => tester.widget<VoiceMemoCapsuleShell>(
      find.descendant(of: bar, matching: find.byType(VoiceMemoCapsuleShell)),
    );

    expect(shell().capsuleStyle, VoiceMemoCapsuleStyle.blue);
    expect(shell().dockLeft, isFalse);
    expect(
      tester
          .widget<AnimatedContainer>(
            find
                .descendant(of: bar, matching: find.byType(AnimatedContainer))
                .first,
          )
          .decoration,
      isNull,
      reason: '胶囊不再叠 BoxDecoration，形状与阴影走外壳画笔',
    );

    await pumpBar(tester, c);
    await tester.pump();
    expect(shell().capsuleStyle, VoiceMemoCapsuleStyle.black);
  });

  testWidgets('蓝色胶囊：停止提示与转写胶囊同步换色', (tester) async {
    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.recording)
      ..setShowStopHintForTest(true);
    await pumpBar(tester, c, capsuleStyle: VoiceMemoCapsuleStyle.blue);
    await tester.pump();

    final hint = find.descendant(
      of: bar,
      matching: find.text('再次长按音量上键，停止并转写'),
    );
    final hintDecoration =
        tester
                .widget<Container>(
                  find
                      .ancestor(of: hint, matching: find.byType(Container))
                      .first,
                )
                .decoration
            as BoxDecoration;
    expect(hintDecoration.color, OverlayConstants.defaultCardColor);
    expect(
      (hintDecoration.border as Border).top.color,
      OverlayConstants.voiceMemoBlueBorderColor,
    );

    c.setStateForTest(OverlayVoiceMemoState.transcribing);
    await pumpBar(tester, c, capsuleStyle: VoiceMemoCapsuleStyle.blue);
    await tester.pump();
    expect(
      tester
          .widget<VoiceMemoCapsuleShell>(
            find.descendant(
              of: bar,
              matching: find.byType(VoiceMemoCapsuleShell),
            ),
          )
          .capsuleStyle,
      VoiceMemoCapsuleStyle.blue,
    );
  });

  test('胶囊尾巴路径：尖端压住停靠侧、中轴 5dp、高度不变', () {
    const size = Size(300, 44);
    final left = buildVoiceMemoCapsulePath(size, dockLeft: true);
    final leftBounds = left.getBounds();
    expect(
      leftBounds.left,
      closeTo(-OverlayConstants.voiceMemoTailReach, 0.01),
      reason: '左侧停靠时尾巴伸向屏幕边缘',
    );
    expect(leftBounds.top, closeTo(0, 0.01), reason: '尾巴不向上撑高');
    expect(leftBounds.bottom, closeTo(size.height, 0.01), reason: '尾巴不向下撑高');
    expect(leftBounds.right, closeTo(size.width, 0.01));
    expect(left.contains(Offset(-4.5, 22)), isTrue, reason: '尖端在中轴高度');
    expect(left.contains(Offset(-4.5, 10)), isFalse, reason: '尖尾只在正中凸起，不上窜成下摆');
    expect(left.contains(const Offset(6, 22)), isTrue, reason: '胶囊本体保持完整');
  });

  test('胶囊尾巴路径：右侧停靠镜像，短胶囊与转写胶囊同样平齐', () {
    const size = Size(300, 44);
    final right = buildVoiceMemoCapsulePath(size, dockLeft: false);
    final rightBounds = right.getBounds();
    expect(
      rightBounds.right,
      closeTo(size.width + OverlayConstants.voiceMemoTailReach, 0.01),
    );
    expect(rightBounds.left, closeTo(0, 0.01));
    expect(rightBounds.top, closeTo(0, 0.01));
    expect(rightBounds.bottom, closeTo(size.height, 0.01));
    expect(right.contains(const Offset(302.5, 22)), isTrue);
    expect(right.contains(const Offset(300, 10)), isFalse);
    expect(right.contains(const Offset(294, 22)), isTrue);

    for (final width in [140.0, 150.0, 300.0]) {
      final path = buildVoiceMemoCapsulePath(Size(width, 44), dockLeft: true);
      final bounds = path.getBounds();
      expect(bounds.top, closeTo(0, 0.01));
      expect(bounds.bottom, closeTo(44, 0.01));
      expect(bounds.left, closeTo(-5, 0.01));
      expect(
        path.contains(const Offset(-4.5, 22)),
        isTrue,
        reason: '尾巴高度与胶囊宽度无关',
      );
    }
  });

  testWidgets('录音与转写共用同一外壳：状态切换不丢尾巴', (tester) async {
    final c = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.recording);
    await pumpBar(tester, c, dockLeft: true);
    await tester.pump();
    expect(find.byType(VoiceMemoCapsuleShell), findsOneWidget);
    expect(
      tester
          .widget<VoiceMemoCapsuleShell>(find.byType(VoiceMemoCapsuleShell))
          .dockLeft,
      isTrue,
    );

    c.setStateForTest(OverlayVoiceMemoState.transcribing);
    await pumpBar(tester, c, dockLeft: true);
    await tester.pump();
    expect(find.byType(VoiceMemoCapsuleShell), findsOneWidget);
    expect(
      tester
          .widget<VoiceMemoCapsuleShell>(find.byType(VoiceMemoCapsuleShell))
          .dockLeft,
      isTrue,
    );
  });
}
