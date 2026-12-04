import 'package:flutter_test/flutter_test.dart';
import 'package:shengwuji_app/overlay/overlay_home.dart';
import 'package:shengwuji_app/overlay/overlay_voice_memo.dart';

/// 转写完成「展开本次新增卡」回归（2026-11-10 用户反馈）：
/// 悬浮窗列表置顶区（is_pinned=1）恒排普通区之前，旧逻辑取 data.first
/// 当新卡——有置顶卡时展开成了置顶那条旧笔记。修复：按本次落库 id 展开。
void main() {
  // 控制器构造持有 AudioRecorder，dispose 会走 record 插件通道——
  // 纯 test() 没有 binding 时 platform channel 取 messenger 直接抛错
  TestWidgetsFlutterBinding.ensureInitialized();

  group('resolveTranscribedExpandId（转写完成展开目标）', () {
    // 与 DbHelper.getDiaries(pinnedFirst: true) 同序：
    // is_archived ASC, is_pinned DESC, sort_order IS NULL ASC, sort_order ASC,
    // created_at DESC —— 置顶旧卡 id=5 在首条，本次新卡 id=9 在其后
    final diaries = <Map<String, dynamic>>[
      {'id': 5, 'is_pinned': 1, 'content': '置顶旧卡'},
      {'id': 9, 'is_pinned': 0, 'content': '本次新卡'},
      {'id': 3, 'is_pinned': 0, 'content': '更早的卡'},
    ];

    test('有置顶卡时展开本次落库 id，而不是列表首条', () {
      expect(
        OverlayHome.resolveTranscribedExpandId(diaries, 9),
        9,
        reason: '首条 id=5 是置顶旧卡，展开它即用户反馈的 bug',
      );
    });

    test('无落库 id（空录音/落盘或入库失败）不展开任何卡', () {
      expect(OverlayHome.resolveTranscribedExpandId(diaries, null), isNull);
    });

    test('落库行不在本次查询结果里时不展开（不给陈旧 id 展开态）', () {
      expect(OverlayHome.resolveTranscribedExpandId(diaries, 42), isNull);
      expect(OverlayHome.resolveTranscribedExpandId(const [], 9), isNull);
    });
  });

  group('OverlayVoiceMemoController.takeSavedDiaryId（读即清）', () {
    test('无落库为 null；置位后取到一次，第二次为 null', () {
      final c = OverlayVoiceMemoController();
      addTearDown(c.dispose);
      expect(c.takeSavedDiaryId(), isNull);
      c.setSavedDiaryIdForTest(9);
      expect(c.takeSavedDiaryId(), 9);
      // 读即清：OverlayHome 只在 transcribing→idle 分支消费一次，
      // 残留会在下一次打开面板时误展开旧卡
      expect(c.takeSavedDiaryId(), isNull);
    });
  });
}
