import 'package:flutter_test/flutter_test.dart';
import 'package:shengwuji_app/overlay/overlay_diary_reorder.dart';

/// 悬浮窗列表长按拖动排序的内存重排纯函数测试
///（lib/overlay/overlay_diary_reorder.dart）。
///
/// 数据模型：置顶区恒在最前、普通区居中、归档区恒在尾
///（getDiaries(pinnedFirst: true) 排序保证），用 int 列表模拟：
/// 1..9 普通卡、10..99 置顶卡、>=100 归档卡。
void main() {
  bool isArchived(int item) => item >= 100;
  bool isPinned(int item) => item >= 10 && item < 100;

  group('reorderActiveItems 活跃区内重排', () {
    test('前移：第 3 张拖到第 1 位', () {
      final result = reorderActiveItems<int>(
        items: [1, 2, 3, 100, 101],
        isArchived: isArchived,
        isPinned: isPinned,
        oldIndex: 2,
        newIndex: 0,
      );
      expect(result, [3, 1, 2, 100, 101]);
    });

    test('后移：第 1 张拖到第 3 位（newIndex 标准换算 -1）', () {
      final result = reorderActiveItems<int>(
        items: [1, 2, 3, 100, 101],
        isArchived: isArchived,
        isPinned: isPinned,
        oldIndex: 0,
        newIndex: 3,
      );
      expect(result, [2, 3, 1, 100, 101]);
    });

    test('相邻交换：第 1 张拖到第 2 位', () {
      final result = reorderActiveItems<int>(
        items: [1, 2, 3, 100],
        isArchived: isArchived,
        isPinned: isPinned,
        oldIndex: 0,
        newIndex: 2,
      );
      expect(result, [2, 1, 3, 100]);
    });
  });

  group('reorderActiveItems 落点 clamp 与归档区保护', () {
    test('拖到列表最底部 → clamp 落到活跃区末尾，归档区原样不动', () {
      final result = reorderActiveItems<int>(
        items: [1, 2, 3, 100, 101],
        isArchived: isArchived,
        isPinned: isPinned,
        oldIndex: 0,
        newIndex: 5, // 列表末尾（越过活跃区）
      );
      expect(result, [2, 3, 1, 100, 101]);
    });

    test('落点恰为活跃区末尾（newIndex == 活跃条数）', () {
      final result = reorderActiveItems<int>(
        items: [1, 2, 3, 100],
        isArchived: isArchived,
        isPinned: isPinned,
        oldIndex: 0,
        newIndex: 3,
      );
      expect(result, [2, 3, 1, 100]);
    });

    test('归档区卡被拖（oldIndex 落在归档区）→ 原样返回（防御兜底）', () {
      final items = [1, 2, 100, 101];
      final result = reorderActiveItems<int>(
        items: items,
        isArchived: isArchived,
        isPinned: isPinned,
        oldIndex: 2,
        newIndex: 0,
      );
      expect(identical(result, items), isTrue);
    });

    test('位置实际未变 → 原样返回（调用方 identical 判 no-op）', () {
      final items = [1, 2, 3, 100];
      final result = reorderActiveItems<int>(
        items: items,
        isArchived: isArchived,
        isPinned: isPinned,
        oldIndex: 1,
        newIndex: 1,
      );
      expect(identical(result, items), isTrue);
    });

    test('原位向后挪一位语义（oldIndex+1 == newIndex）→ 原样返回', () {
      final items = [1, 2, 3, 100];
      final result = reorderActiveItems<int>(
        items: items,
        isArchived: isArchived,
        isPinned: isPinned,
        oldIndex: 0,
        newIndex: 1, // 换算后仍是 0
      );
      expect(identical(result, items), isTrue);
    });

    test('全活跃无归档区：拖到最后 clamp 到末尾', () {
      final result = reorderActiveItems<int>(
        items: [1, 2, 3],
        isArchived: isArchived,
        isPinned: isPinned,
        oldIndex: 0,
        newIndex: 3,
      );
      expect(result, [2, 3, 1]);
    });

    test('重排返回新列表，输入列表不被修改', () {
      final items = [1, 2, 3, 100];
      final snapshot = List.of(items);
      reorderActiveItems<int>(
        items: items,
        isArchived: isArchived,
        isPinned: isPinned,
        oldIndex: 0,
        newIndex: 2,
      );
      expect(items, snapshot);
    });
  });

  group('reorderActiveItems 置顶区（v21）：拖动只能在所在区内换位', () {
    test('置顶区内前移：第 2 张置顶卡拖到置顶区第 1 位', () {
      final result = reorderActiveItems<int>(
        items: [10, 20, 30, 1, 2, 100],
        isArchived: isArchived,
        isPinned: isPinned,
        oldIndex: 1,
        newIndex: 0,
      );
      expect(result, [20, 10, 30, 1, 2, 100]);
    });

    test('置顶区内后移：第 1 张置顶卡拖到置顶区末尾', () {
      final result = reorderActiveItems<int>(
        items: [10, 20, 30, 1, 2, 100],
        isArchived: isArchived,
        isPinned: isPinned,
        oldIndex: 0,
        newIndex: 3, // 越过置顶区末（newIndex==pinnedCount）
      );
      expect(result, [20, 30, 10, 1, 2, 100]);
    });

    test('置顶卡拖进普通区 → clamp 落置顶区末尾（跨区走置顶开关，不隐式换区）', () {
      final result = reorderActiveItems<int>(
        items: [10, 20, 30, 1, 2, 100],
        isArchived: isArchived,
        isPinned: isPinned,
        oldIndex: 0,
        newIndex: 5, // 普通区内（越过置顶区）
      );
      expect(result, [20, 30, 10, 1, 2, 100]);
    });

    test('普通卡拖进置顶区 → clamp 落普通区顶部', () {
      final result = reorderActiveItems<int>(
        items: [10, 20, 30, 1, 2, 100],
        isArchived: isArchived,
        isPinned: isPinned,
        oldIndex: 4, // 普通卡 2
        newIndex: 0, // 置顶区顶部
      );
      expect(result, [10, 20, 30, 2, 1, 100]);
    });

    test('普通卡拖到置顶区中间 → clamp 落普通区顶部（不会插进置顶区内部）', () {
      final result = reorderActiveItems<int>(
        items: [10, 20, 30, 1, 2, 100],
        isArchived: isArchived,
        isPinned: isPinned,
        oldIndex: 4, // 普通卡 2
        newIndex: 1, // 置顶区内部
      );
      expect(result, [10, 20, 30, 2, 1, 100]);
    });

    test('无置顶卡时普通区 clamp 边界与旧行为完全一致（pinnedCount=0 退化）', () {
      final result = reorderActiveItems<int>(
        items: [1, 2, 3, 100],
        isArchived: isArchived,
        isPinned: isPinned,
        oldIndex: 0,
        newIndex: 4, // 越过活跃区
      );
      expect(result, [2, 3, 1, 100]);
    });

    test('全置顶无普通区：置顶卡拖到越界位置 clamp 落置顶区末尾', () {
      final result = reorderActiveItems<int>(
        items: [10, 20, 30, 100],
        isArchived: isArchived,
        isPinned: isPinned,
        oldIndex: 0,
        newIndex: 4,
      );
      expect(result, [20, 30, 10, 100]);
    });
  });
}
