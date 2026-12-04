import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shengwuji_app/settings/about_page.dart';
import 'package:shengwuji_app/theme/app_theme.dart';

/// 「关于」页下载区块回归（2026-11 新增备用获取渠道）。锁三件事：
/// 1. 备用渠道卡的引导文案（B站 / 少数派评论区 / 开发者博客）与博客地址原文都在；
/// 2. 新增的「开发者博客」按钮可点，且原有「App 下载地址（GitHub Releases）」
///    按钮没被 _openDownloadPage 的重构弄丢（它现在只是把 launchUrl 抽给 _openUrl）；
/// 3. 说明文字包在 SelectionArea 里，用户能长按复制地址。
void main() {
  setUp(() {
    // AboutPage 不直接读 prefs，但主题/日志链路可能间接访问；widget 测试必须 mock，
    // 否则 getInstance() 挂起
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pumpAboutPage(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        // AppThemeExtension.of 经 Theme.extension 解析，必须挂应用主题
        theme: AppThemes.defaultTheme.toThemeData(),
        home: const AboutPage(),
      ),
    );
    await tester.pump();
  }

  testWidgets('备用渠道卡：三条引导文案 + 博客地址原文都渲染', (tester) async {
    await pumpAboutPage(tester);

    expect(find.text('GitHub 打不开时，这几处也能拿到安装包'), findsOneWidget);
    expect(find.text('B站：搜「声物记」，视频简介和评论区里都有下载链接'), findsOneWidget);
    expect(find.text('没装 B站：用浏览器搜「声物记」，进少数派那篇介绍帖的评论区也能找到'), findsOneWidget);
    expect(find.text('开发者博客：这篇文章的评论区同样有链接，点下面的按钮直接打开'), findsOneWidget);
    // 地址原文可见，方便用户手动复制/在电脑上输入
    expect(
      find.text('https://fantasyao.github.io/posts/local-voice-item-manager/'),
      findsOneWidget,
    );
  });

  testWidgets('开发者博客按钮可点，且原 GitHub 下载按钮仍在', (tester) async {
    await pumpAboutPage(tester);

    final blogButton = tester.widget<TextButton>(
      find.ancestor(of: find.text('开发者博客'), matching: find.byType(TextButton)),
    );
    expect(blogButton.onPressed, isNotNull);

    // _openDownloadPage 改为委托 _openUrl 后，按钮文案与入口不能变
    expect(find.text('App 下载地址（GitHub Releases）'), findsOneWidget);
    expect(find.text('开放源代码许可'), findsOneWidget);
  });

  testWidgets('说明文字可选中复制（包在 SelectionArea 内）', (tester) async {
    await pumpAboutPage(tester);

    expect(
      find.ancestor(
        of: find.text(
          'https://fantasyao.github.io/posts/local-voice-item-manager/',
        ),
        matching: find.byType(SelectionArea),
      ),
      findsOneWidget,
    );
  });
}
