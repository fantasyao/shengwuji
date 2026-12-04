import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shengwuji_app/theme/app_theme.dart';
import 'package:shengwuji_app/theme/app_theme_extension.dart';
import 'package:shengwuji_app/widgets/diary_play_bar.dart';

/// 随手记录音卡片左下角播放按钮：淡色圆形描边 + 播放/暂停图标切换。
void main() {
  Future<void> pumpBar(WidgetTester tester, {required bool isPlaying}) {
    return tester.pumpWidget(
      MaterialApp(
        // AppThemeExtension.of 经 Theme.extension 解析，必须挂应用主题
        theme: AppThemes.defaultTheme.toThemeData(),
        home: Scaffold(
          body: DiaryPlayBar(
            isActive: true,
            position: Duration.zero,
            duration: const Duration(seconds: 12),
            isPlaying: isPlaying,
            peaks: const [0.2, 0.5, 0.9, 0.4],
            onSeek: (_) {},
            onTogglePlay: () {},
            onHapticTick: () {},
          ),
        ),
      ),
    );
  }

  testWidgets('播放按钮为淡色圆形描边，播放态切换暂停图标', (tester) async {
    await pumpBar(tester, isPlaying: false);

    final iconButton = find.byType(IconButton);
    expect(iconButton, findsOneWidget);

    final circle = tester.widget<Container>(
      find.descendant(of: iconButton, matching: find.byType(Container)),
    );
    final decoration = circle.decoration! as BoxDecoration;
    expect(decoration.shape, BoxShape.circle);

    final border = decoration.border! as Border;
    final ext = AppThemeExtension.of(tester.element(find.byType(DiaryPlayBar)));
    expect(border.top.color, ext.primary.withValues(alpha: 0.32));

    final iconFinder = find.descendant(
      of: iconButton,
      matching: find.byType(Icon),
    );
    expect(tester.widget<Icon>(iconFinder).icon, Icons.play_arrow_rounded);

    await pumpBar(tester, isPlaying: true);
    expect(tester.widget<Icon>(iconFinder).icon, Icons.pause_rounded);
  });
}
