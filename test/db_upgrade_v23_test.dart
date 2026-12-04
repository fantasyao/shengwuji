// 数据库 v22→v23 升级回归测试（diary.md_file_name Markdown 导出文件名列）。
//
// 用 sqflite_common_ffi 复刻升级路径：v22 旧 schema（无 md_file_name）建库
// 写数据 → 生产 DbHelper 真实打开 → 断言列就位 + 导出标记写入/清除文件名。
//
// ⚠️ 独立库文件名：sqflite_common_ffi 的库文件是磁盘上共享的真实文件，
// 与其他 db_*_test 并行跑会撞锁（同 db_upgrade_v21_test 头注释）。
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shengwuji_app/db_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('v22 旧库升级 v23：md_file_name 列就位 + 导出标记写入文件名', () async {
    DbHelper.dbFileName = 'diary_upgrade_v23_test.db';
    final dbPath = p.join(
      await databaseFactory.getDatabasesPath(),
      DbHelper.dbFileName,
    );
    await databaseFactory.deleteDatabase(dbPath);
    SharedPreferences.setMockInitialValues({});

    // ---- 1. 复刻 v22 旧库：diary 无 md_file_name ----
    final oldDb = await databaseFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 22,
        onCreate: (db, version) async {
          await db.execute(
            'CREATE TABLE diary(id INTEGER PRIMARY KEY AUTOINCREMENT, content TEXT, created_at TEXT, audio_path TEXT, duration INTEGER, is_archived INTEGER DEFAULT 0, exported_at TEXT, tag TEXT, sync_uuid TEXT, is_locked INTEGER DEFAULT 0, sort_order INTEGER, image_path TEXT, updated_at INTEGER, asr_source INTEGER DEFAULT 0, asr_pending INTEGER DEFAULT 0, asr_attempts INTEGER DEFAULT 0, local_text TEXT, is_pinned INTEGER DEFAULT 0, calendar_event_id INTEGER)',
          );
        },
      ),
    );
    final id = await oldDb.insert('diary', {
      'content': '买了鸡蛋放在厨房',
      'created_at': '2026-11-09T10:30:00.000',
      'is_archived': 0,
      'sync_uuid': 'uuid-v23',
      'updated_at': 1760000000000,
    });
    await oldDb.close();

    // ---- 2. 生产 DbHelper 真实打开：触发 v22→v23 升级 ----
    final dbHelper = DbHelper();
    final db = await dbHelper.db;

    final cols = await db.rawQuery('PRAGMA table_info(diary)');
    expect(
      cols.any((c) => c['name'] == 'md_file_name'),
      isTrue,
      reason: '缺 md_file_name 列',
    );

    // ---- 3. 导出标记写入文件名（退场搬移按它找文件）----
    const mdName = '日记_2026-11-09_买了鸡蛋.md';
    await dbHelper.markDiaryExported(id, fileName: mdName);
    final marked = (await db.query(
      'diary',
      where: 'id = ?',
      whereArgs: [id],
    )).single;
    expect(marked['md_file_name'], mdName);
    expect(marked['exported_at'], isNotNull);

    // ---- 4. 清导出标记（换目录重导）连文件名一起清 ----
    await dbHelper.clearAllExportState();
    final cleared = (await db.query(
      'diary',
      where: 'id = ?',
      whereArgs: [id],
    )).single;
    expect(cleared['md_file_name'], isNull);
    expect(cleared['exported_at'], isNull);

    await db.close();
  });
}
