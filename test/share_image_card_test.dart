// 分享图模板与数据回归（**可发布侧**；复刻七款的回归另见
// test/share_image_replica_test.dart，那份随 lib/share_image/replica/ 一起被
// 发布脚本排除，2026-11-07 拆分）。本文件覆盖：
// - ShareImageData.build：chapter 正序序号、累计条数/天数、近 40 天热力数据、
//   昵称空回落「我」
// - 模板 id 解析与注册表：未注册项（公开仓里的复刻七款）不进可用列表、
//   未知 id 回落可用列表首款
// - 图片附件：imagePaths 透传 + 遍历 availableShareImageTemplates 的
//   附件块渲染/无附件零足迹（开发仓十款、公开仓三款都自动纳入）
// - 自研三款（白纸黑字/场记板/时段色卡）：关键元素、中文统计与序号口径、
//   时段分档边界与深色档反白、进度线宽度单调、极端输入不溢出
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shengwuji_app/share_image/share_image_card.dart';
import 'package:shengwuji_app/share_image/share_image_data.dart';

void main() {
  Map<String, dynamic> row(int id, String createdAt, {String content = '正文'}) =>
      {'id': id, 'content': content, 'created_at': createdAt};

  group('ShareImageData.build', () {
    test('chapter = 全库时间正序序号；累计条数/天数去重', () {
      final rows = [
        row(1, '2026-11-01T08:00:00.000'),
        row(2, '2026-11-01T20:00:00.000'),
        row(3, '2026-11-03T09:00:00.000'),
      ];
      final data = ShareImageData.build(
        diaryRow: rows[2],
        allRows: rows,
        nicknameRaw: '青云',
      )!;
      expect(data.chapter, 3); // 时间正序第 3 条
      expect(data.totalCount, 3);
      expect(data.totalDays, 2); // 11-01 与 11-03 两天
      expect(data.statsLabel, '3 MEMOS · 2 DAYS');
      expect(data.date.day, 3);
    });

    test('近 40 天热力数据：含今天、无记录天为 0、旧→新', () {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final rows = [
        row(1, today.subtract(const Duration(days: 1)).toIso8601String()),
        row(2, today.subtract(const Duration(days: 1)).toIso8601String()),
        row(3, today.toIso8601String()),
      ];
      final data = ShareImageData.build(
        diaryRow: rows[2],
        allRows: rows,
        nicknameRaw: '',
      )!;
      expect(data.recentDayCounts.length, 40);
      expect(data.recentDayCounts[39], 1); // 今天 1 条
      expect(data.recentDayCounts[38], 2); // 昨天 2 条
      expect(data.recentDayCounts[0], 0); // 39 天前 0 条
      // 昵称空回落「我」
      expect(data.nickname, '我');
    });

    test('imagePaths 透传：显式传入原样保留，缺省为空（附件顺序由入口层决定）', () {
      final rows = [row(1, '2026-11-03T09:00:00.000')];
      final withImages = ShareImageData.build(
        diaryRow: rows[0],
        allRows: rows,
        nicknameRaw: 'x',
        imagePaths: const ['/sd/shot.png', '/sd/from_pc_1.jpg'],
      )!;
      expect(withImages.imagePaths, ['/sd/shot.png', '/sd/from_pc_1.jpg']);
      expect(
        ShareImageData.build(
          diaryRow: rows[0],
          allRows: rows,
          nicknameRaw: 'x',
        )!.imagePaths,
        isEmpty,
      );
    });

    test('正文空 / 日期解析失败返回 null', () {
      expect(
        ShareImageData.build(
          diaryRow: row(1, '2026-11-03T09:00:00.000', content: ''),
          allRows: const [],
          nicknameRaw: 'x',
        ),
        isNull,
      );
      expect(
        ShareImageData.build(
          diaryRow: row(1, 'not-a-date'),
          allRows: const [],
          nicknameRaw: 'x',
        ),
        isNull,
      );
    });
  });

  // 注册表与回落口径。这是「公开仓 = 开发仓减掉 lib/share_image/replica/」
  // 能成立的机制底座：两个仓共用同一份 enum，靠注册表决定哪款真能渲染
  group('模板注册表', () {
    test('自研三款恒在可用列表，列表按枚举声明顺序', () {
      final available = availableShareImageTemplates();
      for (final t in [
        ShareImageTemplate.plain,
        ShareImageTemplate.slate,
        ShareImageTemplate.daypart,
      ]) {
        expect(available, contains(t));
      }
      var lastIndex = -1;
      for (final t in available) {
        final i = ShareImageTemplate.values.indexOf(t);
        expect(i, greaterThan(lastIndex));
        lastIndex = i;
      }
      // 不断言 available.first 的具体值：开发仓是复刻的引文章节、公开仓是
      // 自研的白纸黑字，默认款随注册表自动切换正是这套机制想要的结果
    });

    test('已知 id 原样解析，未知 id 回落可用列表首款', () {
      expect(ShareImageTemplate.fromId('slate'), ShareImageTemplate.slate);
      expect(
        ShareImageTemplate.fromId('nonsense'),
        availableShareImageTemplates().first,
      );
    });

    testWidgets('枚举里有但本仓未注册的模板，渲染回落可用首款而不是白屏', (tester) async {
      // 场景：用户从旧备份恢复了 prefs，存的 id 在当前仓没有实现
      final unregistered = ShareImageTemplate.values.firstWhere(
        (t) => !availableShareImageTemplates().contains(t),
        orElse: () => ShareImageTemplate.daypart,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: kShareImageCardWidth,
              child: SingleChildScrollView(
                child: buildShareImageCard(
                  unregistered,
                  ShareImageData(
                    content: '测试正文',
                    date: DateTime(2026, 11, 6, 14, 32),
                    nickname: '青云',
                    totalCount: 480,
                    totalDays: 2159,
                    chapter: 479,
                    recentDayCounts: List<int>.filled(40, 0),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('测试正文'), findsOneWidget);
      // 开发仓十个全注册，unregistered 走到 orElse 的 daypart，同样是真实现
      expect(tester.takeException(), isNull);
    });
  });

  // 笔记带图片附件时嵌入正文下方（2026-11-05 用户要求；复刻七款与自研三款
  // 共用同一份 shareImageAttachments 实现与间距常量）。测试环境 dart:io 异步
  // 读在 FakeAsync 区永不完成，图片不解码、只断言渲染结构与解码限宽
  group('图片附件嵌入', () {
    ShareImageData dataWith(int imageCount) => ShareImageData(
      content: '1102\n测试正文内容',
      date: DateTime(2026, 11, 3),
      nickname: '青云',
      totalCount: 480,
      totalDays: 2159,
      chapter: 479,
      recentDayCounts: List<int>.filled(40, 0),
      imagePaths: [for (var i = 0; i < imageCount; i++) '/sd/attach_$i.jpg'],
    );

    Future<void> pump(
      WidgetTester tester,
      ShareImageTemplate t,
      ShareImageData data,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: kShareImageCardWidth,
              child: SingleChildScrollView(child: buildShareImageCard(t, data)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    // 遍历可用列表而不是 values：开发仓十个全在，公开仓剥掉接缝后自动只剩
    // 自研三款，两种情况下这组用例都成立
    for (final t in availableShareImageTemplates()) {
      testWidgets('${t.label}：两张附件按序各渲染一个 Image.file', (tester) async {
        await pump(tester, t, dataWith(2));
        expect(find.byKey(const Key('shareImageAttachments')), findsOneWidget);
        for (final i in [0, 1]) {
          final image = tester.widget<Image>(
            find.byKey(Key('shareImageAttachment_$i')),
          );
          // Image.file(cacheWidth:) 走 ResizeImage 包 FileImage
          final resize = image.image as ResizeImage;
          final provider = resize.imageProvider as FileImage;
          expect(provider.file.path, '/sd/attach_$i.jpg');
          // 解码限宽 = 卡宽 540 × 导出像素比 3，防手机原图整张解进内存
          expect(resize.width, 1620);
        }
      });

      testWidgets('${t.label}：无附件零足迹（版式与不带图一致）', (tester) async {
        await pump(tester, t, dataWith(0));
        expect(find.byKey(const Key('shareImageAttachments')), findsNothing);
        // 复刻的薄荷便签自带一张插画资产，其余模板不应出现任何 Image；
        // mint 不在可用列表时（公开仓）这句同样成立
        expect(
          find.byType(Image),
          t == ShareImageTemplate.mint ? findsOneWidget : findsNothing,
        );
      });
    }
  });

  // 自研三款（2026-11-06 用户要求：对外发布只带这三款，七款复刻留本地）。
  // 除关键元素外重点断言两件区分度最高的事：一、三款一律走中文统计/序号口径，
  // 不出现复刻款的英文排版语汇（MEMOS / DAYS / Chapter）；二、自研款不引用
  // 任何第三方图形资产（无附件时零 Image，已由上面的遍历测试覆盖）
  group('自研三款模板渲染', () {
    final base = ShareImageData(
      content: '1102\n测试正文内容',
      date: DateTime(2026, 11, 6, 14, 32), // 周五，14 点属「午后」档
      nickname: '青云',
      totalCount: 480,
      totalDays: 2159,
      chapter: 479,
      recentDayCounts: List<int>.filled(40, 0),
    );

    ShareImageData made({
      DateTime? date,
      int? chapter,
      int? totalCount,
      String? content,
    }) => ShareImageData(
      content: content ?? base.content,
      date: date ?? base.date,
      nickname: base.nickname,
      totalCount: totalCount ?? base.totalCount,
      totalDays: base.totalDays,
      chapter: chapter ?? base.chapter,
      recentDayCounts: base.recentDayCounts,
    );

    Future<void> pumpCard(
      WidgetTester tester,
      ShareImageTemplate t, {
      ShareImageData? data,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: kShareImageCardWidth,
              child: SingleChildScrollView(
                child: buildShareImageCard(t, data ?? base),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    test('数据层中文口径 getter（复刻款英文口径保持不动）', () {
      expect(base.statsLabelCn, '480 条 · 2159 天');
      expect(base.chapterLabel, '第 479 条');
      expect(base.clockLabel, '14:32');
      expect(base.statsLabel, '480 MEMOS · 2159 DAYS');
    });

    testWidgets('白纸黑字：日期/星期/时刻 + 1px 实线 + 中文序号', (tester) async {
      await pumpCard(tester, ShareImageTemplate.plain);
      expect(find.text('2026-11-06'), findsOneWidget);
      expect(find.text('周五'), findsOneWidget);
      expect(find.text('14:32'), findsOneWidget);
      expect(find.text('青云'), findsOneWidget);
      expect(find.text('第 479 条'), findsOneWidget);
      expect(find.text('声物记'), findsOneWidget);
      expect(find.byKey(const Key('plainRule')), findsOneWidget);
      // 本款全卡零装饰：分隔用实线，不该出现小票/橄榄那套虚线件
      expect(
        find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == '_DashedLine',
        ),
        findsNothing,
      );
      expect(find.textContaining('MEMOS'), findsNothing);
      expect(find.textContaining('Chapter'), findsNothing);
    });

    testWidgets('场记板：四格信息带 + 打板斜纹满宽 + 中文统计', (tester) async {
      await pumpCard(tester, ShareImageTemplate.slate);
      expect(find.text('DATE'), findsOneWidget);
      expect(find.text('TAKE'), findsOneWidget);
      expect(find.text('DAY'), findsOneWidget);
      expect(find.text('CLOCK'), findsOneWidget);
      expect(find.text('2026.11.06'), findsOneWidget);
      expect(find.text('479'), findsOneWidget); // TAKE 位放本条序号
      expect(find.text('FRI'), findsOneWidget);
      expect(find.text('14:32'), findsOneWidget);
      expect(find.text('480 条 · 2159 天'), findsOneWidget);
      expect(find.text('声物记'), findsOneWidget);
      expect(find.byKey(const Key('slateHatch')), findsOneWidget);
      // 斜纹条必须真占满整卡宽——CustomPaint 拿不到宽就整条消失（旧坑）
      expect(
        tester.getRect(find.byKey(const Key('slateHatch'))).width,
        moreOrLessEquals(kShareImageCardWidth, epsilon: 0.5),
      );
      expect(find.textContaining('MEMOS'), findsNothing);
      expect(find.textContaining('Chapter'), findsNothing);
    });

    testWidgets('时段色卡：六档按小时分档，边界左闭右开且 24 小时无缝', (tester) async {
      const cases = {
        0: '深夜',
        4: '深夜',
        5: '清晨',
        8: '清晨',
        9: '午前',
        12: '午前',
        13: '午后',
        16: '午后',
        17: '傍晚',
        20: '傍晚',
        21: '夜里',
        23: '夜里',
      };
      for (final entry in cases.entries) {
        await pumpCard(
          tester,
          ShareImageTemplate.daypart,
          data: made(date: DateTime(2026, 11, 6, entry.key)),
        );
        expect(
          find.text(entry.value),
          findsOneWidget,
          reason: '${entry.key} 时应为「${entry.value}」',
        );
      }
    });

    testWidgets('时段色卡：深色档正文反白、浅色档正文深墨', (tester) async {
      Color bodyInk(ShareImageData d) {
        final text = tester.widget<Text>(find.text(d.content));
        return text.style!.color!;
      }

      await pumpCard(
        tester,
        ShareImageTemplate.daypart,
        data: made(date: DateTime(2026, 11, 6, 23)),
      );
      expect(
        bodyInk(base).computeLuminance(),
        greaterThan(0.6),
        reason: '夜里档是深色底，正文须反白',
      );

      await pumpCard(
        tester,
        ShareImageTemplate.daypart,
        data: made(date: DateTime(2026, 11, 6, 13)),
      );
      expect(
        bodyInk(base).computeLuminance(),
        lessThan(0.4),
        reason: '午后档是浅色底，正文须是深墨',
      );
    });

    testWidgets('时段色卡：进度线随序号单调，并守住最小可见宽度', (tester) async {
      Future<double> progressWidthOf(int chapter, int total) async {
        await pumpCard(
          tester,
          ShareImageTemplate.daypart,
          data: made(chapter: chapter, totalCount: total),
        );
        return tester.getRect(find.byKey(const Key('daypartProgress'))).width;
      }

      const contentWidth = kShareImageCardWidth - 46 * 2;
      final full = await progressWidthOf(480, 480);
      final half = await progressWidthOf(240, 480);
      final floor = await progressWidthOf(1, 480);
      expect(full, moreOrLessEquals(contentWidth, epsilon: 0.5));
      expect(half, moreOrLessEquals(contentWidth / 2, epsilon: 0.5));
      // 第一条时比值只有 1/480（不到 1px），下界把它兜成可见的一段
      expect(floor, moreOrLessEquals(48, epsilon: 0.5));
      expect(full, greaterThan(half));
      expect(half, greaterThan(floor));
    });

    // 有界 540 宽下任何 RenderFlex 溢出都会被测试框架当作异常抛出，
    // 因此下面这例的通过条件就是「三款都安静地渲染完」
    testWidgets('三款极端输入不溢出（超长正文 / 六位序号）', (tester) async {
      final longText = made(content: '一口气说了很长的一段话，' * 60);
      for (final t in [
        ShareImageTemplate.plain,
        ShareImageTemplate.slate,
        ShareImageTemplate.daypart,
      ]) {
        await pumpCard(tester, t, data: longText);
      }
      // 场记板四格用 Expanded + ellipsis：序号拉到六位也不挤爆
      await pumpCard(
        tester,
        ShareImageTemplate.slate,
        data: made(chapter: 999999, totalCount: 999999),
      );
      expect(find.text('999999'), findsOneWidget);
      // 全库只有这一条时进度线走满宽而不是缩成看不见的一点
      await pumpCard(
        tester,
        ShareImageTemplate.daypart,
        data: made(chapter: 1, totalCount: 1),
      );
      expect(
        tester.getRect(find.byKey(const Key('daypartProgress'))).width,
        moreOrLessEquals(kShareImageCardWidth - 46 * 2, epsilon: 0.5),
      );
    });
  });

  // 清单正文渲染（2026-11-07 用户要求）：分享图不再原样显示 `- [ ]` markdown
  // 符号，清单行渲染为描边方框 + 条目文字（勾中划线淡化），与卡片/悬浮窗
  // 清单视觉语言同族。无清单内容走原 Text 分支 widget 树零变化
  group('清单正文渲染', () {
    ShareImageData made(String content) => ShareImageData(
      content: content,
      date: DateTime(2026, 11, 7, 14, 32),
      nickname: '青云',
      totalCount: 480,
      totalDays: 2159,
      chapter: 479,
      recentDayCounts: List<int>.filled(40, 0),
    );

    Future<void> pumpCard(WidgetTester tester, String content) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: kShareImageCardWidth,
              child: SingleChildScrollView(
                child: buildShareImageCard(
                  ShareImageTemplate.plain,
                  made(content),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    /// 清单条目的描边方框（圆角小 Container，border 与卡片外框区分：
    /// body 内方框远小于卡宽）
    final itemBoxes = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).border is Border &&
          ((w.decoration as BoxDecoration).borderRadius as BorderRadius?)
                  ?.topLeft
                  .x !=
              null,
    );

    testWidgets('清单行渲染为方框 + 条目文字，不再出现原始 markdown 前缀', (tester) async {
      await pumpCard(tester, '- [ ] 买牛奶\n- [x] 已办事项');

      expect(find.textContaining('- [ ]'), findsNothing);
      expect(find.text('买牛奶'), findsOneWidget);
      expect(find.text('已办事项'), findsOneWidget);
      expect(itemBoxes, findsNWidgets(2));
      // 勾中项划线 + 淡化，未勾项白字（plain 模板墨色黑）
      final checked = tester.widget<Text>(find.text('已办事项'));
      final unchecked = tester.widget<Text>(find.text('买牛奶'));
      expect(checked.style?.decoration, TextDecoration.lineThrough);
      expect(unchecked.style?.decoration, isNull);
      // 勾中方框内有对勾图标，未勾方框是空框
      expect(find.byIcon(Icons.check), findsOneWidget);
    });

    testWidgets('混合内容：普通行原样保留不丢', (tester) async {
      await pumpCard(tester, '开头正文\n- [ ] 买牛奶\n结尾正文');

      expect(find.text('开头正文'), findsOneWidget);
      expect(find.text('结尾正文'), findsOneWidget);
      expect(find.text('买牛奶'), findsOneWidget);
      expect(itemBoxes, findsOneWidget);
    });

    testWidgets('无清单内容走原 Text 分支（整段单 Text，零变化）', (tester) async {
      await pumpCard(tester, '1102\n普通正文内容');

      expect(find.text('1102\n普通正文内容'), findsOneWidget);
      expect(itemBoxes, findsNothing);
    });
  });
}
