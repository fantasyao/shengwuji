// Markdown 导出服务回归测试（2026-11-09）：
// Obsidian 附件目录解析（attachmentFolderPath 各取值 → 录音子目录）、
// md 内容与录音链接、prefs 开关缺省值与读写往返。
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shengwuji_app/utils/diary_markdown_export.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group(
    'resolveAudioSubdir：.obsidian/app.json attachmentFolderPath → 录音子目录',
    () {
      test('读不到配置（null/空）→ 兜底「声物记附件/录音」', () {
        expect(DiaryMarkdownExporter.resolveAudioSubdir(null), '声物记附件/录音');
        expect(DiaryMarkdownExporter.resolveAudioSubdir(''), '声物记附件/录音');
      });

      test('库根（/）→ 兜底目录，不往库根散落 wav', () {
        expect(DiaryMarkdownExporter.resolveAudioSubdir('/'), '声物记附件/录音');
      });

      test('与笔记同目录（./same）→ md 同目录（空串）', () {
        expect(DiaryMarkdownExporter.resolveAudioSubdir('./same'), '');
        expect(DiaryMarkdownExporter.resolveAudioSubdir('./'), '');
      });

      test('笔记同目录的子目录（./assets）→ assets/录音', () {
        expect(
          DiaryMarkdownExporter.resolveAudioSubdir('./assets'),
          'assets/录音',
        );
      });

      test('专用附件目录（attachments）→ attachments/录音', () {
        expect(
          DiaryMarkdownExporter.resolveAudioSubdir('attachments'),
          'attachments/录音',
        );
      });
    },
  );

  group('buildMarkdown：md 内容生成', () {
    final diary = {
      'id': 42,
      'content': '买了鸡蛋放在厨房',
      'created_at': '2026-11-09T10:30:00.000',
    };

    test('无录音链接：结构与原 diary_tab 版一致（frontmatter + 正文 + 尾注）', () {
      final md = DiaryMarkdownExporter.buildMarkdown(diary);
      expect(md, contains('title: 日记条目'));
      expect(md, contains('date: 2026-11-09'));
      expect(md, contains('time: 10:30:00'));
      expect(md, contains('id: 42'));
      expect(md, contains('# 日记内容'));
      expect(md, contains('买了鸡蛋放在厨房'));
      expect(md, isNot(contains('🔊')));
    });

    test('有录音链接：追加 🔊 [录音](相对路径) 段', () {
      final md = DiaryMarkdownExporter.buildMarkdown(
        diary,
        audioLink: 'attachments/录音/diary_20261109_103000.wav',
      );
      expect(md, contains('🔊 [录音](attachments/录音/diary_20261109_103000.wav)'));
    });

    test('链接空格转义为 %20（目录名含空格时 md 链接不断裂）', () {
      final md = DiaryMarkdownExporter.buildMarkdown(
        diary,
        audioLink: 'my recordings/diary_1.wav',
      );
      expect(md, contains('my%20recordings/diary_1.wav'));
      expect(md, isNot(contains('my recordings/diary_1.wav')));
    });
  });

  group('titleFromContent：文件名标题（正文前 4 个字，剔标点/空白/emoji）', () {
    test('普通中文正文 → 前 4 个字', () {
      expect(DiaryMarkdownExporter.titleFromContent('买了鸡蛋放在厨房'), '买了鸡蛋');
    });

    test('开头是标点/空白/emoji → 跳过继续取够 4 个字', () {
      expect(DiaryMarkdownExporter.titleFromContent('。今天天气不错'), '今天天气');
      expect(DiaryMarkdownExporter.titleFromContent('  \n 😀 下午开会吧'), '下午开会');
      expect(DiaryMarkdownExporter.titleFromContent('# 买菜清单\n- 鸡蛋'), '买菜清单');
    });

    test('纯标点/空内容 → 空串（调用方回退纯日期名）', () {
      expect(DiaryMarkdownExporter.titleFromContent('，。！？'), '');
      expect(DiaryMarkdownExporter.titleFromContent('。'), '');
      expect(DiaryMarkdownExporter.titleFromContent('   '), '');
      expect(DiaryMarkdownExporter.titleFromContent(''), '');
      expect(DiaryMarkdownExporter.titleFromContent(null), '');
    });

    test('全角字母/数字算字；英文去空格后会连写（记录取舍）', () {
      expect(DiaryMarkdownExporter.titleFromContent('ＡＢＣ１２３'), 'ＡＢＣ１');
      expect(
        DiaryMarkdownExporter.titleFromContent('buy milk tomorrow'),
        'buym',
      );
    });
  });

  group('generateFileName：日期只到天 + 正文前 4 字标题', () {
    test('有标题 → 日记_yyyy-MM-dd_标题.md', () {
      expect(
        DiaryMarkdownExporter.generateFileName({
          'created_at': '2026-11-09T10:30:00.000',
          'content': '买了鸡蛋放在厨房',
        }),
        '日记_2026-11-09_买了鸡蛋.md',
      );
    });

    test('空内容 / 纯标点 / 纯 emoji → 纯日期名', () {
      expect(
        DiaryMarkdownExporter.generateFileName({
          'created_at': '2026-11-09T10:30:00.000',
          'content': '',
        }),
        '日记_2026-11-09.md',
      );
      expect(
        DiaryMarkdownExporter.generateFileName({
          'created_at': '2026-11-09T10:30:00.000',
          'content': '。！？',
        }),
        '日记_2026-11-09.md',
      );
      expect(
        DiaryMarkdownExporter.generateFileName({
          'created_at': '2026-11-09T10:30:00.000',
          'content': '😀😀',
        }),
        '日记_2026-11-09.md',
      );
    });

    test('created_at 缺失/解析失败 → unknown 日期，标题仍保留', () {
      expect(DiaryMarkdownExporter.generateFileName({}), '日记_unknown.md');
      expect(
        DiaryMarkdownExporter.generateFileName({
          'created_at': 'garbage',
          'content': '买了鸡蛋放在厨房',
        }),
        '日记_unknown_买了鸡蛋.md',
      );
    });
  });

  group('legacyFileName：升级前导出的旧版命名（秒级）仍能找回', () {
    test('created_at 可解析 → 日记_yyyy-MM-dd_HH-mm-ss.md', () {
      expect(
        DiaryMarkdownExporter.legacyFileName('2026-11-09T10:30:00.000'),
        '日记_2026-11-09_10-30-00.md',
      );
    });

    test('created_at 缺失/解析失败 → unknown 兜底不炸', () {
      expect(DiaryMarkdownExporter.legacyFileName(null), '日记_unknown.md');
      expect(DiaryMarkdownExporter.legacyFileName('garbage'), '日记_unknown.md');
    });
  });

  group('resolveExportFileName：同日同标题撞名顺延 / 补导出复用原名', () {
    const channel = MethodChannel('com.shengwuji.app/app');
    final vfs = <String, String>{};

    setUp(() {
      vfs.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'safReadText') {
              return vfs[call.arguments['path']];
            }
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final mine = {
      'id': 1,
      'content': '买了鸡蛋放在厨房',
      'created_at': '2026-11-09T10:30:00.000',
    };

    test('目标空位 → 基名', () async {
      expect(
        await DiaryMarkdownExporter.resolveExportFileName(
          'content://tree/x',
          mine,
        ),
        '日记_2026-11-09_买了鸡蛋.md',
      );
    });

    test('同名文件是别人的（created_at 不同）→ 顺延 -2', () async {
      vfs['日记_2026-11-09_买了鸡蛋.md'] = DiaryMarkdownExporter.buildMarkdown({
        'id': 2,
        'content': '买了鸡蛋放在厨房',
        'created_at': '2026-11-09T11:00:00.000',
      });
      expect(
        await DiaryMarkdownExporter.resolveExportFileName(
          'content://tree/x',
          mine,
        ),
        '日记_2026-11-09_买了鸡蛋-2.md',
      );
    });

    test('同名文件是自己的（created_at 一致）→ 复用原名，补导出幂等', () async {
      vfs['日记_2026-11-09_买了鸡蛋.md'] = DiaryMarkdownExporter.buildMarkdown(mine);
      expect(
        await DiaryMarkdownExporter.resolveExportFileName(
          'content://tree/x',
          mine,
        ),
        '日记_2026-11-09_买了鸡蛋.md',
      );
    });
  });

  group('resolveImageSubdir：图片子目录（与录音同基目录/图片）', () {
    test('读不到配置/库根 → 兜底「声物记附件/图片」', () {
      expect(DiaryMarkdownExporter.resolveImageSubdir(null), '声物记附件/图片');
      expect(DiaryMarkdownExporter.resolveImageSubdir('/'), '声物记附件/图片');
    });

    test(
      './same → md 同目录；./assets → assets/图片；attachments → attachments/图片',
      () {
        expect(DiaryMarkdownExporter.resolveImageSubdir('./same'), '');
        expect(
          DiaryMarkdownExporter.resolveImageSubdir('./assets'),
          'assets/图片',
        );
        expect(
          DiaryMarkdownExporter.resolveImageSubdir('attachments'),
          'attachments/图片',
        );
      },
    );
  });

  group('cloudImageName：电脑端多图导出名（sha 前 8 位防撞名）', () {
    test('正常 sha → 前 8 位_原名', () {
      expect(
        DiaryMarkdownExporter.cloudImageName(
          'abcdef1234567890abcdef1234567890abcdef1234567890abcdef1234567890',
          'screenshot.png',
        ),
        'abcdef12_screenshot.png',
      );
    });

    test('sha 缺失/过短 → img 兜底前缀', () {
      expect(DiaryMarkdownExporter.cloudImageName(null, 'a.png'), 'img_a.png');
      expect(DiaryMarkdownExporter.cloudImageName('abc', 'a.png'), 'img_a.png');
    });
  });

  group('buildMarkdown：图片段（末尾、录音段之后）', () {
    final diary = {
      'id': 42,
      'content': '买了鸡蛋放在厨房',
      'created_at': '2026-11-09T10:30:00.000',
    };

    test('无图片：不出图片段', () {
      final md = DiaryMarkdownExporter.buildMarkdown(diary);
      expect(md, isNot(contains('![图片]')));
    });

    test('有图片：每张一行 ![图片](相对路径)，在录音段后、尾注前', () {
      final md = DiaryMarkdownExporter.buildMarkdown(
        diary,
        audioLink: 'a.wav',
        imageLinks: ['声物记附件/图片/x1.png', '声物记附件/图片/x2.jpg'],
      );
      final audioIdx = md.indexOf('🔊 [录音](a.wav)');
      final img1 = md.indexOf('![图片](声物记附件/图片/x1.png)');
      final img2 = md.indexOf('![图片](声物记附件/图片/x2.jpg)');
      final footer = md.indexOf('*由语音日记应用生成*');
      expect(img1, greaterThan(audioIdx));
      expect(img2, greaterThan(img1));
      expect(footer, greaterThan(img2));
    });

    test('图片链接空格转义 %20', () {
      final md = DiaryMarkdownExporter.buildMarkdown(
        diary,
        imageLinks: ['my pictures/a b.png'],
      );
      expect(md, contains('![图片](my%20pictures/a%20b.png)'));
    });
  });

  group('prefs 开关（与 DiaryMarkdownExporter 常量 key 对齐）', () {
    test('缺省：自动导出开（选定目录即默认自动写）、录音写入关（显式开）', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getBool(DiaryMarkdownExporter.autoExportPrefKey) ?? true,
        true,
      );
      expect(
        prefs.getBool(DiaryMarkdownExporter.audioExportPrefKey) ?? false,
        false,
      );
    });

    test('读写往返：两个开关写后读回一致', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(DiaryMarkdownExporter.autoExportPrefKey, false);
      await prefs.setBool(DiaryMarkdownExporter.audioExportPrefKey, true);
      expect(prefs.getBool(DiaryMarkdownExporter.autoExportPrefKey), false);
      expect(prefs.getBool(DiaryMarkdownExporter.audioExportPrefKey), true);
    });

    test('目录 key 与历史值对齐（老用户已选目录零迁移）', () async {
      SharedPreferences.setMockInitialValues({
        'flutter.diary_export_dir_uri': 'content://tree/primary%3AObsidian',
      });
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(DiaryMarkdownExporter.exportDirPrefKey),
        'content://tree/primary%3AObsidian',
      );
    });
  });

  test('SafExtAccess 缺省仍是主 App 通道（主 engine 行为不回归）', () {
    expect(SafExtAccess.channelName, 'com.shengwuji.app/app');
  });

  group('SafExtAccess：通道可切换（悬浮窗自导出走无障碍 Service 通道）', () {
    const overlayChannel = MethodChannel(
      'com.shengwuji.app/accessibility_overlay',
    );
    final calls = <String>[];

    setUp(() {
      calls.clear();
      // 模拟 overlayMain 的切换：不改通道名的话悬浮窗调 safWrite 只会
      // 拿到 MissingPluginException（两个 engine 的 messenger 互不相通）
      SafExtAccess.channelName = 'com.shengwuji.app/accessibility_overlay';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(overlayChannel, (call) async {
            calls.add(call.method);
            switch (call.method) {
              case 'safWrite':
                return true;
              case 'safReadText':
                return 'x';
              case 'safDelete':
                return true;
              case 'safReadBinary':
                return Uint8List(0);
            }
            return null;
          });
    });

    tearDown(() {
      SafExtAccess.channelName = 'com.shengwuji.app/app';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(overlayChannel, null);
    });

    test('切换后写/读/删/读二进制四个方法全部走 Service 通道', () async {
      expect(await SafExtAccess.readText('content://tree/x', 'a.md'), 'x');
      expect(
        await SafExtAccess.write(
          'content://tree/x',
          'a.md',
          'text/markdown',
          Uint8List.fromList([1, 2]),
        ),
        true,
      );
      expect(await SafExtAccess.delete('content://tree/x', 'a.md'), true);
      expect(
        await SafExtAccess.readBinary('content://tree/x', 'a.wav'),
        isEmpty,
      );
      expect(calls, ['safReadText', 'safWrite', 'safDelete', 'safReadBinary']);
    });
  });
}
