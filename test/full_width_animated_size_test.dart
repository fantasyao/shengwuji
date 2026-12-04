import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shengwuji_app/widgets/full_width_animated_size.dart';

/// 回归（2026-11-11 用户反馈）：随手记转写结束、占位行换成短正文时，文字先
/// 出现在右半边再滑回左侧开头。
///
/// 根因：原生 AnimatedSize 的 Size 补间同时含宽高，alignment 在补间后的自身
/// 尺寸里摆放子项——占位行（Row 撑满整宽）→ 短正文（Text 收缩到内容宽）时，
/// 宽度补间期间窄正文被居中。本组件锁死满宽，只补间高度。
void main() {
  const cardWidth = 320.0;
  const anim = Duration(milliseconds: 250);

  Widget column(Widget body) {
    return MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: cardWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('日期行'),
                FullWidthAnimatedSize(duration: anim, child: body),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // 占位行：Row 自然撑满整宽，高度 16
  Widget placeholderBody() => Row(
    children: const [
      SizedBox(width: 16, height: 16),
      SizedBox(width: 8),
      Text('正在转写…', style: TextStyle(fontSize: 8)),
    ],
  );

  // 短正文：宽度 5 字 × 16 ≈ 80dp < 卡片宽，高度 24
  Widget shortBody() =>
      const Text('今天下午开会', style: TextStyle(fontSize: 16, height: 1.5));

  testWidgets('占位行→短正文：文字全程左对齐，不中途偏右', (tester) async {
    await tester.pumpWidget(column(placeholderBody()));
    final placeholderHeight = tester
        .getSize(find.byType(FullWidthAnimatedSize))
        .height;

    await tester.pumpWidget(column(shortBody()));
    await tester.pump(const Duration(milliseconds: 120));
    final midLeft = tester.getTopLeft(find.text('今天下午开会')).dx;
    final midHeight = tester.getSize(find.byType(FullWidthAnimatedSize)).height;

    await tester.pumpAndSettle();
    final finalLeft = tester.getTopLeft(find.text('今天下午开会')).dx;
    final finalHeight = tester
        .getSize(find.byType(FullWidthAnimatedSize))
        .height;

    // 水平：中途与终态完全一致（修复前实测中途偏右 59.5dp）
    expect(midLeft, finalLeft);
    // 高度仍在补间：中途严格介于占位行与终态之间（动画没被吞掉）
    expect(placeholderHeight, lessThan(finalHeight));
    expect(midHeight, greaterThan(placeholderHeight));
    expect(midHeight, lessThan(finalHeight));
  });

  testWidgets('短正文→多行正文：文字左缘全程不动', (tester) async {
    await tester.pumpWidget(column(shortBody()));
    final leftBefore = tester.getTopLeft(find.text('今天下午开会')).dx;

    await tester.pumpWidget(
      column(
        const Text(
          '第一行\n第二行\n第三行\n第四行\n第五行\n第六行',
          style: TextStyle(fontSize: 16, height: 1.5),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));
    final midLeft = tester.getTopLeft(find.textContaining('第一行')).dx;

    await tester.pumpAndSettle();
    final finalLeft = tester.getTopLeft(find.textContaining('第一行')).dx;

    expect(leftBefore, 0);
    expect(midLeft, finalLeft);
  });
}
