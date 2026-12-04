import 'app_logger.dart';
import 'dart:async';
import 'dart:convert';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'package:path/path.dart';
import 'correction/context_learner.dart';
import 'correction/pair_context.dart';
import 'utils/calendar_event_actions.dart';
import 'utils/cloud_sync_data_version.dart';
import 'utils/correction_learner.dart';
import 'utils/diary_sync_bridge.dart';
import 'utils/diary_tag.dart';

class DbHelper {
  static Database? _db;

  static void Function()? onDiaryContentChanged;

  static void Function(
    Map<String, dynamic> row, {
    required bool deleteLinkedCalendarEvent,
  })?
  onDiaryDeleted;

  static void Function(int id)? onDiaryArchived;
  static void Function(int id)? onDiaryUnarchived;

  static void _notifyContentChanged() {
    try {
      onDiaryContentChanged?.call();
    } catch (e) {
      log("onDiaryContentChanged 钩子异常（不影响写库）: $e");
    }
  }

  static void _notifyDiaryDeleted(
    Map<String, dynamic> row, {
    required bool deleteLinkedCalendarEvent,
  }) {
    try {
      onDiaryDeleted?.call(
        row,
        deleteLinkedCalendarEvent: deleteLinkedCalendarEvent,
      );
    } catch (e) {
      log("onDiaryDeleted 钩子异常（不影响删库）: $e");
    }
  }

  static void _notifyDiaryArchived(int id) {
    try {
      onDiaryArchived?.call(id);
    } catch (e) {
      log("onDiaryArchived 钩子异常（不影响归档）: $e");
    }
  }

  static void _notifyDiaryUnarchived(int id) {
    try {
      onDiaryUnarchived?.call(id);
    } catch (e) {
      log("onDiaryUnarchived 钩子异常（不影响恢复）: $e");
    }
  }

  static const String _diaryImagesTableSql = '''
CREATE TABLE IF NOT EXISTS diary_images(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  note_uuid TEXT NOT NULL,
  device_id TEXT NOT NULL,
  sha256 TEXT NOT NULL,
  image_path TEXT,
  remote_name TEXT,
  mime_type TEXT,
  byte_size INTEGER,
  position INTEGER NOT NULL DEFAULT 0,
  updated_at TEXT,
  UNIQUE(note_uuid, device_id, sha256)
)''';

  static const String _syncNoteMetaTableSql = '''
CREATE TABLE IF NOT EXISTS sync_note_meta(
  note_uuid TEXT PRIMARY KEY,
  base_hash TEXT,
  rev INTEGER NOT NULL DEFAULT 1,
  tags_json TEXT,
  attachments_json TEXT,
  extras_json TEXT
)''';

  static const List<({String name, String sql})> _coreTables = [
    (
      name: 'items',
      sql:
          'CREATE TABLE IF NOT EXISTS items(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, location TEXT, sync_uuid TEXT)',
    ),
    (
      name: 'diary',
      sql:
          'CREATE TABLE IF NOT EXISTS diary(id INTEGER PRIMARY KEY AUTOINCREMENT, content TEXT, created_at TEXT, audio_path TEXT, duration INTEGER, is_archived INTEGER DEFAULT 0, archived_at INTEGER, exported_at TEXT, tag TEXT, sync_uuid TEXT, is_locked INTEGER DEFAULT 0, sort_order INTEGER, image_path TEXT, updated_at INTEGER, asr_source INTEGER DEFAULT 0, asr_pending INTEGER DEFAULT 0, asr_attempts INTEGER DEFAULT 0, local_text TEXT, is_pinned INTEGER DEFAULT 0, calendar_event_id INTEGER, md_file_name TEXT)',
    ),
    (
      name: 'dismissed_splits',
      sql:
          'CREATE TABLE IF NOT EXISTS dismissed_splits(id INTEGER PRIMARY KEY AUTOINCREMENT, content TEXT NOT NULL UNIQUE, created_at TEXT)',
    ),
    (
      name: 'correction_pairs',
      sql:
          'CREATE TABLE IF NOT EXISTS correction_pairs(id INTEGER PRIMARY KEY AUTOINCREMENT, error_text TEXT NOT NULL, corrected_text TEXT NOT NULL, hit_count INTEGER NOT NULL DEFAULT 1, created_at TEXT, last_used_at TEXT, UNIQUE(error_text, corrected_text))',
    ),
    (
      name: 'correction_context_stats',
      sql:
          'CREATE TABLE IF NOT EXISTS correction_context_stats(source_word TEXT NOT NULL, context_word TEXT NOT NULL, count INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(source_word, context_word))',
    ),
    (
      name: 'correction_user_words',
      sql:
          'CREATE TABLE IF NOT EXISTS correction_user_words(word TEXT PRIMARY KEY, frequency INTEGER NOT NULL DEFAULT 0, last_used_at TEXT)',
    ),
    (
      name: 'correction_pair_contexts',
      sql:
          'CREATE TABLE IF NOT EXISTS correction_pair_contexts(error_text TEXT NOT NULL, corrected_text TEXT NOT NULL, left_context TEXT NOT NULL DEFAULT \'\', right_context TEXT NOT NULL DEFAULT \'\', hit_count INTEGER NOT NULL DEFAULT 1, PRIMARY KEY(error_text, corrected_text, left_context, right_context))',
    ),
    (
      name: 'sync_deleted',
      sql:
          'CREATE TABLE IF NOT EXISTS sync_deleted(uuid TEXT PRIMARY KEY, kind TEXT NOT NULL, deleted_at TEXT NOT NULL)',
    ),
    (name: 'diary_images', sql: _diaryImagesTableSql),
    (name: 'sync_note_meta', sql: _syncNoteMetaTableSql),
  ];

  static String dbFileName = 'items.db';

  static Future<Database>? _opening;

  Future<Database> get db {
    final cached = _db;
    if (cached != null) return Future.value(cached);
    return _opening ??= _openDbOnce();
  }

  Future<Database> _openDbOnce() async {
    try {
      final dbClient = await _openWithRetry();
      _db = dbClient;
      var rebuiltCoreTables = false;
      try {
        rebuiltCoreTables = await _ensureCoreTables(dbClient);
      } catch (e) {
        log("[DbHelper] ⚠️ 缺表自愈失败（读写将不可用，重启重试）：$e");
      }
      if (rebuiltCoreTables) {
        try {
          await _seedTutorialDiaries(dbClient);
          log("[DbHelper] 缺表自愈后补回内置说明卡片");
        } catch (e) {
          log("[DbHelper] ⚠️ 缺表自愈后补说明卡片失败：$e");
        }
      }
      try {
        await _ensureSyncSchema(dbClient);
      } catch (e) {
        log("[DbHelper] ⚠️ sync 表结构自愈失败（写入将不可用，重启重试）：$e");
      }
      try {
        await _ensureSortOrderSchema(dbClient);
      } catch (e) {
        log("[DbHelper] ⚠️ sort_order 表结构自愈失败（排序将退回纯时间序，重启重试）：$e");
      }
      try {
        await _ensureDiaryImagesSchema(dbClient);
      } catch (e) {
        log("[DbHelper] ⚠️ diary_images 表结构自愈失败（多图同步不可用，重启重试）：$e");
      }
      try {
        await _ensureV19Schema(dbClient);
      } catch (e) {
        log("[DbHelper] ⚠️ v2 同步表结构自愈失败（编辑同步不可用，重启重试）：$e");
      }
      try {
        await _ensureV20Schema(dbClient);
      } catch (e) {
        log("[DbHelper] ⚠️ 在线识别表结构自愈失败（在线升级不可用，本地识别不受影响）：$e");
      }
      try {
        await _ensurePinnedSchema(dbClient);
      } catch (e) {
        log("[DbHelper] ⚠️ 置顶列表结构自愈失败（置顶不可用，重启重试）：$e");
      }
      try {
        await _ensureCalendarEventIdSchema(dbClient);
      } catch (e) {
        log("[DbHelper] ⚠️ 日历事件关联列表结构自愈失败（联动不可用，重启重试）：$e");
      }
      try {
        await _ensureMdFileNameSchema(dbClient);
      } catch (e) {
        log("[DbHelper] ⚠️ Markdown 文件名表结构自愈失败（退场搬移可能找不回 md，重启重试）：$e");
      }
      try {
        await _ensureArchivedAtSchema(dbClient);
      } catch (e) {
        log("[DbHelper] ⚠️ 归档时间表结构自愈失败（按归档时间排序不可用，重启重试）：$e");
      }
      try {
        final backfilled = await _backfillSyncUuids(dbClient);
        if (backfilled > 0) {
          log("[DbHelper] 首开后补生成 $backfilled 条 sync_uuid");
        }
      } catch (e) {
        log("[DbHelper] sync_uuid 回填失败（下次启动/同步前重试）：$e");
      }
      try {
        final backfilled = await _backfillSortOrder(dbClient);
        if (backfilled > 0) {
          log("[DbHelper] 首开后回填 $backfilled 条活跃日记 sort_order");
        }
      } catch (e) {
        log("[DbHelper] sort_order 回填失败（下次启动重试）：$e");
      }
      try {
        final backfilled = await _backfillDiaryUpdatedAt(dbClient);
        if (backfilled > 0) {
          log("[DbHelper] 首开后回填 $backfilled 条日记 updated_at");
        }
      } catch (e) {
        log("[DbHelper] updated_at 回填失败（下次启动重试）：$e");
      }
      return dbClient;
    } catch (e) {
      _opening = null;
      rethrow;
    }
  }

  Future<bool> _ensureCoreTables(Database dbClient) async {
    final rows = await dbClient.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table'",
    );
    final existing = rows.map((r) => r['name']).whereType<String>().toSet();
    final missing = <String>[];
    for (final table in _coreTables) {
      if (existing.contains(table.name)) continue;
      await dbClient.execute(table.sql);
      missing.add(table.name);
    }
    if (missing.isEmpty) return false;
    var version = -1;
    try {
      version = await dbClient.getVersion();
    } catch (_) {}
    log(
      "[DbHelper] 🔧 自愈：库缺表 ${missing.join('/')}"
      "（user_version=$version），已按当前 schema 补齐",
    );
    return missing.contains('diary');
  }

  Future<void> _ensureSyncSchema(Database dbClient) async {
    for (final table in const ['items', 'diary']) {
      final cols = await dbClient.rawQuery('PRAGMA table_info($table)');
      final hasUuid = cols.any((c) => c['name'] == 'sync_uuid');
      if (!hasUuid) {
        await dbClient.execute("ALTER TABLE $table ADD COLUMN sync_uuid TEXT");
        log("[DbHelper] 🔧 自愈：$table 缺 sync_uuid 列（版本号被中断的升级污染），已补列");
      }
    }
    await dbClient.execute(
      "CREATE TABLE IF NOT EXISTS sync_deleted(uuid TEXT PRIMARY KEY, kind TEXT NOT NULL, deleted_at TEXT NOT NULL)",
    );
  }

  Future<void> _ensureSortOrderSchema(Database dbClient) async {
    final cols = await dbClient.rawQuery('PRAGMA table_info(diary)');
    final hasSortOrder = cols.any((c) => c['name'] == 'sort_order');
    if (!hasSortOrder) {
      await dbClient.execute("ALTER TABLE diary ADD COLUMN sort_order INTEGER");
      log("[DbHelper] 🔧 自愈：diary 缺 sort_order 列（版本号被中断的升级污染），已补列");
    }
  }

  Future<void> _ensureDiaryImagesSchema(Database dbClient) async {
    await dbClient.execute(_diaryImagesTableSql);
    await dbClient.execute(
      'CREATE INDEX IF NOT EXISTS idx_diary_images_note '
      'ON diary_images(note_uuid)',
    );
  }

  Future<void> _ensureV19Schema(Database dbClient) async {
    final cols = await dbClient.rawQuery('PRAGMA table_info(diary)');
    if (!cols.any((c) => c['name'] == 'updated_at')) {
      await dbClient.execute('ALTER TABLE diary ADD COLUMN updated_at INTEGER');
      log("[DbHelper] 🔧 自愈：diary 缺 updated_at 列，已补列");
    }
    await dbClient.execute(_syncNoteMetaTableSql);
  }

  Future<void> _ensureV20Schema(Database dbClient) async {
    final cols = await dbClient.rawQuery('PRAGMA table_info(diary)');
    final missing = <String, String>{
      'asr_source': 'INTEGER DEFAULT 0',
      'asr_pending': 'INTEGER DEFAULT 0',
      'asr_attempts': 'INTEGER DEFAULT 0',
      'local_text': 'TEXT',
    }.entries.where((e) => !cols.any((c) => c['name'] == e.key)).toList();
    for (final e in missing) {
      await dbClient.execute(
        'ALTER TABLE diary ADD COLUMN ${e.key} ${e.value}',
      );
      log("[DbHelper] 🔧 自愈：diary 缺 ${e.key} 列，已补列");
    }
  }

  Future<void> _ensurePinnedSchema(Database dbClient) async {
    final cols = await dbClient.rawQuery('PRAGMA table_info(diary)');
    if (!cols.any((c) => c['name'] == 'is_pinned')) {
      await dbClient.execute(
        'ALTER TABLE diary ADD COLUMN is_pinned INTEGER DEFAULT 0',
      );
      log("[DbHelper] 🔧 自愈：diary 缺 is_pinned 列，已补列");
    }
  }

  Future<void> _ensureCalendarEventIdSchema(Database dbClient) async {
    final cols = await dbClient.rawQuery('PRAGMA table_info(diary)');
    if (!cols.any((c) => c['name'] == 'calendar_event_id')) {
      await dbClient.execute(
        'ALTER TABLE diary ADD COLUMN calendar_event_id INTEGER',
      );
      log("[DbHelper] 🔧 自愈：diary 缺 calendar_event_id 列，已补列");
    }
  }

  Future<void> _ensureMdFileNameSchema(Database dbClient) async {
    final cols = await dbClient.rawQuery('PRAGMA table_info(diary)');
    if (!cols.any((c) => c['name'] == 'md_file_name')) {
      await dbClient.execute('ALTER TABLE diary ADD COLUMN md_file_name TEXT');
      log("[DbHelper] 🔧 自愈：diary 缺 md_file_name 列，已补列");
    }
  }

  Future<void> _ensureArchivedAtSchema(Database dbClient) async {
    final cols = await dbClient.rawQuery('PRAGMA table_info(diary)');
    if (!cols.any((c) => c['name'] == 'archived_at')) {
      await dbClient.execute(
        'ALTER TABLE diary ADD COLUMN archived_at INTEGER',
      );
      log("[DbHelper] 🔧 自愈：diary 缺 archived_at 列，已补列");
    }
  }

  Future<int> _backfillDiaryUpdatedAt(Database dbClient) async {
    final rows = await dbClient.query(
      'diary',
      columns: ['id', 'created_at'],
      where: 'updated_at IS NULL',
    );
    if (rows.isEmpty) return 0;
    final batch = dbClient.batch();
    for (final r in rows) {
      final createdAt = r['created_at'] as String?;
      batch.update(
        'diary',
        {'updated_at': _millisOfLocalTime(createdAt)},
        where: 'id = ?',
        whereArgs: [r['id']],
      );
    }
    await batch.commit(noResult: true);
    return rows.length;
  }

  static int _millisOfLocalTime(String? value) {
    if (value == null || value.trim().isEmpty) return 0;
    return DateTime.tryParse(value.trim())?.millisecondsSinceEpoch ?? 0;
  }

  Future<int> _backfillSortOrder(Database dbClient) async {
    final nullRows = await dbClient.query(
      'diary',
      columns: ['id'],
      where: 'is_archived = 0 AND sort_order IS NULL',
      orderBy: 'created_at ASC',
    );
    if (nullRows.isEmpty) return 0;
    final minRow = await dbClient.rawQuery(
      'SELECT MIN(sort_order) AS m FROM diary WHERE is_archived = 0',
    );
    var next = (minRow.first['m'] as int?) ?? 0;
    final batch = dbClient.batch();
    for (final r in nullRows) {
      next -= 1;
      batch.update(
        'diary',
        {'sort_order': next},
        where: 'id = ?',
        whereArgs: [r['id']],
      );
    }
    await batch.commit(noResult: true);
    return nullRows.length;
  }

  Future<int> _nextTopSortOrder(DatabaseExecutor dbClient) async {
    final r = await dbClient.rawQuery(
      'SELECT MIN(sort_order) AS m FROM diary WHERE is_archived = 0',
    );
    return ((r.first['m'] as int?) ?? 1) - 1;
  }

  Future<Database> _openWithRetry() async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await initDb();
      } catch (e) {
        if (attempt >= 3) rethrow;
        log("[DbHelper] 数据库打开失败（第 $attempt 次）：$e，${300 * attempt}ms 后重试");
        await Future<void>.delayed(Duration(milliseconds: 300 * attempt));
      }
    }
  }

  initDb() async {
    String path = join(await getDatabasesPath(), dbFileName);
    return await openDatabase(
      path,
      version: 24,
      onCreate: (db, version) async {
        for (final table in _coreTables) {
          await db.execute(table.sql);
        }
        await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_diary_images_note '
          'ON diary_images(note_uuid)',
        );
        await _seedTutorialDiaries(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 4) {
          await db.execute("ALTER TABLE diary ADD COLUMN duration INTEGER");
        }
        if (oldVersion < 5) {
          await db.execute(
            "ALTER TABLE diary ADD COLUMN is_archived INTEGER DEFAULT 0",
          );
        }
        if (oldVersion < 6) {
          await db.execute("ALTER TABLE diary ADD COLUMN exported_at TEXT");
        }
        if (oldVersion < 7) {
          await db.execute('''
              CREATE TABLE lists(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                title TEXT,
                items_json TEXT,
                category TEXT,
                created_at TEXT
              )
            ''');
        }
        if (oldVersion < 8) {
          try {
            final lists = await db.rawQuery(
              'SELECT * FROM lists ORDER BY created_at',
            );
            int migratedCount = 0;
            for (final row in lists) {
              final title = row['title'] as String? ?? '';
              final itemsJson = row['items_json'] as String? ?? '[]';
              final createdAt =
                  row['created_at'] as String? ??
                  DateTime.now().toIso8601String();

              final List<dynamic> items = jsonDecode(itemsJson);
              final markdownLines = <String>[];
              for (final item in items) {
                final text = item['text'] as String? ?? '';
                final done = item['done'] as bool? ?? false;
                if (done) {
                  markdownLines.add('- [x] $text');
                } else {
                  markdownLines.add('- [ ] $text');
                }
              }

              final content = markdownLines.isNotEmpty
                  ? '$title\n${markdownLines.join('\n')}'
                  : title;

              await db.rawInsert(
                'INSERT INTO diary (content, created_at, audio_path, duration, is_archived, exported_at) VALUES (?, ?, NULL, 0, 0, NULL)',
                [content, createdAt],
              );
              migratedCount++;
            }

            await db.execute('DROP TABLE lists');
            log("数据库迁移 v7→v8：已将 $migratedCount 条清单迁移到日记表，lists 表已删除");
          } catch (e) {
            log("数据库迁移 v7→v8 失败（不阻止升级）：$e");
          }
        }
        if (oldVersion < 9) {
          try {
            await db.execute(
              "CREATE TABLE dismissed_splits(id INTEGER PRIMARY KEY AUTOINCREMENT, content TEXT NOT NULL UNIQUE, created_at TEXT)",
            );
            log("数据库迁移 v8→v9：已创建 dismissed_splits 表");
          } catch (e) {
            log("数据库迁移 v8→v9 失败（不阻止升级）：$e");
          }
        }
        if (oldVersion < 10) {
          try {
            await db.execute("ALTER TABLE diary ADD COLUMN tag TEXT");
            log("数据库迁移 v9→v10：diary 表已添加 tag 标注列");
          } catch (e) {
            log("数据库迁移 v9→v10 失败（不阻止升级）：$e");
          }
        }
        if (oldVersion < 11) {
          try {
            await db.execute(
              "CREATE TABLE correction_pairs(id INTEGER PRIMARY KEY AUTOINCREMENT, error_text TEXT NOT NULL, corrected_text TEXT NOT NULL, hit_count INTEGER NOT NULL DEFAULT 1, created_at TEXT, last_used_at TEXT, UNIQUE(error_text, corrected_text))",
            );
            log("数据库迁移 v10→v11：已创建 correction_pairs 错误-修正表");
          } catch (e) {
            log("数据库迁移 v10→v11 失败（不阻止升级）：$e");
          }
        }
        if (oldVersion < 12) {
          try {
            await db.execute(
              "CREATE TABLE correction_context_stats(source_word TEXT NOT NULL, context_word TEXT NOT NULL, count INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(source_word, context_word))",
            );
            await db.execute(
              "CREATE TABLE correction_user_words(word TEXT PRIMARY KEY, frequency INTEGER NOT NULL DEFAULT 0, last_used_at TEXT)",
            );
            log("数据库迁移 v11→v12：已创建上下文纠错统计表");
          } catch (e) {
            log("数据库迁移 v11→v12 失败（不阻止升级）：$e");
          }
        }
        if (oldVersion < 13) {
          try {
            await db.execute(
              "CREATE TABLE correction_pair_contexts(error_text TEXT NOT NULL, corrected_text TEXT NOT NULL, left_context TEXT NOT NULL DEFAULT '', right_context TEXT NOT NULL DEFAULT '', hit_count INTEGER NOT NULL DEFAULT 1, PRIMARY KEY(error_text, corrected_text, left_context, right_context))",
            );
            log("数据库迁移 v12→v13：已创建修正对语境档案表");
          } catch (e) {
            log("数据库迁移 v12→v13 失败（不阻止升级）：$e");
          }
        }
        if (oldVersion < 14) {
          try {
            await db.execute("ALTER TABLE items ADD COLUMN sync_uuid TEXT");
            await db.execute("ALTER TABLE diary ADD COLUMN sync_uuid TEXT");
            await db.execute(
              "CREATE TABLE IF NOT EXISTS sync_deleted(uuid TEXT PRIMARY KEY, kind TEXT NOT NULL, deleted_at TEXT NOT NULL)",
            );
            log("数据库迁移 v13→v14：sync_uuid 列 + 墓碑表就绪（回填在首开后执行）");
          } catch (e) {
            log("数据库迁移 v13→v14 失败（不阻止升级）：$e");
          }
        }
        if (oldVersion < 15) {
          try {
            await db.execute(
              "ALTER TABLE diary ADD COLUMN is_locked INTEGER DEFAULT 0",
            );
            log("数据库迁移 v14→v15：diary 表已添加 is_locked 锁定列");
          } catch (e) {
            log("数据库迁移 v14→v15 失败（不阻止升级）：$e");
          }
        }
        if (oldVersion < 16) {
          try {
            await db.execute("ALTER TABLE diary ADD COLUMN sort_order INTEGER");
            log("数据库迁移 v15→v16：diary 表已添加 sort_order 排序列（回填在首开后执行）");
          } catch (e) {
            log("数据库迁移 v15→v16 失败（不阻止升级）：$e");
          }
        }
        if (oldVersion < 17) {
          try {
            await db.execute("ALTER TABLE diary ADD COLUMN image_path TEXT");
            log("数据库迁移 v16→v17：diary 表已添加 image_path 截图附件列");
          } catch (e) {
            log("数据库迁移 v16→v17 失败（不阻止升级）：$e");
          }
        }
        if (oldVersion < 18) {
          try {
            await db.execute(_diaryImagesTableSql);
            await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_diary_images_note '
              'ON diary_images(note_uuid)',
            );
            log("数据库迁移 v17→v18：已创建 diary_images 多图附件表");
          } catch (e) {
            log("数据库迁移 v17→v18 失败（不阻止升级）：$e");
          }
        }
        if (oldVersion < 19) {
          try {
            await db.execute('ALTER TABLE diary ADD COLUMN updated_at INTEGER');
            await db.execute(_syncNoteMetaTableSql);
            log("数据库迁移 v18→v19：diary.updated_at + sync_note_meta 就绪（回填在首开后执行）");
          } catch (e) {
            log("数据库迁移 v18→v19 失败（不阻止升级）：$e");
          }
        }
        if (oldVersion < 20) {
          try {
            await _ensureV20Schema(db);
            log("数据库迁移 v19→v20：在线识别 asr_* / local_text 列就绪");
          } catch (e) {
            log("数据库迁移 v19→v20 失败（不阻止升级）：$e");
          }
        }
        if (oldVersion < 21) {
          try {
            await _ensurePinnedSchema(db);
            log("数据库迁移 v20→v21：diary.is_pinned 置顶列就绪");
          } catch (e) {
            log("数据库迁移 v20→v21 失败（不阻止升级）：$e");
          }
        }
        if (oldVersion < 22) {
          try {
            await _ensureCalendarEventIdSchema(db);
            log("数据库迁移 v21→v22：diary.calendar_event_id 日历事件关联列就绪");
          } catch (e) {
            log("数据库迁移 v21→v22 失败（不阻止升级）：$e");
          }
        }
        if (oldVersion < 23) {
          try {
            await _ensureMdFileNameSchema(db);
            log("数据库迁移 v22→v23：diary.md_file_name 导出文件名列就绪");
          } catch (e) {
            log("数据库迁移 v22→v23 失败（不阻止升级）：$e");
          }
        }
        if (oldVersion < 24) {
          try {
            await _ensureArchivedAtSchema(db);
            log("数据库迁移 v23→v24：diary.archived_at 归档时间列就绪");
          } catch (e) {
            log("数据库迁移 v23→v24 失败（不阻止升级）：$e");
          }
        }
      },
    );
  }

  Future<int> _backfillSyncUuids(Database db) async {
    const uuidGen = Uuid();
    int count = 0;
    final batch = db.batch();
    for (final table in const ['items', 'diary']) {
      final rows = await db.query(
        table,
        columns: ['id'],
        where: 'sync_uuid IS NULL',
      );
      for (final r in rows) {
        batch.update(
          table,
          {'sync_uuid': uuidGen.v4()},
          where: 'id = ?',
          whereArgs: [r['id']],
        );
        count++;
      }
    }
    await batch.commit(noResult: true);
    return count;
  }

  Future<void> ensureSyncUuids() async {
    final dbClient = await db;
    final n = await _backfillSyncUuids(dbClient);
    if (n > 0) log("[DbHelper] 云同步前补生成 $n 条 sync_uuid");
  }

  Future<void> _recordSyncTombstone(
    DatabaseExecutor dbClient,
    String uuid,
    String kind,
  ) async {
    await dbClient.insert('sync_deleted', {
      'uuid': uuid,
      'kind': kind,
      'deleted_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<Set<String>> loadSyncTombstones() async {
    final dbClient = await db;
    final rows = await dbClient.query('sync_deleted', columns: ['uuid']);
    return rows.map((r) => r['uuid'] as String).toSet();
  }

  Future<int> restoreDeletedDiary(Map<String, dynamic> row) async {
    final dbClient = await db;
    final uuid = row['sync_uuid'] as String?;
    final newId = await dbClient.insert('diary', {
      'content': row['content'],
      'created_at': row['created_at'],
      'audio_path': row['audio_path'],
      'duration': row['duration'],
      'is_archived': row['is_archived'] ?? 0,
      'archived_at': row['archived_at'],
      'exported_at': row['exported_at'],
      'md_file_name': row['md_file_name'],
      'tag': row['tag'],
      'sync_uuid': uuid,
      'is_locked': row['is_locked'] ?? 0,
      'sort_order': row['sort_order'],
      'image_path': row['image_path'],
      'calendar_event_id': row['calendar_event_id'],
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    });
    if (uuid != null) {
      await dbClient.delete(
        'sync_deleted',
        where: 'uuid = ?',
        whereArgs: [uuid],
      );
    }
    unawaited(CloudSyncDataVersion.bump());
    return newId;
  }

  Future<void> _seedTutorialDiaries(Database db) async {
    final baseTime = DateTime.now();
    final tutorials = <Map<String, dynamic>>[
      {
        'content': '📋 点击复制\n轻点任意日记卡片，内容即刻复制到剪贴板，无提示音，可直接粘贴到任意位置。',
        'offsetSec': 9,
      },
      {
        'content': '✏️ 双击编辑\n双击日记卡片，从底部弹出抽屉，可修改文字后保存。（设置页可交换单击与双击）',
        'offsetSec': 8,
      },
      {
        'content': '💥 长按大爆炸\n长按日记卡片，文字会炸成一个个词块：点选或滑动连选想要的词，可一键复制，也可用选中的词直接搜索。',
        'offsetSec': 7,
      },
      {
        'content':
            '💬 AI 对话\n点击日记卡片底部的 AI 按钮，内容自动复制并跳转 ChatGPT、DeepSeek、Kimi 等应用继续对话。',
        'offsetSec': 6,
      },
      {'content': '⬅️ 左滑归档/删除\n将日记卡片向左滑动：活跃日记会归档，已归档日记会被彻底删除。', 'offsetSec': 5},
      {
        'content':
            '📦 搬家模式\n录制页开启搬家模式后，手机放一旁就行：app 会一直听，自动听出每句话的开头结尾，说一句记一条，存好一件还会开口播报“已保存X到Y”，连说多件物品也逐条入库，全程不用看屏幕、不用按按钮。',
        'offsetSec': 4,
      },
      {
        'content':
            '✅ 语音代办清单\n开口必须以“代办”或“待办”起头，再用顿号、“还有”、“再买”连接多个事项，系统才会自动拆分为待办清单（说正常话不会误判）。',
        'offsetSec': 3,
      },
      {
        'content':
            '↩️ 搬家模式撤销\n搬家模式听错时（如把“电扇”听成“电脑”），10 秒内说“不对”“撤销”“错了”“取消”“删掉”“删除”“报销”等任一关键词（或“这条不对”“删除上一条”），会自动删除上一条物品记录并播报“已撤销”。',
        'offsetSec': 2,
      },
      {
        'content': '⏰ 时间自动识别\n日记中写到时间（如“明天下午3点”），对应文字会变蓝色，点击即可一键设置系统闹钟。',
        'offsetSec': 1,
      },
    ];

    final batch = db.batch();
    for (final t in tutorials) {
      batch.insert('diary', {
        'content': t['content'],
        'created_at': baseTime
            .add(Duration(seconds: t['offsetSec'] as int))
            .toIso8601String(),
        'audio_path': null,
        'duration': 0,
        'is_archived': 0,
        'exported_at': null,
        'sort_order': -(t['offsetSec'] as int),
      });
    }
    await batch.commit(noResult: true);
    log("[DbHelper] 已内置 ${tutorials.length} 条说明卡片");
  }

  static const String _kTutorialSwipeFabText =
      '⌨️ 上滑建文本笔记\n在日记页按住底部麦克风圆钮向上滑动，拉出「Aa」标记后松手，即刻新建一条空白文本笔记，直接打字，无需语音。';

  static const String _kTutorialOverlayAlarmText =
      '⏰ 悬浮窗语音定闹钟\n悬浮窗卡片上点闹钟按钮，说一句「周六晚上八点提醒我去看电影」，app 自动认出时间，拨动转轮确认后写入系统日历，到点响铃。「晚上八点」「两点半」这样随口说也能听懂。';

  static const String _kTutorialGestureUpdateText =
      '💥 卡片手势一览\n单击卡片复制内容，双击弹出编辑抽屉，长按把文字炸成词块（点选/滑选后可一键复制或搜索）。单击与双击可在设置页交换。';

  static const Map<int, List<String>> _versionedTutorials = {
    18: [_kTutorialSwipeFabText],
    19: [_kTutorialOverlayAlarmText],
    27: [_kTutorialGestureUpdateText],
  };

  static const String _kSeedBuildKey = 'tutorial_seed_build';

  Future<void> seedVersionedTutorials() async {
    final prefs = await SharedPreferences.getInstance();
    final info = await PackageInfo.fromPlatform();
    final currentBuild = int.tryParse(info.buildNumber) ?? 0;
    final seededBuild = prefs.getInt(_kSeedBuildKey);
    if (seededBuild != null && seededBuild >= currentBuild) return;

    final newTutorials = <String>[];
    for (final entry in _versionedTutorials.entries) {
      if (seededBuild == null || entry.key > seededBuild) {
        newTutorials.addAll(entry.value);
      }
    }

    if (newTutorials.isNotEmpty) {
      final dbClient = await db;
      final createdAt = DateTime.now()
          .add(const Duration(seconds: 10))
          .toIso8601String();
      var nextOrder = await _nextTopSortOrder(dbClient);
      final batch = dbClient.batch();
      for (final content in newTutorials) {
        batch.insert('diary', {
          'content': content,
          'created_at': createdAt,
          'audio_path': null,
          'duration': 0,
          'is_archived': 0,
          'exported_at': null,
          'sort_order': nextOrder--,
        });
      }
      await batch.commit(noResult: true);
      log(
        "[DbHelper] 版本更新（seed=$seededBuild → $currentBuild），"
        "补充插入 ${newTutorials.length} 条说明卡片",
      );
    }

    await prefs.setInt(_kSeedBuildKey, currentBuild);
  }

  Future<void> insertItem(String name, String location) async {
    final dbClient = await db;
    await dbClient.insert('items', {
      'name': name,
      'location': location,
      'sync_uuid': const Uuid().v4(),
    });
    unawaited(CloudSyncDataVersion.bump());
    log("已保存: $name 在 $location");
  }

  Future<int> insertItemReturningId(String name, String location) async {
    final dbClient = await db;
    final id = await dbClient.insert('items', {
      'name': name,
      'location': location,
      'sync_uuid': const Uuid().v4(),
    });
    unawaited(CloudSyncDataVersion.bump());
    log("📦 [DB] 已保存(id=$id): $name 在 $location");
    return id;
  }

  Future<void> deleteItemById(int id) async {
    final dbClient = await db;
    final rows = await dbClient.query(
      'items',
      columns: ['sync_uuid'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    final uuid = rows.isEmpty ? null : rows.first['sync_uuid'] as String?;
    await dbClient.delete('items', where: 'id = ?', whereArgs: [id]);
    if (uuid != null) {
      await _recordSyncTombstone(dbClient, uuid, 'items');
    }
    unawaited(CloudSyncDataVersion.bump());
    log("🗑️ [DB] 已撤销(id=$id)");
  }

  Future<List<Map<String, dynamic>>> queryAll() async {
    final dbClient = await db;
    return await dbClient.query('items', orderBy: "id DESC");
  }

  Future<List<Map<String, dynamic>>> searchItemsByName(
    String keyword, {
    int limit = 10,
  }) async {
    final dbClient = await db;
    return await dbClient.query(
      'items',
      where: 'name LIKE ?',
      whereArgs: ['%$keyword%'],
      orderBy: "id DESC",
      limit: limit,
    );
  }

  Future<List<Map<String, dynamic>>> searchItemsByLocation(
    String keyword, {
    int limit = 10,
  }) async {
    final dbClient = await db;
    return await dbClient.query(
      'items',
      where: 'location LIKE ?',
      whereArgs: ['%$keyword%'],
      orderBy: "id DESC",
      limit: limit,
    );
  }

  Future<int> insertDiary(
    String content, {
    String? audioPath,
    int? duration,
  }) async {
    final dbClient = await db;
    final nowInstant = DateTime.now();
    String now = nowInstant.toIso8601String();
    final map = {
      'content': content,
      'created_at': now,
      'audio_path': audioPath,
      'duration': duration,
      'sync_uuid': const Uuid().v4(),
      'updated_at': nowInstant.millisecondsSinceEpoch,
      'sort_order': await _nextTopSortOrder(dbClient),
    };
    final id = await dbClient.insert('diary', map);
    unawaited(CloudSyncDataVersion.bump());
    _notifyContentChanged();
    log("日记已保存: $content, audio: $audioPath, duration: ${duration}秒");
    return id;
  }

  Future<List<Map<String, dynamic>>> getDiaries({
    String? keyword,
    String? tag,
    bool pinnedFirst = false,
    bool? archived,
    bool sortByArchivedAt = false,
  }) async {
    final dbClient = await db;
    final conditions = <String>[];
    final args = <dynamic>[];
    if (archived != null) {
      conditions.add('is_archived = ?');
      args.add(archived ? 1 : 0);
    }
    if (keyword != null && keyword.isNotEmpty) {
      conditions.add('content LIKE ?');
      args.add('%$keyword%');
    }
    if (tag != null) {
      if (tag == DiaryTag.filterNormal) {
        conditions.add('tag IS NULL');
      } else {
        conditions.add('tag = ?');
        args.add(tag);
      }
    }
    final whereSql = conditions.isEmpty
        ? ''
        : "WHERE ${conditions.join(' AND ')}";
    return await dbClient.rawQuery('''
      SELECT d.*,
        (CASE WHEN d.image_path IS NOT NULL AND d.image_path <> ''
              THEN 1 ELSE 0 END)
        + (SELECT COUNT(*) FROM diary_images i
           WHERE i.note_uuid = d.sync_uuid
             AND i.image_path IS NOT NULL AND i.image_path <> '')
        AS image_count,
        CASE
          WHEN d.image_path IS NOT NULL AND d.image_path <> ''
            THEN d.image_path
          ELSE (
            SELECT i.image_path FROM diary_images i
            WHERE i.note_uuid = d.sync_uuid
              AND i.image_path IS NOT NULL AND i.image_path <> ''
            ORDER BY i.position ASC, i.sha256 ASC
            LIMIT 1
          )
        END AS primary_image_path
      FROM diary d
      $whereSql
      ORDER BY
        d.is_archived ASC,
        ${sortByArchivedAt ? '(d.archived_at IS NULL) ASC, d.archived_at DESC, d.created_at DESC' : '''
        ${pinnedFirst ? 'd.is_pinned DESC,' : ''}
        (d.sort_order IS NULL) ASC,
        d.sort_order ASC,
        d.created_at DESC'''}
    ''', args);
  }

  Future<int> countArchivedDiaries() async {
    final dbClient = await db;
    final rows = await dbClient.rawQuery(
      'SELECT COUNT(*) AS c FROM diary WHERE is_archived = 1',
    );
    return (rows.first['c'] as int?) ?? 0;
  }

  Future<Map<String, dynamic>?> getDiaryById(int id) async {
    final dbClient = await db;
    final rows = await dbClient.query(
      'diary',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<int> deleteDiary(
    int id, {
    bool deleteLinkedCalendarEvent = true,
  }) async {
    final dbClient = await db;
    final rows = await dbClient.query(
      'diary',
      columns: [
        'sync_uuid',
        'calendar_event_id',
        'is_archived',
        'archived_at',
        'created_at',
        'audio_path',
        'image_path',
        'md_file_name',
      ],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    final uuid = rows.isEmpty ? null : rows.first['sync_uuid'] as String?;
    final eventId = rows.isEmpty
        ? null
        : rows.first['calendar_event_id'] as int?;
    final count = await dbClient.delete(
      'diary',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (uuid != null) {
      await _recordSyncTombstone(dbClient, uuid, 'diary');
    }
    if (count > 0 && rows.isNotEmpty) {
      _notifyDiaryDeleted(
        rows.first,
        deleteLinkedCalendarEvent: deleteLinkedCalendarEvent,
      );
    }
    if (deleteLinkedCalendarEvent) {
      await CalendarEventActions.deleteCalendarEvent(eventId);
    }
    unawaited(CloudSyncDataVersion.bump());
    return count;
  }

  Future<int> archiveDiary(int id) async {
    final dbClient = await db;
    final rows = await dbClient.query(
      'diary',
      columns: ['calendar_event_id'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    final eventId = rows.isEmpty
        ? null
        : rows.first['calendar_event_id'] as int?;
    await CalendarEventActions.completeCalendarEvent(eventId);
    final count = await dbClient.update(
      'diary',
      {
        'is_archived': 1,
        'archived_at': DateTime.now().millisecondsSinceEpoch,
        'sort_order': null,
        'is_pinned': 0,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    if (count > 0) {
      _notifyDiaryArchived(id);
    }
    unawaited(CloudSyncDataVersion.bump());
    return count;
  }

  Future<void> setDiaryCalendarEventId(int id, int? eventId) async {
    final dbClient = await db;
    await dbClient.update(
      'diary',
      {'calendar_event_id': eventId},
      where: 'id = ?',
      whereArgs: [id],
    );
    log("日记 $id 关联日历事件: $eventId");
  }

  Future<int> setDiaryPinned(int id, bool pinned) async {
    final dbClient = await db;
    final updates = <String, dynamic>{
      'is_pinned': pinned ? 1 : 0,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    };
    if (pinned) {
      final r = await dbClient.rawQuery(
        'SELECT MIN(sort_order) AS m FROM diary '
        'WHERE is_archived = 0 AND is_pinned = 1',
      );
      updates['sort_order'] = ((r.first['m'] as int?) ?? 1) - 1;
    }
    final count = await dbClient.update(
      'diary',
      updates,
      where: 'id = ? AND is_archived = 0',
      whereArgs: [id],
    );
    unawaited(CloudSyncDataVersion.bump());
    return count;
  }

  Future<int> restoreDiary(int id) async {
    final dbClient = await db;
    final count = await dbClient.update(
      'diary',
      {
        'is_archived': 0,
        'archived_at': null,
        'sort_order': await _nextTopSortOrder(dbClient),
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    if (count > 0) {
      _notifyDiaryUnarchived(id);
    }
    unawaited(CloudSyncDataVersion.bump());
    return count;
  }

  Future<void> reorderActiveDiaries(List<int> orderedActiveIds) async {
    final dbClient = await db;
    await dbClient.transaction((txn) async {
      final stray = await txn.query(
        'diary',
        columns: ['id'],
        where: 'is_archived = 0',
        orderBy: 'created_at DESC',
      );
      final ordered = <int>[...orderedActiveIds];
      final seen = ordered.toSet();
      for (final r in stray) {
        final id = r['id'] as int;
        if (!seen.contains(id)) ordered.add(id);
      }
      final batch = txn.batch();
      for (var i = 0; i < ordered.length; i++) {
        batch.update(
          'diary',
          {'sort_order': i},
          where: 'id = ? AND is_archived = 0',
          whereArgs: [ordered[i]],
        );
      }
      await batch.commit(noResult: true);
    });
    unawaited(CloudSyncDataVersion.bump());
  }

  Future<int> updateDiary(int id, String content) async {
    final dbClient = await db;
    final count = await dbClient.update(
      'diary',
      {'content': content, 'updated_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [id],
    );
    unawaited(CloudSyncDataVersion.bump());
    _notifyContentChanged();
    return count;
  }

  Future<void> markDiaryPendingOnline(int id, String localText) async {
    final dbClient = await db;
    await dbClient.update(
      'diary',
      {'local_text': localText, 'asr_pending': 1, 'asr_attempts': 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<Map<String, Object?>>> getDiariesPendingOnline({
    int maxAttempts = 5,
  }) async {
    final dbClient = await db;
    return dbClient.query(
      'diary',
      columns: ['id', 'audio_path', 'content', 'local_text', 'asr_attempts'],
      where: 'asr_pending = 1 AND audio_path IS NOT NULL AND asr_attempts < ?',
      whereArgs: [maxAttempts],
      orderBy: 'id ASC',
    );
  }

  Future<void> applyDiaryOnlineResult(int id, String content) async {
    final dbClient = await db;
    await dbClient.update(
      'diary',
      {
        'content': content,
        'asr_source': 1,
        'asr_pending': 0,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    unawaited(CloudSyncDataVersion.bump());
    unawaited(DiarySyncBridge.bump());
  }

  Future<void> clearDiaryPendingOnline(int id) async {
    final dbClient = await db;
    await dbClient.update(
      'diary',
      {'asr_pending': 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> bumpDiaryOnlineAttempts(int id) async {
    final dbClient = await db;
    await dbClient.execute(
      'UPDATE diary SET asr_attempts = asr_attempts + 1 WHERE id = ?',
      [id],
    );
  }

  Future<int> updateDiaryTag(int id, String? tag) async {
    final dbClient = await db;
    final count = await dbClient.update(
      'diary',
      {'tag': tag, 'updated_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [id],
    );
    unawaited(CloudSyncDataVersion.bump());
    return count;
  }

  Future<int> updateDiaryImage(int id, String? imagePath) async {
    final dbClient = await db;
    final count = await dbClient.update(
      'diary',
      {'image_path': imagePath},
      where: 'id = ?',
      whereArgs: [id],
    );
    unawaited(CloudSyncDataVersion.bump());
    return count;
  }

  Future<int> setDiaryLocked(int id, bool locked) async {
    final dbClient = await db;
    final count = await dbClient.update(
      'diary',
      {
        'is_locked': locked ? 1 : 0,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    unawaited(CloudSyncDataVersion.bump());
    return count;
  }

  Future<void> clearAllExportState() async {
    final dbClient = await db;
    await dbClient.update('diary', {'exported_at': null, 'md_file_name': null});
    log("已清除所有日记的导出标记");
  }

  Future<void> markDiaryExported(int id, {String? fileName}) async {
    final dbClient = await db;
    await dbClient.update(
      'diary',
      {
        'exported_at': DateTime.now().toIso8601String(),
        if (fileName != null) 'md_file_name': fileName,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<Map<String, dynamic>>> queryUnexportedDiaries() async {
    final dbClient = await db;
    return await dbClient.query(
      'diary',
      where: 'is_archived != 1 AND exported_at IS NULL',
      orderBy: "created_at DESC",
    );
  }

  Future<bool> diaryExistsWithCreatedAt(String createdAt) async {
    final dbClient = await db;
    final rows = await dbClient.query(
      'diary',
      columns: ['id'],
      where: 'created_at = ?',
      whereArgs: [createdAt],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<List<Map<String, dynamic>>> queryAllDiaries() async {
    final dbClient = await db;
    return await dbClient.query('diary', orderBy: "created_at DESC");
  }

  Future<void> batchInsertItems(List<Map<String, String>> items) async {
    final dbClient = await db;
    final batch = dbClient.batch();
    for (var item in items) {
      batch.insert('items', {
        'name': item['name'],
        'location': item['location'],
        'sync_uuid': const Uuid().v4(),
      });
    }
    await batch.commit(noResult: true);
    unawaited(CloudSyncDataVersion.bump());
    log("批量插入 ${items.length} 条物品数据");
  }

  Future<void> batchInsertDiaries(List<Map<String, dynamic>> diaries) async {
    final dbClient = await db;
    final batch = dbClient.batch();
    for (var diary in diaries) {
      batch.insert('diary', {
        'content': diary['content'],
        'created_at': diary['created_at'],
        'audio_path': diary['audio_path'],
        'duration': diary['duration'],
        'tag': diary['tag'],
        'is_archived': diary['is_archived'] ?? 0,
        'sort_order': diary['sort_order'],
        'is_pinned': diary['is_archived'] == 1 ? 0 : (diary['is_pinned'] ?? 0),
        'sync_uuid': const Uuid().v4(),
        'updated_at': _millisOfLocalTime(diary['created_at'] as String?),
      });
    }
    await batch.commit(noResult: true);
    unawaited(CloudSyncDataVersion.bump());
    log("批量插入 ${diaries.length} 条日记数据");
  }

  Future<void> clearAllData() async {
    final dbClient = await db;
    await dbClient.transaction((txn) async {
      for (final kind in const ['items', 'diary']) {
        final rows = await txn.query(
          kind,
          columns: ['sync_uuid'],
          where: 'sync_uuid IS NOT NULL',
        );
        final now = DateTime.now().toIso8601String();
        final batch = txn.batch();
        for (final r in rows) {
          batch.insert('sync_deleted', {
            'uuid': r['sync_uuid'],
            'kind': kind,
            'deleted_at': now,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        await batch.commit(noResult: true);
        await txn.delete(kind);
      }
    });
    unawaited(CloudSyncDataVersion.bump());
    log("已清空所有数据（含同步墓碑记录）");
  }

  Future<void> insertDismissedSplit(String content) async {
    final dbClient = await db;
    await dbClient.insert('dismissed_splits', {
      'content': content,
      'created_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    log("[DbHelper] 已记录 dismiss 内容: $content");
  }

  Future<Set<String>> loadAllDismissedSplits() async {
    final dbClient = await db;
    final rows = await dbClient.query('dismissed_splits', columns: ['content']);
    final result = rows.map((r) => r['content'] as String).toSet();
    log("[DbHelper] 已加载 ${result.length} 条 dismissed 记录到内存");
    return result;
  }

  Future<bool> isDismissedSplit(String content) async {
    final dbClient = await db;
    final rows = await dbClient.query(
      'dismissed_splits',
      where: 'content = ?',
      whereArgs: [content],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<void> clearAllDismissedSplits() async {
    final dbClient = await db;
    await dbClient.delete('dismissed_splits');
    log("[DbHelper] 已清空所有 dismiss 记录");
  }

  static const int _kCorrectionPairsCap = 500;

  Future<void> learnCorrectionPairs(List<CorrectionPair> pairs) async {
    if (pairs.isEmpty) return;
    final dbClient = await db;
    final now = DateTime.now().toIso8601String();
    final deduped = <CorrectionPair>{...pairs}.toList();
    await dbClient.transaction((txn) async {
      for (final p in deduped) {
        if (p.error.isEmpty || p.error == p.correct) continue;
        final rows = await txn.query(
          'correction_pairs',
          columns: ['id'],
          where: 'error_text = ? AND corrected_text = ?',
          whereArgs: [p.error, p.correct],
          limit: 1,
        );
        if (rows.isNotEmpty) {
          await txn.rawUpdate(
            'UPDATE correction_pairs SET hit_count = hit_count + 1, last_used_at = ? WHERE id = ?',
            [now, rows.first['id']],
          );
          log("[DbHelper] 修正对命中+1: ${p.error} → ${p.correct}");
        } else {
          await txn.insert('correction_pairs', {
            'error_text': p.error,
            'corrected_text': p.correct,
            'hit_count': 1,
            'created_at': now,
            'last_used_at': now,
          });
          log("[DbHelper] 新学修正对: ${p.error} → ${p.correct}");
        }
      }
      await txn.rawDelete(
        'DELETE FROM correction_pairs WHERE id IN ('
        'SELECT id FROM correction_pairs ORDER BY last_used_at DESC LIMIT -1 OFFSET ?)',
        [_kCorrectionPairsCap],
      );
    });
    unawaited(CloudSyncDataVersion.bump());
    log("[DbHelper] 已学习 ${deduped.length} 条修正对");
  }

  Future<List<CorrectionPair>> matchCorrectionPairs(String text) async {
    if (text.isEmpty) return const [];
    final all = await getAllCorrectionPairs();
    return all.where((p) => text.contains(p.error)).toList();
  }

  Future<List<CorrectionPair>> getAllCorrectionPairs() async {
    final dbClient = await db;
    final rows = await dbClient.query(
      'correction_pairs',
      orderBy: 'LENGTH(error_text) DESC, hit_count DESC',
    );
    return rows
        .map(
          (r) => CorrectionPair(
            error: (r['error_text'] as String?) ?? '',
            correct: (r['corrected_text'] as String?) ?? '',
            hitCount: (r['hit_count'] as int?) ?? 1,
            createdAt: r['created_at'] as String?,
            lastUsedAt: r['last_used_at'] as String?,
          ),
        )
        .where((p) => p.error.isNotEmpty && p.error != p.correct)
        .toList();
  }

  Future<void> clearAllCorrectionPairs() async {
    final dbClient = await db;
    await dbClient.delete('correction_pairs');
    await dbClient.delete('correction_pair_contexts');
    unawaited(CloudSyncDataVersion.bump());
    log("[DbHelper] 已清空所有错误-修正对");
  }

  Future<int> deleteCorrectionPair(String error, String correct) async {
    final dbClient = await db;
    final count = await dbClient.delete(
      'correction_pairs',
      where: 'error_text = ? AND corrected_text = ?',
      whereArgs: [error, correct],
    );
    await dbClient.delete(
      'correction_pair_contexts',
      where: 'error_text = ? AND corrected_text = ?',
      whereArgs: [error, correct],
    );
    unawaited(CloudSyncDataVersion.bump());
    log("[DbHelper] 已删除修正对: $error → $correct");
    return count;
  }

  static const int _kPairContextsCap = PairContextGate.tableCap;

  Future<void> learnPairContexts(List<PairContextRecord> records) async {
    if (records.isEmpty) return;
    final dbClient = await db;
    final deduped = <PairContextRecord>{...records}.toList();
    await dbClient.transaction((txn) async {
      for (final r in deduped) {
        if (r.error.isEmpty) continue;
        final rows = await txn.query(
          'correction_pair_contexts',
          columns: ['rowid'],
          where:
              'error_text = ? AND corrected_text = ? AND left_context = ? AND right_context = ?',
          whereArgs: [r.error, r.correct, r.leftContext, r.rightContext],
          limit: 1,
        );
        if (rows.isNotEmpty) {
          await txn.rawUpdate(
            'UPDATE correction_pair_contexts SET hit_count = hit_count + 1 WHERE rowid = ?',
            [rows.first['rowid']],
          );
        } else {
          await txn.insert('correction_pair_contexts', {
            'error_text': r.error,
            'corrected_text': r.correct,
            'left_context': r.leftContext,
            'right_context': r.rightContext,
            'hit_count': 1,
          });
        }
      }
      await txn.rawDelete(
        'DELETE FROM correction_pair_contexts WHERE rowid IN ('
        'SELECT rowid FROM correction_pair_contexts '
        'ORDER BY hit_count ASC, rowid DESC LIMIT -1 OFFSET ?)',
        [_kPairContextsCap],
      );
    });
    log("[DbHelper] 已记录 ${deduped.length} 条修正对语境档案");
  }

  Future<List<PairContextRecord>> getAllPairContexts() async {
    final dbClient = await db;
    final rows = await dbClient.query('correction_pair_contexts');
    return rows
        .map(
          (r) => PairContextRecord(
            error: (r['error_text'] as String?) ?? '',
            correct: (r['corrected_text'] as String?) ?? '',
            leftContext: (r['left_context'] as String?) ?? '',
            rightContext: (r['right_context'] as String?) ?? '',
            hitCount: (r['hit_count'] as int?) ?? 1,
          ),
        )
        .where((r) => r.error.isNotEmpty)
        .toList();
  }

  static const int _kContextStatsCap = 3000;

  Future<void> applyContextLearning(
    List<ContextStatBump> statBumps,
    List<String> userWordBumps,
  ) async {
    if (statBumps.isEmpty && userWordBumps.isEmpty) return;
    final dbClient = await db;
    final now = DateTime.now().toIso8601String();
    final agg = <String, Map<String, int>>{};
    for (final b in statBumps) {
      if (b.source.isEmpty || b.context.isEmpty) continue;
      final inner = agg.putIfAbsent(b.source, () => {});
      inner[b.context] = (inner[b.context] ?? 0) + b.delta;
    }
    final freqAgg = <String, int>{};
    for (final w in userWordBumps) {
      if (w.isEmpty) continue;
      freqAgg[w] = (freqAgg[w] ?? 0) + 1;
    }
    if (agg.isEmpty && freqAgg.isEmpty) return;
    await dbClient.transaction((txn) async {
      for (final entry in agg.entries) {
        for (final e in entry.value.entries) {
          final rows = await txn.query(
            'correction_context_stats',
            columns: ['rowid'],
            where: 'source_word = ? AND context_word = ?',
            whereArgs: [entry.key, e.key],
            limit: 1,
          );
          if (rows.isNotEmpty) {
            await txn.rawUpdate(
              'UPDATE correction_context_stats SET count = count + ? WHERE source_word = ? AND context_word = ?',
              [e.value, entry.key, e.key],
            );
          } else {
            await txn.insert('correction_context_stats', {
              'source_word': entry.key,
              'context_word': e.key,
              'count': e.value,
            });
          }
        }
      }
      for (final w in freqAgg.entries) {
        final rows = await txn.query(
          'correction_user_words',
          columns: ['rowid'],
          where: 'word = ?',
          whereArgs: [w.key],
          limit: 1,
        );
        if (rows.isNotEmpty) {
          await txn.rawUpdate(
            'UPDATE correction_user_words SET frequency = frequency + ?, last_used_at = ? WHERE word = ?',
            [w.value, now, w.key],
          );
        } else {
          await txn.insert('correction_user_words', {
            'word': w.key,
            'frequency': w.value,
            'last_used_at': now,
          });
        }
      }
      await txn.rawDelete(
        'DELETE FROM correction_context_stats WHERE rowid IN ('
        'SELECT rowid FROM correction_context_stats '
        'ORDER BY count ASC, rowid DESC LIMIT -1 OFFSET ?)',
        [_kContextStatsCap],
      );
    });
    log("[DbHelper] 上下文纠错统计已累加: 共现 ${agg.length} 词组、词频 ${freqAgg.length} 词");
  }

  Future<Map<String, Map<String, int>>> getAllCorrectionContextStats() async {
    final dbClient = await db;
    final rows = await dbClient.query('correction_context_stats');
    final result = <String, Map<String, int>>{};
    for (final r in rows) {
      final source = (r['source_word'] as String?) ?? '';
      final context = (r['context_word'] as String?) ?? '';
      if (source.isEmpty || context.isEmpty) continue;
      (result[source] ??= {})[context] = (r['count'] as int?) ?? 0;
    }
    return result;
  }

  Future<Map<String, int>> getAllUserWords() async {
    final dbClient = await db;
    final rows = await dbClient.query('correction_user_words');
    return {
      for (final r in rows)
        if (((r['word'] as String?) ?? '').isNotEmpty)
          r['word'] as String: (r['frequency'] as int?) ?? 0,
    };
  }

  Future<Map<String, int?>> _placeIncomingRowsByTime(
    DatabaseExecutor dbClient,
    List<Map<String, dynamic>> incoming,
  ) async {
    final activeRows = await dbClient.query(
      'diary',
      columns: ['created_at', 'sort_order'],
      where: 'is_archived = 0',
      orderBy: '(sort_order IS NULL) ASC, sort_order ASC, created_at DESC',
    );
    final timeline = <({int ms, int? order})>[
      for (final row in activeRows)
        (
          ms: _millisOfLocalTime(row['created_at'] as String?),
          order: row['sort_order'] as int?,
        ),
    ];
    final ordered = [...incoming]
      ..sort((a, b) {
        final byTime = _millisOfLocalTime(
          b['created_at'] as String?,
        ).compareTo(_millisOfLocalTime(a['created_at'] as String?));
        if (byTime != 0) return byTime;
        return (a['sync_uuid'] as String? ?? '').compareTo(
          b['sync_uuid'] as String? ?? '',
        );
      });
    final placements = <String, int?>{};
    for (final row in ordered) {
      final ms = _millisOfLocalTime(row['created_at'] as String?);
      var anchor = -1;
      for (var i = 0; i < timeline.length; i++) {
        if (timeline[i].ms > ms) anchor = i;
      }
      final order = timeline.isEmpty
          ? row['sort_order'] as int?
          : timeline[anchor < 0 ? 0 : anchor].order;
      placements[row['sync_uuid'] as String] = order;
      timeline.insert(anchor + 1, (ms: ms, order: order));
    }
    return placements;
  }

  Future<int> insertRemoteDiaries(List<Map<String, dynamic>> diaries) async {
    if (diaries.isEmpty) return 0;
    final dbClient = await db;
    final activeCount =
        Sqflite.firstIntValue(
          await dbClient.rawQuery(
            'SELECT COUNT(*) FROM diary WHERE is_archived = 0',
          ),
        ) ??
        0;
    final placements = activeCount == 0
        ? const <String, int?>{}
        : await _placeIncomingRowsByTime(dbClient, [
            for (final d in diaries)
              if ((d['is_archived'] ?? 0) == 0)
                {
                  'sync_uuid': d['sync_uuid'],
                  'created_at': d['created_at'],
                  'sort_order': d['sort_order'],
                },
          ]);
    final batch = dbClient.batch();
    for (final d in diaries) {
      batch.insert('diary', {
        'content': d['content'],
        'created_at': d['created_at'],
        'audio_path': null,
        'duration': d['duration'],
        'is_archived': d['is_archived'] ?? 0,
        'is_locked': d['is_locked'] ?? 0,
        'tag': d['tag'],
        'sync_uuid': d['sync_uuid'],
        'sort_order': (d['is_archived'] ?? 0) != 0
            ? null
            : (activeCount == 0 ? d['sort_order'] : placements[d['sync_uuid']]),
        'updated_at':
            (d['updated_at'] as int?) ??
            _millisOfLocalTime(d['created_at'] as String?),
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await batch.commit(noResult: true);
    log("[DbHelper] 云同步插入 ${diaries.length} 条远端日记");
    return diaries.length;
  }

  Future<int> insertRemoteItems(List<Map<String, dynamic>> items) async {
    if (items.isEmpty) return 0;
    final dbClient = await db;
    final batch = dbClient.batch();
    for (final i in items) {
      batch.insert('items', {
        'name': i['name'],
        'location': i['location'],
        'sync_uuid': i['sync_uuid'],
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await batch.commit(noResult: true);
    log("[DbHelper] 云同步插入 ${items.length} 条远端物品");
    return items.length;
  }

  Future<Map<String, Map<String, dynamic>>> loadSyncNoteMeta() async {
    final dbClient = await db;
    final rows = await dbClient.query('sync_note_meta');
    return {for (final r in rows) (r['note_uuid'] as String): r};
  }

  Future<Map<String, Map<String, dynamic>>> loadSyncTombstoneRows() async {
    final dbClient = await db;
    final rows = await dbClient.query('sync_deleted');
    return {for (final r in rows) (r['uuid'] as String): r};
  }

  Future<void> applyRemoteTombstones(Map<String, int> deletedAtMs) async {
    if (deletedAtMs.isEmpty) return;
    final dbClient = await db;
    final batch = dbClient.batch();
    for (final entry in deletedAtMs.entries) {
      batch.insert('sync_deleted', {
        'uuid': entry.key,
        'kind': 'diary',
        'deleted_at': DateTime.fromMillisecondsSinceEpoch(
          entry.value,
        ).toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<void> removeSyncTombstones(Iterable<String> uuids) async {
    final list = uuids.toList();
    if (list.isEmpty) return;
    final dbClient = await db;
    final batch = dbClient.batch();
    for (final uuid in list) {
      batch.delete('sync_deleted', where: 'uuid = ?', whereArgs: [uuid]);
    }
    await batch.commit(noResult: true);
  }

  Future<int> applySyncV2Notes({
    required List<Map<String, dynamic>> upserts,
    required List<String> deletes,
    required List<Map<String, dynamic>> metaRows,
  }) async {
    final dbClient = await db;
    var changed = 0;
    await dbClient.transaction((txn) async {
      for (final uuid in deletes) {
        final n = await txn.delete(
          'diary',
          where: 'sync_uuid = ?',
          whereArgs: [uuid],
        );
        changed += n;
        await txn.delete(
          'sync_note_meta',
          where: 'note_uuid = ?',
          whereArgs: [uuid],
        );
      }

      final existingRows = await txn.query(
        'diary',
        columns: ['id', 'sync_uuid'],
        where: 'sync_uuid IS NOT NULL',
      );
      final existingIds = <String, int>{
        for (final r in existingRows)
          (r['sync_uuid'] as String): r['id'] as int,
      };
      final activeCount =
          Sqflite.firstIntValue(
            await txn.rawQuery(
              'SELECT COUNT(*) FROM diary WHERE is_archived = 0',
            ),
          ) ??
          0;
      final reuseRemoteOrder = activeCount == 0;

      final inserts = <Map<String, dynamic>>[];
      for (final row in upserts) {
        final uuid = row['sync_uuid'] as String;
        final id = existingIds[uuid];
        if (id == null) {
          inserts.add(row);
          continue;
        }
        final archived = (row['is_archived'] as int? ?? 0) != 0;
        final remoteOrder = row['sort_order'] as int?;
        final patch = <String, dynamic>{
          'content': row['content'],
          'created_at': row['created_at'],
          'duration': row['duration'],
          'is_archived': archived ? 1 : 0,
          'is_locked': row['is_locked'] ?? 0,
          'is_pinned': archived ? 0 : (row['is_pinned'] ?? 0),
          'tag': row['tag'],
          'updated_at': row['updated_at'],
        };
        if (archived) {
          patch['sort_order'] = null;
        } else if (remoteOrder != null) {
          patch['sort_order'] = remoteOrder;
        }
        final n = await txn.update(
          'diary',
          patch,
          where: 'id = ?',
          whereArgs: [id],
        );
        changed += n;
      }

      final newOrders = (reuseRemoteOrder || inserts.isEmpty)
          ? const <String, int?>{}
          : await _placeIncomingRowsByTime(txn, [
              for (final row in inserts)
                if ((row['is_archived'] as int? ?? 0) == 0) row,
            ]);
      for (final row in inserts) {
        final uuid = row['sync_uuid'] as String;
        final archived = (row['is_archived'] as int? ?? 0) != 0;
        final remoteOrder = row['sort_order'] as int?;
        await txn.insert('diary', {
          'content': row['content'],
          'created_at': row['created_at'],
          'audio_path': null,
          'duration': row['duration'],
          'is_archived': archived ? 1 : 0,
          'is_locked': row['is_locked'] ?? 0,
          'is_pinned': archived ? 0 : (row['is_pinned'] ?? 0),
          'tag': row['tag'],
          'sync_uuid': uuid,
          'sort_order': archived
              ? null
              : (reuseRemoteOrder ? remoteOrder : newOrders[uuid]),
          'updated_at': row['updated_at'],
        });
        changed++;
      }

      for (final row in metaRows) {
        await txn.insert(
          'sync_note_meta',
          row,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
    return changed;
  }

  Future<int> updateDiaryAudioPathByUuid(String uuid, String audioPath) async {
    if (uuid.isEmpty || audioPath.isEmpty) return 0;
    final dbClient = await db;
    return await dbClient.update(
      'diary',
      {'audio_path': audioPath},
      where: 'sync_uuid = ?',
      whereArgs: [uuid],
    );
  }

  Future<int> updateDiaryImagePathByUuid(String uuid, String imagePath) async {
    if (uuid.isEmpty || imagePath.isEmpty) return 0;
    final dbClient = await db;
    return await dbClient.update(
      'diary',
      {'image_path': imagePath},
      where: 'sync_uuid = ?',
      whereArgs: [uuid],
    );
  }

  Future<List<Map<String, dynamic>>> getDiaryImages(String noteUuid) async {
    if (noteUuid.isEmpty) return const [];
    final dbClient = await db;
    return await dbClient.query(
      'diary_images',
      where: "note_uuid = ? AND image_path IS NOT NULL AND image_path <> ''",
      whereArgs: [noteUuid],
      orderBy: 'position ASC, sha256 ASC',
    );
  }

  Future<List<Map<String, dynamic>>> loadDiaryImageRows() async {
    final dbClient = await db;
    return await dbClient.query('diary_images');
  }

  Future<int> upsertDiaryImage({
    required String noteUuid,
    required String deviceId,
    required String sha256,
    required String imagePath,
    String? remoteName,
    String? mimeType,
    int? byteSize,
    int position = 0,
    String? updatedAt,
  }) async {
    if (noteUuid.isEmpty || sha256.isEmpty) return 0;
    final dbClient = await db;
    return await dbClient.insert('diary_images', {
      'note_uuid': noteUuid,
      'device_id': deviceId,
      'sha256': sha256,
      'image_path': imagePath,
      'remote_name': remoteName,
      'mime_type': mimeType,
      'byte_size': byteSize,
      'position': position,
      'updated_at': updatedAt,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<int> deleteDiaryImageRow(int id) async {
    final dbClient = await db;
    return await dbClient.delete(
      'diary_images',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> deleteDiaryImagesForNote(String noteUuid) async {
    if (noteUuid.isEmpty) return 0;
    final dbClient = await db;
    return await dbClient.delete(
      'diary_images',
      where: 'note_uuid = ?',
      whereArgs: [noteUuid],
    );
  }

  Future<List<Map<String, dynamic>>> getAllCorrectionPairRows() async {
    final dbClient = await db;
    return await dbClient.query('correction_pairs');
  }

  Future<int> mergeRemoteCorrectionPairs(
    List<Map<String, dynamic>> remoteEntries,
  ) async {
    if (remoteEntries.isEmpty) return 0;
    final dbClient = await db;
    int changed = 0;
    await dbClient.transaction((txn) async {
      for (final e in remoteEntries) {
        final error = (e['error_text'] as String?) ?? '';
        final correct = (e['corrected_text'] as String?) ?? '';
        if (error.isEmpty || error == correct) continue;
        final remoteHit = (e['hit_count'] as int?) ?? 1;
        final remoteLast = e['last_used_at'] as String?;
        final rows = await txn.query(
          'correction_pairs',
          columns: ['id', 'hit_count', 'last_used_at'],
          where: 'error_text = ? AND corrected_text = ?',
          whereArgs: [error, correct],
          limit: 1,
        );
        if (rows.isEmpty) {
          await txn.insert('correction_pairs', {
            'error_text': error,
            'corrected_text': correct,
            'hit_count': remoteHit,
            'created_at': e['created_at'],
            'last_used_at': remoteLast,
          });
          changed++;
        } else {
          final localHit = (rows.first['hit_count'] as int?) ?? 1;
          final localLast = rows.first['last_used_at'] as String?;
          final mergedHit = remoteHit > localHit ? remoteHit : localHit;
          final mergedLast = _newerIso(remoteLast, localLast);
          if (mergedHit != localHit || mergedLast != localLast) {
            await txn.update(
              'correction_pairs',
              {'hit_count': mergedHit, 'last_used_at': mergedLast},
              where: 'id = ?',
              whereArgs: [rows.first['id']],
            );
            changed++;
          }
        }
      }
      await txn.rawDelete(
        'DELETE FROM correction_pairs WHERE id IN ('
        'SELECT id FROM correction_pairs ORDER BY last_used_at DESC LIMIT -1 OFFSET ?)',
        [_kCorrectionPairsCap],
      );
    });
    if (changed > 0) {
      log("[DbHelper] 云同步修正对合并写入 $changed 行");
    }
    return changed;
  }

  static String? _newerIso(String? a, String? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.compareTo(b) >= 0 ? a : b;
  }
}
