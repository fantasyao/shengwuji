// 数据库 v20→v21 升级回归测试（diary.is_pinned 置顶列）。
//
// 用 sqflite_common_ffi 复刻用户升级路径：v20 旧 schema（有 asr_* 列、
// 无 is_pinned）建库写数据 → 生产 DbHelper 真实打开 → 断言列就位 +
// 置顶链路 5 个语义（setDiaryPinned 置顶落置顶区顶部且 bump updated_at /
// 取消置顶落回普通区顶部 / 归档清置顶位 / getDiaries pinnedFirst 排序 /
// 默认不排序——主 App 顺序零变化）。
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

  test('v20 旧库升级 v21：is_pinned 列就位 + 置顶链路语义', () async {
    DbHelper.dbFileName = 'items_upgrade_v21_test.db';
    final dbPath = p.join(
      await databaseFactory.getDatabasesPath(),
      DbHelper.dbFileName,
    );
    await databaseFactory.deleteDatabase(dbPath);
    SharedPreferences.setMockInitialValues({});

    // ---- 1. 复刻 v20 旧库：diary 有 asr_* / local_text，无 is_pinned ----
    final oldDb = await databaseFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 20,
        onCreate: (db, version) async {
          await db.execute(
            "CREATE TABLE items(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, location TEXT, sync_uuid TEXT)",
          );
          await db.execute(
            "CREATE TABLE diary(id INTEGER PRIMARY KEY AUTOINCREMENT, content TEXT, created_at TEXT, audio_path TEXT, duration INTEGER, is_archived INTEGER DEFAULT 0, exported_at TEXT, tag TEXT, sync_uuid TEXT, is_locked INTEGER DEFAULT 0, sort_order INTEGER, image_path TEXT, updated_at INTEGER, asr_source INTEGER DEFAULT 0, asr_pending INTEGER DEFAULT 0, asr_attempts INTEGER DEFAULT 0, local_text TEXT)",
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
    Future<int> insertDiary(String content, String createdAt) =>
        oldDb.insert('diary', {
          'content': content,
          'created_at': createdAt,
          'is_archived': 0,
          'sync_uuid': 'uuid-$content',
          'updated_at': 1760000000000,
        });
    final idA = await insertDiary('A', '2026-11-01T11:00:00.000');
    final idB = await insertDiary('B', '2026-11-02T11:00:00.000');
    final idC = await insertDiary('C', '2026-11-03T11:00:00.000');
    await oldDb.close();

    // ---- 2. 生产 DbHelper 真实打开：触发 v20→v21 升级 ----
    final dbHelper = DbHelper();
    final db = await dbHelper.db;

    // ---- 3. schema 就位（含首开自愈路径兜底） ----
    final cols = await db.rawQuery('PRAGMA table_info(diary)');
    expect(
      cols.any((c) => c['name'] == 'is_pinned'),
      isTrue,
      reason: '缺 is_pinned 列',
    );

    // ---- 4. 升级后默认顺序不变（主 App/Web 共用默认查询，不跟随置顶）----
    final defaultOrder = await dbHelper.getDiaries();
    expect(defaultOrder.map((r) => r['content']), ['C', 'B', 'A']);

    // ---- 5. 置顶 B：落置顶区顶部 + bump updated_at（用户内容状态，归档同款）----
    final updatedB0 =
        (await db.query(
              'diary',
              where: 'id = ?',
              whereArgs: [idB],
            )).single['updated_at']
            as int;
    await dbHelper.setDiaryPinned(idB, true);
    final pinnedOrder = await dbHelper.getDiaries(pinnedFirst: true);
    expect(pinnedOrder.map((r) => r['content']), ['B', 'C', 'A']);
    final rowB = (await db.query(
      'diary',
      where: 'id = ?',
      whereArgs: [idB],
    )).single;
    expect(rowB['is_pinned'], 1);
    expect(rowB['updated_at'] as int, greaterThan(updatedB0));

    // ---- 6. 再置顶 A：A 更新（时间更近）也落置顶区顶部，B 退居第二 ----
    await dbHelper.setDiaryPinned(idA, true);
    final twoPinned = await dbHelper.getDiaries(pinnedFirst: true);
    expect(twoPinned.map((r) => r['content']), ['A', 'B', 'C']);

    // ---- 7. 取消置顶 A：不动 sort_order，落回普通区由既有排序键决定——
    //         该库从未拖动过（首开回填时间键 A=-1、B=-2、C=-3，后置顶改写
    //         B=0、A=-1），A 带着时间键落回原时间位置（C=-3 比它更小在前）。
    //         整区重排过的库同操作会落普通区顶部（见 DbHelper.setDiaryPinned 注释）
    await dbHelper.setDiaryPinned(idA, false);
    final afterUnpin = await dbHelper.getDiaries(pinnedFirst: true);
    expect(afterUnpin.map((r) => r['content']), ['B', 'C', 'A']);
    expect((afterUnpin[1]['is_pinned'] as int), 0);

    // ---- 8. 归档清置顶位：置顶的 B 归档后 is_pinned=0，恢复归档不回置顶 ----
    await dbHelper.archiveDiary(idB);
    final rowBArchived = (await db.query(
      'diary',
      where: 'id = ?',
      whereArgs: [idB],
    )).single;
    expect(rowBArchived['is_pinned'], 0);
    await dbHelper.restoreDiary(idB);
    final rowBRestored = (await db.query(
      'diary',
      where: 'id = ?',
      whereArgs: [idB],
    )).single;
    expect(rowBRestored['is_pinned'], 0);

    // ---- 9. 长按拖动整区重排：置顶段在前统一重编号（reorderActiveDiaries
    //         按显示顺序整区重写，无需感知分段）——传入反向顺序，显示序
    //         应精确等于传入序 ----
    final afterRestore = await dbHelper.getDiaries(pinnedFirst: true);
    final activeIds = [
      for (final r in afterRestore)
        if ((r['is_archived'] as int? ?? 0) != 1) r['id'] as int,
    ];
    final reversedContents = [
      for (final r in afterRestore.reversed)
        if ((r['is_archived'] as int? ?? 0) != 1) r['content'] as String,
    ];
    await dbHelper.reorderActiveDiaries(activeIds.reversed.toList());
    final afterReorder = await dbHelper.getDiaries(pinnedFirst: true);
    expect(
      afterReorder.map((r) => r['content']),
      reversedContents,
      reason: '显示顺序整区重写为传入序，置顶段/普通段序列统一重编号',
    );

    await db.close();
  });
}
