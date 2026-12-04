// 日历事件回收联动回归测试（v22：diary.calendar_event_id）。
//
// 单测试串全流程（DbHelper._db 是静态连接缓存，同文件多 test 会复用首个
// 连接，与 db_upgrade_v21_test 单测试模式同理）：v21→v22 升级列就位 →
// setDiaryCalendarEventId 回填与清除语义 → deleteDiary 联动
// deleteCalendarEvent → archiveDiary 联动 completeCalendarEvent →
// 无关联行（存量/同步导入）不触发原生调用。
//
// 原生侧用 mock MethodChannel 断言调用参数（CalendarEventActions.channelName
// 指向测试通道）；DB 用 sqflite_common_ffi 真实升级路径。
//
// ⚠️ 独立库文件名：sqflite_common_ffi 的库文件是磁盘上共享的真实文件，
// 与其他 db_*_test 并行跑会撞锁（同 db_upgrade_v19_test 头注释）。
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shengwuji_app/db_helper.dart';
import 'package:shengwuji_app/utils/calendar_event_actions.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('v22 日历事件关联列：升级就位 + 回填 + 删除/归档联动', () async {
    DbHelper.dbFileName = 'items_calendar_event_sync_test.db';
    final dbPath = p.join(
      await databaseFactory.getDatabasesPath(),
      DbHelper.dbFileName,
    );
    await databaseFactory.deleteDatabase(dbPath);
    SharedPreferences.setMockInitialValues({});

    // mock 原生侧：CalendarEventActions 经此通道调 deleteCalendarEvent /
    // completeCalendarEvent，记录调用供断言
    const testChannel = MethodChannel('test/calendar_events');
    final nativeCalls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger.setMockMethodCallHandler(
      testChannel,
      (call) async {
        nativeCalls.add(call);
        return true;
      },
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger.setMockMethodCallHandler(
        testChannel,
        null,
      );
    });
    CalendarEventActions.channelName = 'test/calendar_events';

    // ---- 1. 复刻 v21 旧库：有 is_pinned，无 calendar_event_id ----
    final oldDb = await databaseFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 21,
        onCreate: (db, version) async {
          await db.execute(
            "CREATE TABLE items(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, location TEXT, sync_uuid TEXT)",
          );
          await db.execute(
            "CREATE TABLE diary(id INTEGER PRIMARY KEY AUTOINCREMENT, content TEXT, created_at TEXT, audio_path TEXT, duration INTEGER, is_archived INTEGER DEFAULT 0, exported_at TEXT, tag TEXT, sync_uuid TEXT, is_locked INTEGER DEFAULT 0, sort_order INTEGER, image_path TEXT, updated_at INTEGER, asr_source INTEGER DEFAULT 0, asr_pending INTEGER DEFAULT 0, asr_attempts INTEGER DEFAULT 0, local_text TEXT, is_pinned INTEGER DEFAULT 0)",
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
      'content': '存量便签',
      'created_at': '2026-11-01T11:00:00.000',
      'is_archived': 0,
      'sync_uuid': 'uuid-legacy',
      'updated_at': 1760000000000,
    });
    await oldDb.close();

    // ---- 2. 生产 DbHelper 真实打开：触发 v21→v22 升级 ----
    final dbHelper = DbHelper();
    final db = await dbHelper.db;
    final cols = await db.rawQuery('PRAGMA table_info(diary)');
    expect(
      cols.any((c) => c['name'] == 'calendar_event_id'),
      isTrue,
      reason: '缺 calendar_event_id 列',
    );
    // 存量行恒 NULL：无关联即删除/归档时静默跳过联动
    expect(
      (await db.query('diary', limit: 1)).single['calendar_event_id'],
      isNull,
    );

    // ---- 3. 回填语义：写入 eventId，不 bump updated_at（设备本地元数据，
    //         不参与云同步，bump 只会制造同步抖动）----
    final idWith = await dbHelper.insertDiary('明天三点开会');
    final updatedBefore =
        (await db.query('diary', where: 'id = ?', whereArgs: [idWith]))
            .single['updated_at'] as int;
    await dbHelper.setDiaryCalendarEventId(idWith, 12345);
    expect(
      (await dbHelper.getDiaryById(idWith))!['calendar_event_id'],
      12345,
    );
    expect(
      (await db.query('diary', where: 'id = ?', whereArgs: [idWith]))
          .single['updated_at'] as int,
      updatedBefore,
      reason: '本地元数据不 bump updated_at',
    );

    // ---- 4. 删除联动：deleteDiary → 原生 deleteCalendarEvent 带上事件 id，
    //         数据库行照常删 ----
    await dbHelper.deleteDiary(idWith);
    expect(nativeCalls.map((c) => c.method), ['deleteCalendarEvent']);
    expect(nativeCalls.single.arguments, {'eventId': 12345});
    expect(await dbHelper.getDiaryById(idWith), isNull);

    // ---- 5. 归档联动：archiveDiary → completeCalendarEvent（事件保留转
    //         已完成）；归档不清关联——恢复归档后事件关联仍指向日历里的
    //         已完成事件 ----
    final idArchive = await dbHelper.insertDiary('归档联动便签');
    await dbHelper.setDiaryCalendarEventId(idArchive, 888);
    await dbHelper.archiveDiary(idArchive);
    expect(
      (await dbHelper.getDiaryById(idArchive))!['calendar_event_id'],
      888,
    );
    expect(
      nativeCalls.map((c) => c.method),
      ['deleteCalendarEvent', 'completeCalendarEvent'],
    );
    expect(nativeCalls.last.arguments, {'eventId': 888});

    // ---- 6. 无关联行（存量/同步导入）：删除与归档都不发原生调用 ----
    final idLegacy = await dbHelper.insertDiary('无关联便签');
    await dbHelper.archiveDiary(idLegacy);
    await dbHelper.deleteDiary(idLegacy);
    expect(
      nativeCalls.map((c) => c.method),
      ['deleteCalendarEvent', 'completeCalendarEvent'],
      reason: '无 calendar_event_id 的行静默跳过联动',
    );

    await db.close();
  });
}
