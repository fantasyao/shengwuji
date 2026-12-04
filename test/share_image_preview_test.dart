// 分享图预览层回归（2026-11-05）：
// - 渲染卡片 + 模板 chips + 保存胶囊；点 chip 切模板并持久化为默认模板
// - 保存成功（debugSaveOverride 假实现收 PNG 字节）反馈「已保存到相册」
//   1.8s 自动消失；保存中防重复点击；失败容错不关预览
// gal/path_provider 是平台通道，widget 测试环境无人应答且 await 永不完成
//（诊断见 OverlayImagePreview 注释），统一经 debugSaveOverride 注入假实现，
// tearDown 归还 null。
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shengwuji_app/share_image/share_image_card.dart';
import 'package:shengwuji_app/share_image/share_image_data.dart';
import 'package:shengwuji_app/share_image/share_image_preview.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    ShareImagePreviewLayer.debugSaveOverride = null;
    ShareImagePreviewLayer.debugCaptureOverride = null;
  });

  /// 假捕获：返回一个 4 字节「PNG 魔数」假帧（真实 toImage 的光栅化回调在
  /// widget 测试 FakeAsync 区永不完成，见 debugCaptureOverride 注释）
  void fakeCapture() {
    ShareImagePreviewLayer.debugCaptureOverride = () async =>
        Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
  }

  late ShareImageData sample;

  setUp(() {
    sample = ShareImageData(
      content: '1102\n测试正文内容',
      date: DateTime(2026, 11, 3),
      nickname: '青云',
      totalCount: 480,
      totalDays: 2159,
      chapter: 479,
      recentDayCounts: List<int>.filled(40, 0),
    );
  });

  Future<void> pumpLayer(
    WidgetTester tester, {
    // 用自研三款之一当初始值：复刻款在公开仓那侧没有实现，别把测试绑在它上面
    ShareImageTemplate initialTemplate = ShareImageTemplate.plain,
    int Function()? onCloseSpy,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ShareImagePreviewLayer(
            data: sample,
            initialTemplate: initialTemplate,
            onClose: onCloseSpy ?? () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('渲染卡片内容 + 每款可用模板一个 chip + 保存按钮', (tester) async {
    await pumpLayer(tester);
    expect(find.textContaining('测试正文内容'), findsOneWidget);
    expect(find.text('青云'), findsOneWidget);
    // 遍历可用列表而不是 values：公开仓剥掉 replica 接缝后 chips 自动只剩
    // 自研三款，这句在两个仓都成立（写死 values 会让公开侧找不到复刻 chip）
    for (final t in availableShareImageTemplates()) {
      expect(find.byKey(Key('shareTemplateChip_${t.id}')), findsOneWidget);
    }
    expect(find.byKey(const Key('shareImageSaveButton')), findsOneWidget);
  });

  testWidgets('点 chip 切模板并持久化为默认模板', (tester) async {
    await pumpLayer(tester);
    await tester.tap(find.byKey(const Key('shareTemplateChip_slate')));
    await tester.pumpAndSettle();
    // 卡片内容仍在（只是换了排版），且当前选中态变场记板（白底黑字 chip 渲染
    // 不变文案，用 prefs 落盘断言持久化）
    expect(find.textContaining('测试正文内容'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('share_image_template'), 'slate');
  });

  testWidgets('保存成功：假实现收到捕获字节，反馈 1.8s 后消失', (tester) async {
    fakeCapture();
    Uint8List? captured;
    ShareImagePreviewLayer.debugSaveOverride = (bytes) async {
      captured = bytes;
    };
    await pumpLayer(tester);
    await tester.tap(find.byKey(const Key('shareImageSaveButton')));
    await tester.pumpAndSettle();

    expect(captured, isNotNull);
    expect(captured![0], 0x89); // 假帧 = 捕获字节原样传给落盘阶段
    expect(find.text('已保存到相册'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1900));
    expect(find.text('已保存到相册'), findsNothing);
  });

  testWidgets('保存中防重复点击：完成前按钮降透明且第二次 tap 不触发', (tester) async {
    fakeCapture();
    var saveCalls = 0;
    // Completer 手动控制完成时机：FakeAsync 区 Future.delayed 不随
    // pumpAndSettle 推进（无帧调度即停），挂起的假保存会让反馈永远出不来
    final savingGate = Completer<void>();
    ShareImagePreviewLayer.debugSaveOverride = (bytes) async {
      saveCalls++;
      await savingGate.future;
    };
    await pumpLayer(tester);
    await tester.tap(find.byKey(const Key('shareImageSaveButton')));
    await tester.pump(); // 进入 saving 态
    expect(find.text('正在保存…'), findsOneWidget);
    await tester.tap(find.byKey(const Key('shareImageSaveButton')));
    await tester.pump();
    expect(saveCalls, 1);
    savingGate.complete();
    await tester.pumpAndSettle();
    expect(find.text('已保存到相册'), findsOneWidget);
  });

  testWidgets('保存失败：容错反馈不关预览', (tester) async {
    var closeCount = 0;
    fakeCapture();
    ShareImagePreviewLayer.debugSaveOverride = (bytes) async {
      throw Exception('假实现注入的保存失败');
    };
    await pumpLayer(tester, onCloseSpy: () => closeCount++);
    await tester.tap(find.byKey(const Key('shareImageSaveButton')));
    await tester.pumpAndSettle();

    expect(find.text('保存失败，请重试'), findsOneWidget);
    expect(closeCount, 0); // 容错留在原地，不自动关层
  });

  testWidgets('点黑底空白处关闭预览（2026-11-06 单手操作）', (tester) async {
    var closeCount = 0;
    await pumpLayer(tester, onCloseSpy: () => closeCount++);
    // 左缘竖向中段是黑底空白（卡片居中且 FittedBox 缩放后不贴边）
    await tester.tapAt(const Offset(8, 300));
    await tester.pumpAndSettle();
    expect(closeCount, 1);
  });

  testWidgets('点卡片本体不误关（吸收手势）+ 右上角 ✕ 仍可关', (tester) async {
    var closeCount = 0;
    await pumpLayer(tester, onCloseSpy: () => closeCount++);
    await tester.tap(find.text('青云')); // 卡片内的昵称行
    await tester.pumpAndSettle();
    expect(closeCount, 0);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(closeCount, 1);
  });
}
