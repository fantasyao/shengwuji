// 数据库 v19→v20 升级回归测试（在线识别升级链路 4 列：
// asr_source / asr_pending / asr_attempts / local_text）。
//
// 用 sqflite_common_ffi 复刻用户升级路径：v19 旧 schema（有 updated_at、
// 无 asr_* 列）建库写数据 → 生产 DbHelper 真实打开 → 断言列就位、
// 在线升级 5 个 DB 方法语义正确（打标记不 bump updated_at、替换才 bump）。
//
// ⚠️ 独立库文件名：sqflite_common_ffi 的库文件是磁盘上共享的真实文件，
// 与其他 db_*_test 并行跑会撞锁（同 db_upgrade_v19_test 头注释）。
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shengwuji_app/db_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('v19 旧库升级 v20：asr_* / local_text 列就位 + 升级方法语义', () async {
    DbHelper.dbFileName = 'items_upgrade_v20_test.db';
    final dbPath = p.join(
      await databaseFactory.getDatabasesPath(),
      DbHelper.dbFileName,
    );
    await databaseFactory.deleteDatabase(dbPath);
    SharedPreferences.setMockInitialValues({});

    // ---- 1. 复刻 v19 旧库：diary 有 updated_at，无 asr_* / local_text ----
    final oldDb = await databaseFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 19,
        onCreate: (db, version) async {
          await db.execute(
            "CREATE TABLE items(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, location TEXT, sync_uuid TEXT)",
          );
          await db.execute(
            "CREATE TABLE diary(id INTEGER PRIMARY KEY AUTOINCREMENT, content TEXT, created_at TEXT, audio_path TEXT, duration INTEGER, is_archived INTEGER DEFAULT 0, exported_at TEXT, tag TEXT, sync_uuid TEXT, is_locked INTEGER DEFAULT 0, sort_order INTEGER, image_path TEXT, updated_at INTEGER)",
          );
          await db.execute(
            "CREATE TABLE sync_deleted(uuid TEXT PRIMARY KEY, kind TEXT NOT NULL, deleted_at TEXT NOT NULL)",
          );
          await db.execute(
            "CREATE TABLE diary_images(id INTEGER PRIMARY KEY AUTOINCREMENT, note_uuid TEXT NOT NULL, device_id TEXT NOT NULL, sha256 TEXT NOT NULL, image_path TEXT, remote_name TEXT, position INTEGER NOT NULL DEFAULT 0, byte_size INTEGER, created_at TEXT)",
          );
          await db.execute(
            "CREATE TABLE sync_note_meta(sync_uuid TEXT PRIMARY KEY, base_hash TEXT NOT NULL, rev INTEGER NOT NULL, tags_json TEXT, attachments_json TEXT, extras_json TEXT, synced_at INTEGER)",
          );
        },
      ),
    );
    await oldDb.insert('diary', {
      'content': 'v19 旧日记',
      'created_at': '2026-11-01T11:00:00.000',
      'is_archived': 0,
      'sync_uuid': 'uuid-v19-1',
      'updated_at': 1760000000000,
    });
    await oldDb.close();

    // ---- 2. 生产 DbHelper 真实打开：触发 v19→v20 升级 ----
    final dbHelper = DbHelper();
    final db = await dbHelper.db;

    // ---- 3. schema 就位（含首开自愈路径兜底） ----
    final cols = await db.rawQuery('PRAGMA table_info(diary)');
    for (final name in [
      'asr_source',
      'asr_pending',
      'asr_attempts',
      'local_text',
    ]) {
      expect(cols.any((c) => c['name'] == name), isTrue, reason: '缺 $name 列');
    }

    // ---- 4. 打标记：pending=1 + local_text 落位，且不动 updated_at
    //         （内部状态不是用户编辑，不应触发云同步 LWW） ----
    final r0 = (await db.query(
      'diary',
      where: "sync_uuid = 'uuid-v19-1'",
    )).single;
    final id = r0['id'] as int;
    final updatedAt0 = r0['updated_at'] as int;
    await dbHelper.markDiaryPendingOnline(id, '本地识别文本');
    final r1 = (await db.query(
      'diary',
      where: 'id = ?',
      whereArgs: [id],
    )).single;
    expect(r1['asr_pending'], 1);
    expect(r1['local_text'], '本地识别文本');
    expect(r1['asr_attempts'], 0);
    expect(r1['asr_source'], 0);
    expect(r1['updated_at'], updatedAt0, reason: '打标记不 bump updated_at');

    // ---- 5. 补跑队列查询：pending + 有音频 + 未超上限 ----
    final pending = await dbHelper.getDiariesPendingOnline();
    expect(pending, hasLength(0), reason: '该行无 audio_path，不进队列');
    await db.update(
      'diary',
      {'audio_path': '/tmp/x.wav'},
      where: 'id = ?',
      whereArgs: [id],
    );
    expect(await dbHelper.getDiariesPendingOnline(), hasLength(1));

    // ---- 6. 失败计数：attempts+1、pending 保持、updated_at 不动 ----
    await dbHelper.bumpDiaryOnlineAttempts(id);
    final r2 = (await db.query(
      'diary',
      where: 'id = ?',
      whereArgs: [id],
    )).single;
    expect(r2['asr_attempts'], 1);
    expect(r2['asr_pending'], 1);
    expect(r2['updated_at'], updatedAt0);

    // ---- 7. 清标记：只动 pending，content/asr_source 不变 ----
    await dbHelper.clearDiaryPendingOnline(id);
    final r3 = (await db.query(
      'diary',
      where: 'id = ?',
      whereArgs: [id],
    )).single;
    expect(r3['asr_pending'], 0);
    expect(r3['content'], 'v19 旧日记');
    expect(r3['updated_at'], updatedAt0);

    // ---- 8. 在线结果落库：content 替换 + source=1 + updated_at bump ----
    await dbHelper.applyDiaryOnlineResult(id, '在线识别文本');
    final r4 = (await db.query(
      'diary',
      where: 'id = ?',
      whereArgs: [id],
    )).single;
    expect(r4['content'], '在线识别文本');
    expect(r4['asr_source'], 1);
    expect(r4['asr_pending'], 0);
    expect(r4['updated_at'] as int, greaterThan(updatedAt0));

    await db.close();
  });
}
