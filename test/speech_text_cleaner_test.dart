import 'package:flutter_test/flutter_test.dart';
import 'package:shengwuji_app/utils/speech_text_cleaner.dart';

void main() {
  group('cleanSpeechText', () {
    test('普通中文与标点保持不变', () {
      expect(cleanSpeechText('今天下午三点开会。'), '今天下午三点开会。');
    });

    test('清除富标签，nospeech 归空', () {
      expect(cleanSpeechText('<|zh|><|NEUTRAL|>你好<|Speech|>'), '你好');
      expect(cleanSpeechText('<|nospeech|>'), '');
      expect(cleanSpeechText('<|nospeech|><|Event_UNK|>'), '');
      expect(cleanSpeechText('<|NO_SPEECH|>'), '');
    });

    test('只去 CJK 之间的 token 空格', () {
      expect(cleanSpeechText('你 好 世 界'), '你好世界');
      expect(cleanSpeechText('第 3 号'), '第3号');
      expect(cleanSpeechText('你好\u3000世界'), '你好世界');
    });

    test('保留拉丁词间空格', () {
      expect(cleanSpeechText('Hello hello world'), 'Hello hello world');
      expect(cleanSpeechText('play the game'), 'play the game');
    });

    test('中英混排保留边界空格', () {
      expect(cleanSpeechText('我说 Hello'), '我说 Hello');
    });

    test('相邻标点折叠为最强的一个', () {
      expect(cleanSpeechText('你好。。世界'), '你好。世界');
      expect(cleanSpeechText('真的吗？！'), '真的吗？');
      expect(cleanSpeechText('看看，，再说'), '看看，再说');
      expect(cleanSpeechText('第一。，第二'), '第一。第二');
    });

    test('数字内的点/逗号/冒号不当标点折叠', () {
      expect(cleanSpeechText('版本 1.14 更新'), '版本1.14更新');
      expect(cleanSpeechText('9:30 开会'), '9:30开会');
      expect(cleanSpeechText('1,000元'), '1,000元');
      expect(cleanSpeechText('version 2.0.1。'), 'version 2.0.1。');
    });

    test('撇号与英文句内标点不动', () {
      expect(cleanSpeechText("don't stop"), "don't stop");
      expect(cleanSpeechText('Hello, world!'), 'Hello, world!');
    });

    test('换行保留（在线分段结果不被压成一行）', () {
      expect(cleanSpeechText('买牛奶\n扔垃圾'), '买牛奶\n扔垃圾');
    });
  });

  group('joinSpeechSegments', () {
    test('段尾句号与下段直接相连', () {
      expect(joinSpeechSegments(['你好。', '世界。']), '你好。世界。');
      expect(joinSpeechSegments(['第一。', '第二。', '第三。']), '第一。第二。第三。');
    });

    test('段尾与段首标点叠合去重', () {
      expect(joinSpeechSegments(['你好。', '，世界']), '你好。世界');
      expect(joinSpeechSegments(['你好，', '，世界']), '你好，世界');
    });

    test('拉丁边界补空格', () {
      expect(joinSpeechSegments(['Hello', 'world']), 'Hello world');
      expect(joinSpeechSegments(['Hello,', 'world']), 'Hello, world');
    });

    test('空段与纯标签段被过滤', () {
      expect(joinSpeechSegments(['', '  ', '<|nospeech|>', '你好']), '你好');
      expect(joinSpeechSegments([]), '');
    });
  });

  group('onlineResultDegraded', () {
    test('正常在线结果不拒收', () {
      expect(onlineResultDegraded('今天下午三点开会', '今天下午三点开会哦'), isFalse);
      expect(onlineResultDegraded('代办买牛奶扔垃圾', '- [ ] 买牛奶\n- [ ] 扔垃圾'), isFalse);
    });

    test('在线出现本地没有的外文脚本时拒收', () {
      expect(onlineResultDegraded('今天开会', '今日は会議'), isTrue);
      expect(onlineResultDegraded('今天开会', '오늘 회의'), isTrue);
      expect(onlineResultDegraded('今天开会', 'Сегодня совещание'), isTrue);
    });

    test('本地本就含假名时不因外文脚本拒收', () {
      expect(onlineResultDegraded('こんにちは', 'こんにちは'), isFalse);
    });

    test('本地足够长而在严重丢字时拒收', () {
      expect(onlineResultDegraded('今天下午三点开会', '开会'), isTrue);
    });

    test('本地过短不做字数判定', () {
      expect(onlineResultDegraded('好的', '好'), isFalse);
    });

    test('在线清理后为空时拒收非空本地', () {
      expect(onlineResultDegraded('你好', '<|nospeech|>'), isTrue);
      expect(onlineResultDegraded('', ''), isFalse);
    });
  });
}
