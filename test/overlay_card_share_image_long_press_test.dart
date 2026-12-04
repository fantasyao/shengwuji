// 悬浮窗 AI 对话按钮长按分流回归（2026-11-05）：tap = 跳转 AI 应用、
// long press = 生成分享图（手势竞技场自然分流，同复制按钮 tap/长按模式）
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shengwuji_app/overlay/widgets/overlay_diary_card.dart';
import 'package:shengwuji_app/theme/app_theme.dart';

void main() {
  Widget wrap({VoidCallback? onAiChat, VoidCallback? onAiChatLongPress}) {
    return MaterialApp(
      theme: AppThemes.defaultTeal.toThemeData(),
      home: Scaffold(
        body: SizedBox(
          width: 296,
          child: ListView(
            children: [
              OverlayDiaryCard(
                diary: {'id': 1, 'content': 'AI 长按分流测试正文', 'is_archived': 0},
                maxWidth: 268,
                expanded: true,
                onAiChat: onAiChat,
                onAiChatLongPress: onAiChatLongPress,
              ),
            ],
          ),
        ),
      ),
    );
  }

  testWidgets('AI 对话按钮：tap 走跳转、long press 走分享图', (tester) async {
    var aiChatCount = 0;
    var longPressCount = 0;
    await tester.pumpWidget(
      wrap(
        onAiChat: () => aiChatCount++,
        onAiChatLongPress: () => longPressCount++,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.chat_bubble_outline));
    await tester.pump();
    expect(aiChatCount, 1);
    expect(longPressCount, 0);

    await tester.longPress(find.byIcon(Icons.chat_bubble_outline));
    await tester.pump();
    expect(aiChatCount, 1);
    expect(longPressCount, 1);
  });

  testWidgets('未传长按回调：长按退化为 tap（GestureDetector 标准语义，无害）', (tester) async {
    // 长按回调为 null 时 GestureDetector 只注册 tap 识别器，长按后松手
    // 照常触发 onTap（无识别器竞争）——落地产物恒传长按回调，此用例
    // 只固化退化行为，防止误判成手势丢失
    var aiChatCount = 0;
    await tester.pumpWidget(wrap(onAiChat: () => aiChatCount++));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.chat_bubble_outline), findsOneWidget);
    await tester.longPress(find.byIcon(Icons.chat_bubble_outline));
    await tester.pump();
    expect(aiChatCount, 1);
  });
}
