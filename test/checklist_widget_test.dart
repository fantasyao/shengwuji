import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shengwuji_app/theme/app_theme.dart';
import 'package:shengwuji_app/widgets/checklist_widget.dart';

/// ChecklistWidget 长清单折叠（maxItems）：折叠态只渲染前 N 条，
/// 折叠判定（itemCount）与渲染同源。日记卡片超过 5 条默认折叠。
void main() {
  const content6 = '- [ ] 牛奶\n- [ ] 面包\n- [x] 鸡蛋\n- [ ] 苹果\n- [ ] 香蕉\n- [ ] 橙子';

  Future<void> pumpChecklist(
    WidgetTester tester, {
    required String content,
    int? maxItems,
    void Function(int)? onToggle,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        // AppThemeExtension.of 经 Theme.extension 解析，必须挂应用主题
        theme: AppThemes.defaultTheme.toThemeData(),
        home: Scaffold(
          body: ChecklistWidget(
            content: content,
            onToggle: onToggle ?? (_) {},
            maxItems: maxItems,
          ),
        ),
      ),
    );
  }

  testWidgets('itemCount = 总行数（折叠判定与混合内容渲染同源）', (tester) async {
    expect(ChecklistWidget.itemCount(content6), 6);
    // 2026-11-07 混合内容改造：清单行与普通行都占一行，旧行为（只数清单行）
    // 会让混排正文不触发折叠
    expect(ChecklistWidget.itemCount('- [ ] 牛奶\n普通文本行\n- [x] 鸡蛋'), 3);
    expect(ChecklistWidget.itemCount('没有清单'), 1);
  });

  testWidgets('混合内容：普通行原样渲染不丢，点清单行回调原始行索引', (tester) async {
    final toggled = <int>[];
    await pumpChecklist(
      tester,
      content: '普通开头行\n- [ ] 牛奶\n\n- [x] 鸡蛋\n普通结尾行',
      onToggle: toggled.add,
    );
    // 普通行不再被过滤吞掉（旧实现整段丢失）
    expect(find.text('普通开头行'), findsOneWidget);
    expect(find.text('普通结尾行'), findsOneWidget);
    expect(find.text('牛奶'), findsOneWidget);
    expect(find.text('鸡蛋'), findsOneWidget);
    // 点「鸡蛋」（原始行索引 3）回调 3 而非「第几个清单项」
    await tester.tap(find.text('鸡蛋'));
    expect(toggled, [3]);
  });

  testWidgets('不传 maxItems 渲染全部条目', (tester) async {
    await pumpChecklist(tester, content: content6);
    expect(find.text('橙子'), findsOneWidget);
    expect(find.text('牛奶'), findsOneWidget);
  });

  testWidgets('maxItems=5 只渲染前 5 条（第 6 条不进树）', (tester) async {
    await pumpChecklist(tester, content: content6, maxItems: 5);
    expect(find.text('香蕉'), findsOneWidget); // 第 5 条仍在
    expect(find.text('橙子'), findsNothing); // 第 6 条被折叠
  });

  testWidgets('折叠态勾选回调仍带原始行索引', (tester) async {
    int? toggled;
    await pumpChecklist(
      tester,
      content: content6,
      maxItems: 5,
      onToggle: (i) => toggled = i,
    );
    await tester.tap(find.text('面包')); // 第 2 条，原始行索引 1
    expect(toggled, 1);
  });
}
