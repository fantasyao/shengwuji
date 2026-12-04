// 退场移入 Obsidian 归档夹回归测试（2026-11-09，替换同日早先的删除联动方案）：
// 归档/删除（无论直接删还是先归档再删）→ md+录音搬进「声物记归档」夹 +
// frontmatter 标记（已归档/已删除）；归档区删除=夹内原位改标记；取消归档=
// 夹内副本搬回根目录；悬浮窗滑动删除撤销窗口期入待办，清算按 created_at
// 查行存在性自愈（撤回放弃 / 真删搬入）。
//
// 单一 test 分阶段执行（DbHelper._db 静态共享连接，同 db_restore_deleted_
// diary_test 纪律）；SAF 通道用 defaultBinaryMessenger mock 成内存虚拟
// 文件系统（vfs：相对路径 → 字节），persistent_user_dir_access_android
// 插件通道一并 mock（归档竞态补导出走它写根目录 md）。
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shengwuji_app/db_helper.dart';
import 'package:shengwuji_app/utils/diary_markdown_export.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('退场移入全链路：钩子触发/归档移入/竞态补导出/归档区删改标记/真删移入/撤销窗口自愈/取消归档/开关关', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    DbHelper.dbFileName = 'diary_md_exit_move_test.db';
    final dbPath = p.join(
      await databaseFactory.getDatabasesPath(),
      DbHelper.dbFileName,
    );
    await databaseFactory.deleteDatabase(dbPath);
    final dbHelper = DbHelper();
    final dbClient = await dbHelper.db;

    // ── 内存虚拟文件系统 + 通道 mock ──
    final vfs = <String, Uint8List>{};
    Uint8List bytesOf(String s) => Uint8List.fromList(utf8.encode(s));
    String textOf(String path) => utf8.decode(vfs[path]!);

    TestWidgetsFlutterBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.shengwuji.app/app'),
          (call) async {
            final path = call.arguments['path'] as String?;
            switch (call.method) {
              case 'safReadText':
                return vfs.containsKey(path) ? utf8.decode(vfs[path]!) : null;
              case 'safWrite':
                vfs[path!] = (call.arguments['data'] as Uint8List);
                return true;
              case 'safDelete':
                return vfs.remove(path) != null || true; // 不存在=幂等 true
              case 'safReadBinary':
                return vfs[path];
            }
            return null;
          },
        );
    // 插件通道（归档竞态补导出写根目录 md 用）：writeFile 落 vfs，其余 null
    TestWidgetsFlutterBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('persistent_user_dir_access_android'),
          (call) async {
            if (call.method == 'writeFile') {
              vfs[call.arguments['name'] as String] =
                  call.arguments['data'] as Uint8List;
              return true;
            }
            return null;
          },
        );

    // 开关全开 + 目录已选；.obsidian/app.json 读不到 → 录音走兜底目录
    SharedPreferences.setMockInitialValues({
      'flutter.${DiaryMarkdownExporter.exportDirPrefKey}': 'content://tree/x',
      'flutter.${DiaryMarkdownExporter.audioExportPrefKey}': true,
    });
    final prefs = await SharedPreferences.getInstance();
    const rootMd1 = '日记_2026-11-09_09-00-00.md';
    const wav1 = '声物记附件/录音/diary_20261109_090000.wav';
    const img1 = '声物记附件/图片/abcdef12_whatever.png';
    const img2Name = '12345678_missing.png';
    const c1 = '2026-11-09T09:00:00.000';
    const c2 = '2026-11-09T12:00:00.000';
    const c3 = '2026-11-09T13:00:00.000';
    const c4 = '2026-11-09T14:00:00.000';
    // 新命名（2026-11-10 起）：日期到天 + 正文前 4 字（「笔记二」只有 3 个字）
    const md2 = '日记_2026-11-09_笔记二.md';

    // ---- 0. DbHelper 钩子接线：归档/恢复/删除各触发一次 ----
    var archivedHook = 0, unarchivedHook = 0, deletedHook = 0;
    DbHelper.onDiaryArchived = (_) => archivedHook++;
    DbHelper.onDiaryUnarchived = (_) => unarchivedHook++;
    DbHelper.onDiaryDeleted = (_, {required deleteLinkedCalendarEvent}) =>
        deletedHook++;
    await dbClient.insert('diary', {
      'content': '钩子接线行',
      'created_at': c1,
      'sync_uuid': 'u-hook',
    });
    final hookRowId =
        (await dbClient.query(
              'diary',
              columns: ['id'],
              where: 'created_at = ?',
              whereArgs: [c1],
            )).first['id']
            as int;
    await dbHelper.archiveDiary(hookRowId);
    await dbHelper.restoreDiary(hookRowId);
    await dbHelper.deleteDiary(hookRowId);
    expect(archivedHook, 1);
    expect(unarchivedHook, 1);
    expect(deletedHook, 1);

    // ---- 1. 开关关：退场不动 Obsidian ----
    await prefs.setBool(DiaryMarkdownExporter.exitMovePrefKey, false);
    vfs[rootMd1] = bytesOf(
      DiaryMarkdownExporter.buildMarkdown(
        {'id': 1, 'content': '笔记一', 'created_at': c1},
        audioLink: wav1, // 带录音链接，验证搬移后改写为夹内裸文件名
        imageLinks: [img1], // 带图片链接，同上
      ),
    );
    vfs[wav1] = bytesOf('WAVDATA');
    await DiaryMarkdownExporter.onDiaryDeleted({
      'is_archived': 0,
      'created_at': c1,
      'audio_path': '/x/diary_20261109_090000.wav',
    }, deleteLinkedCalendarEvent: true);
    expect(vfs.containsKey(rootMd1), true);
    expect(vfs.containsKey(wav1), true);
    expect(
      prefs.getStringList(DiaryMarkdownExporter.exitPendingPrefKey) ?? [],
      isEmpty,
    );
    await prefs.setBool(DiaryMarkdownExporter.exitMovePrefKey, true);

    // ---- 2. 归档即移入：根目录 md+录音+图片 → 夹内 + 已归档标记 ----
    await dbClient.insert('diary_images', {
      'note_uuid': 'u-1',
      'device_id': 'd1',
      'sha256':
          'abcdef1234567890abcdef1234567890abcdef1234567890abcdef1234567890',
      'image_path': '/tmp/whatever.png',
      'position': 0,
    });
    vfs[img1] = bytesOf('PNG1');
    await dbClient.insert('diary', {
      'content': '笔记一',
      'created_at': c1,
      'audio_path': '/x/diary_20261109_090000.wav',
      'exported_at': '2026-11-09T09:01:00.000',
      'is_archived': 1,
      'sync_uuid': 'u-1',
    });
    final row1Id =
        (await dbClient.query(
              'diary',
              columns: ['id'],
              where: 'created_at = ?',
              whereArgs: [c1],
            )).first['id']
            as int;
    await DiaryMarkdownExporter.onDiaryArchived(row1Id);
    expect(vfs.containsKey(rootMd1), false); // 根目录已搬走
    expect(vfs.containsKey(wav1), false); // 附件目录已搬走
    final folderMd1 = '声物记归档/$rootMd1';
    expect(vfs.containsKey(folderMd1), true);
    expect(textOf(folderMd1), contains('声物记: 已归档'));
    expect(textOf(folderMd1), contains('笔记一'));
    expect(textOf(folderMd1), contains('🔊 [录音](diary_20261109_090000.wav)'));
    expect(textOf(folderMd1), contains('![图片](abcdef12_whatever.png)'));
    expect(vfs['声物记归档/diary_20261109_090000.wav'], bytesOf('WAVDATA'));
    expect(vfs.containsKey(img1), false); // 图片已随迁
    expect(vfs['声物记归档/abcdef12_whatever.png'], bytesOf('PNG1'));

    // ---- 2b. 归档竞态补导出：刚保存就归档、从未导出 → 单行补导出再移入 ----
    // （图片本机文件不存在 → 复制跳过、md 不带图片段；夹内图片由阶段 6 搬回验证）
    await dbClient.insert('diary_images', {
      'note_uuid': 'u-2',
      'device_id': 'd1',
      'sha256':
          '1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef',
      'image_path': '/tmp/missing.png',
      'position': 0,
    });
    await dbClient.insert('diary', {
      'content': '笔记二',
      'created_at': c2,
      'is_archived': 1, // 归档先落库（archiveDiary 先 update 后触发钩子）
      'sync_uuid': 'u-2',
    });
    final row2Id =
        (await dbClient.query(
              'diary',
              columns: ['id'],
              where: 'created_at = ?',
              whereArgs: [c2],
            )).first['id']
            as int;
    await DiaryMarkdownExporter.onDiaryArchived(row2Id);
    expect(vfs.containsKey('声物记归档/$md2'), true);
    expect(textOf('声物记归档/$md2'), contains('声物记: 已归档'));
    expect(textOf('声物记归档/$md2'), contains('笔记二'));
    expect(
      (await dbHelper.getDiaryById(row2Id))!['exported_at'],
      isNotNull,
    ); // 补导出后标记已导
    expect(
      (await dbHelper.getDiaryById(row2Id))!['md_file_name'],
      md2,
    ); // 实际文件名落库（退场搬移按它找文件）

    // ---- 3. 归档区删除：夹内原位改标记（已归档 → 已删除），不新搬 ----
    await DiaryMarkdownExporter.onDiaryDeleted({
      'is_archived': 1,
      'created_at': c1,
      'audio_path': '/x/diary_20261109_090000.wav',
    }, deleteLinkedCalendarEvent: true);
    expect(textOf(folderMd1), contains('声物记: 已删除'));
    expect(textOf(folderMd1), isNot(contains('已归档')));
    expect(vfs['声物记归档/diary_20261109_090000.wav'], isNotNull); // 录音原位保留

    // ---- 4. 活跃区直接删：根目录 md+录音+图片搬进夹子 + 已删除标记 ----
    const rootMd3 = '日记_2026-11-09_13-00-00.md';
    const wav3 = '声物记附件/录音/diary_20261109_130000.wav';
    const img3 = '声物记附件/图片/11111111_pic.png';
    await dbClient.insert('diary_images', {
      'note_uuid': 'u-3',
      'device_id': 'd1',
      'sha256':
          '1111111100000000111111110000000011111111000000001111111100000000',
      'image_path': '/tmp/pic.png',
      'position': 0,
    });
    vfs[rootMd3] = bytesOf(
      DiaryMarkdownExporter.buildMarkdown(
        {'id': 3, 'content': '笔记三', 'created_at': c3},
        audioLink: wav3,
        imageLinks: [img3],
      ),
    );
    vfs[wav3] = bytesOf('WAV3');
    vfs[img3] = bytesOf('PNG3');
    await DiaryMarkdownExporter.onDiaryDeleted({
      'is_archived': 0,
      'created_at': c3,
      'audio_path': '/x/diary_20261109_130000.wav',
      'sync_uuid': 'u-3',
    }, deleteLinkedCalendarEvent: true);
    expect(vfs.containsKey(rootMd3), false);
    expect(vfs.containsKey(wav3), false);
    expect(vfs.containsKey(img3), false);
    expect(
      textOf('声物记归档/$rootMd3'),
      allOf(
        contains('声物记: 已删除'),
        contains('笔记三'),
        contains('🔊 [录音](diary_20261109_130000.wav)'),
        contains('![图片](11111111_pic.png)'),
      ),
    );

    // ---- 4b. 库里有文件名 → 按它搬（正文后来改过也不影响找文件）----
    const c5 = '2026-11-09T15:00:00.000';
    const storedMd = '日记_2026-11-09_原始开头.md';
    vfs[storedMd] = bytesOf(
      DiaryMarkdownExporter.buildMarkdown({
        'id': 9,
        'content': '改过的正文已经完全不同',
        'created_at': c5,
      }),
    );
    await DiaryMarkdownExporter.onDiaryDeleted({
      'is_archived': 0,
      'created_at': c5,
      'audio_path': '',
      'md_file_name': storedMd,
    }, deleteLinkedCalendarEvent: true);
    expect(vfs.containsKey(storedMd), false);
    expect(
      textOf('声物记归档/$storedMd'),
      allOf(contains('声物记: 已删除'), contains('改过的正文已经完全不同')),
    );

    // ---- 5. 撤销窗口期：只入待办不动文件；去重 ----
    await DiaryMarkdownExporter.onDiaryDeleted({
      'is_archived': 0,
      'created_at': c4,
      'audio_path': '',
    }, deleteLinkedCalendarEvent: false);
    final pending = prefs.getStringList(
      DiaryMarkdownExporter.exitPendingPrefKey,
    )!;
    expect(pending, hasLength(1));
    await DiaryMarkdownExporter.enqueuePending(prefs, {'c': c4, 'a': '/o.wav'});
    expect(
      prefs.getStringList(DiaryMarkdownExporter.exitPendingPrefKey),
      hasLength(1),
    ); // 同 created_at 去重

    // ---- 5b. 自愈-撤回：行还在（created_at 相同）→ 放弃 ----
    await dbClient.insert('diary', {
      'content': '撤回恢复的行',
      'created_at': c4,
      'sync_uuid': 'u-restore',
    });
    await DiaryMarkdownExporter.processPending();
    expect(
      prefs.getStringList(DiaryMarkdownExporter.exitPendingPrefKey) ?? [],
      isEmpty,
    );
    expect(vfs.containsKey('声物记归档/日记_2026-11-09_14-00-00.md'), false);

    // ---- 5c. 自愈-真删：行没了 → 搬进夹子（没导出过=无事可做也清掉条目）----
    await dbClient.delete('diary', where: 'created_at = ?', whereArgs: [c4]);
    await DiaryMarkdownExporter.enqueuePending(prefs, {'c': c4, 'a': ''});
    await DiaryMarkdownExporter.processPending();
    expect(
      prefs.getStringList(DiaryMarkdownExporter.exitPendingPrefKey) ?? [],
      isEmpty,
    );

    // ---- 6. 取消归档：夹内副本搬回根目录（去标记+图片搬回附件目录）+ 夹内副本清掉 ----
    vfs['声物记归档/$img2Name'] = bytesOf('PNG2');
    await DiaryMarkdownExporter.onDiaryUnarchived(row2Id);
    expect(vfs.containsKey(md2), true); // 回根目录
    expect(textOf(md2), contains('笔记二'));
    expect(textOf(md2), isNot(contains('声物记: '))); // 标记已去
    expect(vfs.containsKey('声物记归档/$md2'), false); // 夹内副本清掉
    expect(vfs['声物记附件/图片/$img2Name'], bytesOf('PNG2')); // 图片搬回附件目录
    expect(vfs.containsKey('声物记归档/$img2Name'), false);
  });
}
