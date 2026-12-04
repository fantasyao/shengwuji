// 悬浮窗「滑动删除需要二次确认」（2026-10-30）回归：
// - 卡片侧：isSwipeDeleteConfirming=true 时整卡换成确认胶囊（原有正文不出现、
//   确认文案 + ✗ 取消钮出现），收起态与展开态都换
// - 设置侧：子开关只在「滑动直接删除笔记」开启时可点；关掉父开关时子开关
//   prefs 一并写回 false（不留"看不见的开态"）
// 划走拦截的两段式手势流转本身在 swipe_dismiss_card_test.dart 覆盖
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shengwuji_app/overlay/overlay_constants.dart';
import 'package:shengwuji_app/overlay/widgets/overlay_diary_card.dart';
import 'package:shengwuji_app/settings/overlay_settings_page.dart';
import 'package:shengwuji_app/theme/app_theme.dart';
import 'package:shengwuji_app/utils/pro_gate.dart';

void main() {
  const content = '这条笔记的正文在确认态不应该出现';

  Widget wrapCard({
    required bool confirming,
    bool expanded = false,
    VoidCallback? onCancel,
  }) => MaterialApp(
    theme: AppThemes.defaultTeal.toThemeData(),
    home: Scaffold(
      body: SizedBox(
        width: 296, // 模拟面板宽（OverlayHome._buildPanel 的 panelWidth 量级）
        child: ListView(
          children: [
            OverlayDiaryCard(
              diary: {'id': 1, 'content': content, 'is_archived': 0},
              maxWidth: 268,
              expanded: expanded,
              isSwipeDeleteConfirming: confirming,
              onSwipeDeleteCancel: onCancel,
              onCheckChanged: (_) {},
            ),
          ],
        ),
      ),
    ),
  );

  group('卡片确认态', () {
    testWidgets('确认态：正文换成确认文案，✗ 出现且可点上抛', (tester) async {
      var cancelled = false;
      await tester.pumpWidget(
        wrapCard(confirming: true, onCancel: () => cancelled = true),
      );
      await tester.pumpAndSettle();

      expect(find.text(content), findsNothing, reason: '原有文本不再出现');
      expect(
        find.text(OverlayConstants.swipeDeleteConfirmText),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.close), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      expect(cancelled, isTrue);
    });

    testWidgets('展开态卡片进确认态同样整卡换成胶囊（不留多行正文）', (tester) async {
      await tester.pumpWidget(wrapCard(confirming: true, expanded: true));
      await tester.pumpAndSettle();

      expect(find.text(content), findsNothing);
      expect(
        find.text(OverlayConstants.swipeDeleteConfirmText),
        findsOneWidget,
      );
      // 确认胶囊没有展开态那套底部按钮条（删除/闹钟/复制/AI 对话）
      expect(find.byIcon(Icons.content_copy), findsNothing);
    });

    testWidgets('非确认态：正文照常渲染，不出现确认文案', (tester) async {
      await tester.pumpWidget(wrapCard(confirming: false));
      await tester.pumpAndSettle();

      expect(find.textContaining(content.substring(0, 8)), findsOneWidget);
      expect(find.text(OverlayConstants.swipeDeleteConfirmText), findsNothing);
    });

    testWidgets('确认态不撑满面板：收缩为内容宽的单行胶囊（贴停靠侧）', (tester) async {
      await tester.pumpWidget(wrapCard(confirming: true));
      await tester.pumpAndSettle();

      // 外层 Align 恒等于 ListView 宽（296），要看的是内容行本身：
      // Row(mainAxisSize.min) 宽 = 图标 + 文案 + ✗，必须小于面板内容宽上限
      // 268（撑满说明确认态把整条面板占掉，收起卡不该这样）
      final row = find.ancestor(
        of: find.text(OverlayConstants.swipeDeleteConfirmText),
        matching: find.byType(Row),
      );
      final capsule = find.ancestor(
        of: row,
        matching: find.byType(OverlayDiaryCard),
      );
      expect(tester.getSize(row).width, lessThan(268));
      expect(
        tester.getSize(capsule).height,
        greaterThanOrEqualTo(OverlayConstants.cardHeight),
        reason: '与收起态同高，列表不因确认态跳动',
      );
    });
  });

  group('设置页子开关', () {
    setUp(() {
      // 页面 initState 读 prefs，开关点击走 Pro 门禁：永久解锁 = 布尔 + 授权码
      SharedPreferences.setMockInitialValues({
        ProGate.kKeyIsProUnlocked: true,
        ProGate.kKeyLicenseCode: 'TESTCODE12345678',
      });
    });

    Future<void> pumpSettings(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppThemes.defaultTheme.toThemeData(),
          home: const OverlaySettingsPage(),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    Future<Finder> tileOf(WidgetTester tester, String title) async {
      await tester.scrollUntilVisible(
        find.text(title),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      return find.ancestor(
        of: find.text(title),
        matching: find.byType(SwitchListTile),
      );
    }

    testWidgets('父开关关闭时子开关置灰不可点', (tester) async {
      await pumpSettings(tester);
      final sub = await tileOf(tester, '滑动删除需要二次确认');
      final tile = tester.widget<SwitchListTile>(sub);
      expect(tile.value, isFalse);
      expect(tile.onChanged, isNull, reason: '划走还是归档，问"确定要删除么"没意义');
    });

    testWidgets('父开关开启后子开关可点，写 prefs 即时生效', (tester) async {
      await pumpSettings(tester);
      final main = await tileOf(tester, '滑动直接删除笔记');
      await tester.tap(find.text('滑动直接删除笔记'));
      await tester.pump();
      expect(
        tester.widget<SwitchListTile>(main).value,
        isTrue,
        reason: '前置：先开父开关',
      );

      final sub = await tileOf(tester, '滑动删除需要二次确认');
      await tester.tap(find.text('滑动删除需要二次确认'));
      await tester.pump();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(OverlayConstants.swipeDeleteConfirmPrefKey), isTrue);
      expect(tester.widget<SwitchListTile>(sub).value, isTrue);
    });

    testWidgets('关掉父开关时子开关 prefs 一并落回 false', (tester) async {
      await pumpSettings(tester);
      // 页面首帧读的还是 setUp 的 mock 值（setMockInitialValues 只在
      // getInstance 首次调用前生效），故靠点击得到"两开关都开"的前置态
      final main = await tileOf(tester, '滑动直接删除笔记');
      await tester.tap(find.text('滑动直接删除笔记'));
      await tester.pump();
      final sub = await tileOf(tester, '滑动删除需要二次确认');
      await tester.tap(find.text('滑动删除需要二次确认'));
      await tester.pump();
      expect(tester.widget<SwitchListTile>(main).value, isTrue);
      expect(tester.widget<SwitchListTile>(sub).value, isTrue);

      await tester.tap(find.text('滑动直接删除笔记'));
      await tester.pump();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(OverlayConstants.swipeDeletePrefKey), isFalse);
      expect(
        prefs.getBool(OverlayConstants.swipeDeleteConfirmPrefKey),
        isFalse,
        reason: '下次重新打开父开关不该突然冒出确认态',
      );
    });
  });
}
