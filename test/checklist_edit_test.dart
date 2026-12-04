import 'package:flutter_test/flutter_test.dart';
import 'package:shengwuji_app/utils/checklist_edit.dart';

/// 清单编辑纯函数助手回归（悬浮窗手动待办功能，2026-11-07）：
/// 插入前缀 / 回车续行 / 勾选翻转 / 空项清理。
/// 交互基准 = Apple 备忘录 / Notion 清单惯例（见 checklist_edit.dart 头注释）。
void main() {
  group('hasChecklistLine', () {
    test('普通文本 / 空串 = false', () {
      expect(hasChecklistLine('买牛奶'), isFalse);
      expect(hasChecklistLine(''), isFalse);
      expect(hasChecklistLine('第一行\n第二行'), isFalse);
    });

    test('含清单行（任意位置）= true', () {
      expect(hasChecklistLine('- [ ] 买牛奶'), isTrue);
      expect(hasChecklistLine('- [x] 已办'), isTrue);
      expect(hasChecklistLine('正文一行\n- [ ] 买牛奶'), isTrue);
    });
  });

  group('insertChecklistAtCursor', () {
    test('空内容 → 生成一条空清单项，光标在前缀后', () {
      final (text, cursor) = insertChecklistAtCursor('', 0);
      expect(text, '- [ ] ');
      expect(cursor, 6);
    });

    test('光标在空行 → 该行转为空清单项', () {
      final (text, cursor) = insertChecklistAtCursor('第一行\n\n第二行', 4);
      expect(text, '第一行\n- [ ] \n第二行');
      expect(cursor, 10);
    });

    test('光标在有文字的行 → 整行就地转清单项（前缀插行首）', () {
      // 光标在「买牛奶」末尾
      final (text, cursor) = insertChecklistAtCursor('买牛奶', 3);
      expect(text, '- [ ] 买牛奶');
      // 3 + 前缀长 6 = 9，仍在行末
      expect(cursor, 9);
    });

    test('光标在行中 → 前缀插行首，光标保持指向同一字符', () {
      // 光标在「买|牛奶」之间（偏移 1）
      final (text, cursor) = insertChecklistAtCursor('买牛奶', 1);
      expect(text, '- [ ] 买牛奶');
      // 1 + 前缀长 6 = 7，仍指向「牛」
      expect(cursor, 7);
    });

    test('多行时只转换光标所在行', () {
      final (text, cursor) = insertChecklistAtCursor('第一行\n买酱油\n第三行', 7);
      expect(text, '第一行\n- [ ] 买酱油\n第三行');
      // 7 + 前缀长 6 = 13，光标仍在原行末尾（换行符处）
      expect(cursor, 13);
    });

    test('已是清单项 → 幂等 no-op（连点不重复插前缀）', () {
      final (t1, c1) = insertChecklistAtCursor('- [ ] 买牛奶', 9);
      expect(t1, '- [ ] 买牛奶');
      expect(c1, 9);
      final (t2, c2) = insertChecklistAtCursor('- [x] 已办', 8);
      expect(t2, '- [x] 已办');
      expect(c2, 8);
    });

    test('光标越界夹取到合法范围', () {
      final (text, cursor) = insertChecklistAtCursor('买牛奶', 99);
      expect(text, '- [ ] 买牛奶');
      expect(cursor, 9);
    });
  });

  group('handleEnterInChecklist', () {
    test('前一行是有文字的清单项 → 新行自动补前缀，光标在前缀后', () {
      // 在「- [ ] 买牛奶」末尾回车：oldText 是回车前的文本，enterIndex=9
      final result = handleEnterInChecklist('- [ ] 买牛奶', 9);
      expect(result, isNotNull);
      final (text, cursor) = result!;
      expect(text, '- [ ] 买牛奶\n- [ ] ');
      expect(cursor, 16);
    });

    test('光标在清单项行中回车 = 拆行续写（前半留原项，后半带新前缀）', () {
      // 「- [ ] 买|牛奶」之间回车：enterIndex=7
      final result = handleEnterInChecklist('- [ ] 买牛奶', 7);
      final (text, cursor) = result!;
      expect(text, '- [ ] 买\n- [ ] 牛奶');
      expect(cursor, 14);
    });

    test('前一行是空清单项 → 退出清单：整条空项连换行一起删', () {
      // 「- [ ] 」末尾回车
      final result = handleEnterInChecklist('- [ ] ', 6);
      final (text, cursor) = result!;
      expect(text, '');
      expect(cursor, 0);
    });

    test('空项回车且其后有文字 → 空项删掉，后续文字上移', () {
      // 「- [ ] ABC」光标在前缀后（偏移 6）回车：拆成空项 + ABC
      final result = handleEnterInChecklist('- [ ] ABC', 6);
      final (text, cursor) = result!;
      expect(text, 'ABC');
      expect(cursor, 0);
    });

    test('连续清单项中段回车正常续行', () {
      final old = '- [ ] 甲\n- [ ] 乙';
      // 第二项末尾回车：enterIndex=15（串长）
      final result = handleEnterInChecklist(old, 15);
      final (text, cursor) = result!;
      expect(text, '- [ ] 甲\n- [ ] 乙\n- [ ] ');
      expect(cursor, 22);
    });

    test('前一行是普通文本 → 返回 null 不处理', () {
      expect(handleEnterInChecklist('买牛奶', 3), isNull);
      expect(handleEnterInChecklist('第一行\n第二行', 7), isNull);
    });

    test('enterIndex 越界返回 null', () {
      expect(handleEnterInChecklist('- [ ] 甲', -1), isNull);
      expect(handleEnterInChecklist('- [ ] 甲', 99), isNull);
    });
  });

  group('toggleChecklistLine', () {
    test('按原始行索引翻转 [ ]↔[x]（混合内容行号不错位）', () {
      final content = '正文一行\n- [ ] 买牛奶\n- [ ] 买酱油';
      expect(toggleChecklistLine(content, 1), '正文一行\n- [x] 买牛奶\n- [ ] 买酱油');
      expect(toggleChecklistLine(content, 2), '正文一行\n- [ ] 买牛奶\n- [x] 买酱油');
    });

    test('已勾 → 取消勾', () {
      expect(toggleChecklistLine('- [x] 买牛奶', 0), '- [ ] 买牛奶');
    });

    test('行号越界 / 非清单行 → 原样返回', () {
      expect(toggleChecklistLine('- [ ] 甲', 5), '- [ ] 甲');
      expect(toggleChecklistLine('- [ ] 甲', -1), '- [ ] 甲');
      expect(toggleChecklistLine('普通行', 0), '普通行');
    });
  });

  group('removeEmptyChecklistLines', () {
    test('丢掉只有前缀的空项行（勾/未勾、带尾随空格均算）', () {
      expect(
        removeEmptyChecklistLines('- [ ] 买牛奶\n- [ ] \n- [x]'),
        '- [ ] 买牛奶',
      );
      expect(removeEmptyChecklistLines('- [ ] '), '');
    });

    test('普通空行 / 普通文本不受影响', () {
      expect(removeEmptyChecklistLines('第一行\n\n第二行'), '第一行\n\n第二行');
      expect(removeEmptyChecklistLines(''), '');
    });
  });

  group('uncheckedChecklistCount（收起态待办数徽标）', () {
    test('未勾项计数，已勾不算', () {
      expect(uncheckedChecklistCount('- [ ] 甲\n- [x] 乙\n- [ ] 丙'), 2);
      expect(uncheckedChecklistCount('- [x] 甲'), 0);
    });

    test('混合内容 / 普通文本 / 空串', () {
      expect(uncheckedChecklistCount('普通行\n- [ ] 甲'), 1);
      expect(uncheckedChecklistCount('没有清单'), 0);
      expect(uncheckedChecklistCount(''), 0);
    });
  });

  group('checklistAdjustedValue（主 App/悬浮窗共用回车续行判定）', () {
    test('清单项末尾插入单个换行 → 返回续行值（含换行与前缀，光标就位）', () {
      final value = checklistAdjustedValue('- [ ] 买牛奶', '- [ ] 买牛奶\n');
      expect(value, isNotNull);
      expect(value!.text, '- [ ] 买牛奶\n- [ ] ');
      expect(value.selection.baseOffset, 16);
    });

    test('普通文本插入换行 → null 不干预', () {
      expect(checklistAdjustedValue('买牛奶', '买牛奶\n'), isNull);
    });

    test('粘贴/输入法上屏多字符 / 无变更 → null', () {
      expect(checklistAdjustedValue('买牛奶', '买牛奶\n- [ ] 多字符粘贴'), isNull);
      expect(checklistAdjustedValue('- [ ] 甲', '- [ ] 甲乙'), isNull);
      expect(checklistAdjustedValue('same', 'same'), isNull);
    });

    test('选区替换成换行（删除 + 插入）→ null 不触发续行', () {
      // 「- [ ] 买牛奶」选中「牛奶」替换成换行 = 有删有插，非纯插入
      expect(checklistAdjustedValue('- [ ] 买牛奶', '- [ ] 买\n'), isNull);
    });
  });
}
