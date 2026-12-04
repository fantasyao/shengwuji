import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shengwuji_app/overlay/widgets/overlay_diary_card.dart';
import 'package:shengwuji_app/theme/app_theme.dart';

/// 悬浮窗卡片清单（待办）渲染回归（2026-11-07 手动待办功能）：
/// 展开态清单行渲染可点勾选框 + 条目文字（勾中划线淡色）、混合内容不丢
/// 普通行、收起态剥 `- [ ] ` 前缀、编辑态 ☑ 插入待办按钮出现。
/// 交互惯例对齐 Apple 备忘录 / Notion（见 utils/checklist_edit.dart 头注释）。
/// 断言注意：勾选框未勾态是透明圆圈描边**不画图标**（_buildCheckbox 只有
/// 勾中态才有 Icons.check），行文字是 Text.rich（find.text 不匹配，须按
/// RichText 谓词找）
/// 2026-12-03：清单笔记的归档框从正文首行挪到头部行日期左（正文首行不再
/// 整体圈+待办圈并排错位），普通文本笔记行首内嵌归档框维持不变。
void main() {
  Widget wrap({
    required String content,
    bool expanded = true,
    bool isArchived = false,
    bool lockedHidden = false,
    ValueChanged<int>? onChecklistToggle,
    ValueChanged<int>? onTextTap,
    bool editing = false,
    VoidCallback? onEditInsertChecklist,
    TextEditingController? editController,
    ValueChanged<bool>? onCheckChanged,
  }) => MaterialApp(
    theme: AppThemes.defaultTeal.toThemeData(),
    home: Scaffold(
      body: SizedBox(
        width: 296, // 模拟面板宽（OverlayHome._buildPanel 的 panelWidth 量级）
        child: ListView(
          children: [
            OverlayDiaryCard(
              diary: {
                'id': 1,
                'content': content,
                'is_archived': isArchived ? 1 : 0,
              },
              maxWidth: 268,
              expanded: expanded,
              lockedHidden: lockedHidden,
              onCheckChanged: onCheckChanged ?? (_) {},
              onChecklistToggle: onChecklistToggle,
              onTextTap: onTextTap,
              editing: editing,
              onEditInsertChecklist: onEditInsertChecklist,
              editController: editController,
            ),
          ],
        ),
      ),
    ),
  );

  /// 圆形勾选框（归档框 + 待办框共用 _buildCheckbox 的 Circle Container）
  final circleBoxes = find.byWidgetPredicate(
    (w) =>
        w is Container &&
        w.decoration is BoxDecoration &&
        (w.decoration as BoxDecoration).shape == BoxShape.circle,
  );

  Finder richTextContaining(String text) => find.byWidgetPredicate(
    (w) => w is RichText && w.text.toPlainText().contains(text),
  );

  testWidgets('展开态：清单行渲染待办勾选框，点勾回调原始行索引', (tester) async {
    final toggled = <int>[];
    var archiveTaps = 0;
    await tester.pumpWidget(
      wrap(
        content: '- [ ] 买牛奶\n- [ ] 买酱油',
        onChecklistToggle: toggled.add,
        onCheckChanged: (_) => archiveTaps++,
      ),
    );
    await tester.pumpAndSettle();

    // 3 个圆圈 = 头部行归档框 + 两条待办框（2026-12-03 起清单笔记的归档框
    // 挪到头部行日期左，正文首行只留待办框）；勾中态才有对勾图标
    expect(circleBoxes, findsNWidgets(3));
    expect(find.byIcon(Icons.check), findsNothing);
    // 圆圈顺序按树排布：0 = 头部行归档框，1 = 第 1 条待办，2 = 第 2 条待办
    await tester.tap(circleBoxes.at(2));
    expect(toggled, [1], reason: '第二个待办框回调原始行索引 1');
    await tester.tap(circleBoxes.at(0));
    expect(archiveTaps, 1, reason: '头部行归档框回调 onCheckChanged');
    expect(toggled, [1], reason: '点归档框不触发待办回调');
  });

  testWidgets('勾中项划线淡色 + 对勾图标，未勾项白字', (tester) async {
    await tester.pumpWidget(
      wrap(content: '- [x] 已办事项\n- [ ] 未办事项', onChecklistToggle: (_) {}),
    );
    await tester.pumpAndSettle();

    final checked = tester.widget<RichText>(richTextContaining('已办事项'));
    final unchecked = tester.widget<RichText>(richTextContaining('未办事项'));
    expect(checked.text.style?.decoration, TextDecoration.lineThrough);
    expect(unchecked.text.style?.decoration, TextDecoration.none);
    // 勾中项勾选框 = 白底圆 + 深色对勾；未勾项无图标
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(circleBoxes, findsNWidgets(3));
  });

  testWidgets('混合内容：清单前后的普通行原样渲染不丢', (tester) async {
    await tester.pumpWidget(
      wrap(content: '普通开头行\n- [ ] 买牛奶\n普通结尾行', onChecklistToggle: (_) {}),
    );
    await tester.pumpAndSettle();

    expect(richTextContaining('普通开头行'), findsOneWidget);
    expect(richTextContaining('普通结尾行'), findsOneWidget);
    expect(richTextContaining('买牛奶'), findsOneWidget);
    // 圆圈 2 个 = 头部行归档框 + 唯一待办框
    expect(circleBoxes, findsNWidgets(2));
  });

  testWidgets('未接线 onChecklistToggle：清单行退回普通文本显示原始 markdown', (tester) async {
    await tester.pumpWidget(wrap(content: '- [ ] 买牛奶'));
    await tester.pumpAndSettle();

    // 整段文本（含前缀）作为单段 Text.rich 渲染，无待办勾选框
    expect(richTextContaining('- [ ] 买牛奶'), findsOneWidget);
    expect(circleBoxes, findsOneWidget, reason: '只有首行归档框，无待办框');
  });

  testWidgets('收起态：清单行剥 `- [ ] ` 前缀只露条目文字', (tester) async {
    await tester.pumpWidget(
      wrap(content: '- [ ] 买牛奶\n- [ ] 买酱油', expanded: false),
    );
    await tester.pumpAndSettle();

    final collapsedText = find.byWidgetPredicate(
      (w) =>
          w is RichText &&
          w.text.toPlainText().contains('买牛奶') &&
          w.text.toPlainText().contains('买酱油'),
    );
    expect(collapsedText, findsOneWidget);
    final plain = tester.widget<RichText>(collapsedText).text.toPlainText();
    expect(plain.contains('- [ ]'), isFalse, reason: '收起胶囊不显示 markdown 前缀');
  });

  testWidgets('编辑态底条三键：☑ 插入待办按钮出现且可点', (tester) async {
    var insertCalled = false;
    await tester.pumpWidget(
      wrap(
        content: '买牛奶',
        editing: true,
        editController: TextEditingController(text: '买牛奶'),
        onEditInsertChecklist: () => insertCalled = true,
      ),
    );
    await tester.pumpAndSettle();

    final boxButton = find.byIcon(Icons.check_box_outlined);
    expect(boxButton, findsOneWidget);
    await tester.tap(boxButton);
    expect(insertCalled, isTrue);
  });

  testWidgets('点清单行文字进编辑：回调 content 原始偏移（前缀之后）', (tester) async {
    int? tappedOffset;
    await tester.pumpWidget(
      wrap(
        content: '- [ ] 买牛奶',
        onChecklistToggle: (_) {},
        onTextTap: (o) => tappedOffset = o,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(richTextContaining('买牛奶'));
    // 展示文字「买牛奶」从原始偏移 6 开始（`- [ ] ` 前缀长），点行内任意处
    // 偏移都应 ≥ 6 且落在 content 范围内
    expect(tappedOffset, isNotNull);
    expect(tappedOffset!, inExclusiveRange(6, 10));
  });

  group('收起态待办数徽标（描边方框内嵌未完成数，2026-11-07）', () {
    /// 徽标方框：圆角 4 的描边 Container（区别于卡片外框 radius 23）
    final badgeBox = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).border is Border &&
          ((w.decoration as BoxDecoration).borderRadius as BorderRadius?)
                  ?.topLeft
                  .x ==
              4.0,
    );

    testWidgets('有未完成项 → 正文末尾显示描边方框数字', (tester) async {
      await tester.pumpWidget(
        wrap(
          content: '- [ ] 甲\n- [x] 乙\n- [ ] 丙',
          expanded: false,
          onChecklistToggle: (_) {},
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2'), findsOneWidget, reason: '未完成 2 项（甲/丙）');
      expect(badgeBox, findsOneWidget);
    });

    testWidgets('全勾完 → 不显示徽标', (tester) async {
      await tester.pumpWidget(
        wrap(
          content: '- [x] 甲\n- [x] 乙',
          expanded: false,
          onChecklistToggle: (_) {},
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('0'), findsNothing);
      expect(badgeBox, findsNothing);
    });

    testWidgets('归档卡 / 锁定打码卡不显示徽标', (tester) async {
      await tester.pumpWidget(
        wrap(
          content: '- [ ] 甲\n- [ ] 乙',
          expanded: false,
          isArchived: true,
          onChecklistToggle: (_) {},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2'), findsNothing);
      expect(badgeBox, findsNothing);

      await tester.pumpWidget(
        wrap(
          content: '- [ ] 甲\n- [ ] 乙',
          expanded: false,
          lockedHidden: true,
          onChecklistToggle: (_) {},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2'), findsNothing);
      expect(badgeBox, findsNothing);
    });
  });
}
