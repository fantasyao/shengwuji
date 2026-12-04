// DbHelper 归档过滤回归测试（2026-11-13 随手记归档视图的数据层口径）。
//
// 覆盖：
//   a. getDiaries archived:false = 主视图口径，归档行不出现
//   b. getDiaries archived:true = 归档视图口径，只有归档行
//   c. archived:null = 既有调用方默认行为不变（活跃区在前、归档区垫底）
//   d. archived 与 keyword AND 叠加：归档视图内搜索照常生效、主视图搜索
//      不掺归档行
//   e. countArchivedDiaries 总数口径：归档 +1 / 恢复 -1
//   f. 按归档时间排序（v24 archived_at）：archiveDiary 写入 / restoreDiary
//      清空 / NULL（存量、远端合入）垫底按 created_at DESC
//
// 用 sqflite_common_ffi 在桌面侧跑生产 DbHelper。
//
// ⚠️ 文件内只跑一个 test：DbHelper._db 与 dbFileName 是静态状态，多 test
// 会共享同一条打开的连接互相干扰（同 db_tag_filter_test / db_sort_order_test
// 头注释纪律）。
// ⚠️ 独立库文件名：sqflite_common_ffi 的库文件是磁盘共享真实文件。
// 新建库首开会插入 8 条教程种子日记，先 clearAllData() 清空再造数。
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shengwuji_app/db_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('getDiaries 归档过滤三态 + keyword 叠加 + countArchivedDiaries 计数', () async {
    DbHelper.dbFileName = 'items_diary_archive_filter_test.db';
    final dbPath = p.join(
      await databaseFactory.getDatabasesPath(),
      DbHelper.dbFileName,
    );
    await databaseFactory.deleteDatabase(dbPath);
    // bump/snapshot 走 SharedPreferences（内部已 try/catch 静默容错），
    // mock 掉避免 MissingPluginException 噪声
    SharedPreferences.setMockInitialValues({});

    final dbHelper = DbHelper();
    // 新建库首开会插入教程种子日记，先清空再按用例造数
    await dbHelper.clearAllData();
    final idA = await dbHelper.insertDiary('活跃甲');
    final idB = await dbHelper.insertDiary('活跃乙 含苹果');
    final idC = await dbHelper.insertDiary('归档的咖啡笔记');
    await dbHelper.archiveDiary(idC);

    Set<int> idsOf(List<Map<String, dynamic>> rows) =>
        rows.map((r) => r['id'] as int).toSet();

    // a. false：主视图口径，归档行不出现
    final active = await dbHelper.getDiaries(archived: false);
    expect(idsOf(active), {idA, idB});

    // b. true：归档视图口径，只有归档行
    final archived = await dbHelper.getDiaries(archived: true);
    expect(idsOf(archived), {idC});
    expect(archived.single['is_archived'], 1);

    // c. null：既有调用方默认行为不变（活跃区在前、归档区垫底）
    final all = await dbHelper.getDiaries();
    expect(idsOf(all), {idA, idB, idC});
    expect(all.last['id'], idC);

    // d. keyword 与 archived AND 叠加：归档视图内搜索照常生效；主视图
    //    搜索不掺归档行（归档的咖啡笔记不出现在主视图「笔记」搜索结果里）
    final archivedHits = await dbHelper.getDiaries(
      keyword: '咖啡',
      archived: true,
    );
    expect(idsOf(archivedHits), {idC});
    final activeHits = await dbHelper.getDiaries(
      keyword: '苹果',
      archived: false,
    );
    expect(idsOf(activeHits), {idB});

    // e. 入口行计数：总数口径（不随 keyword 变化），归档 +1、恢复 -1
    expect(await dbHelper.countArchivedDiaries(), 1);
    await dbHelper.restoreDiary(idC);
    expect(await dbHelper.countArchivedDiaries(), 0);
    await dbHelper.archiveDiary(idC);
    expect(await dbHelper.countArchivedDiaries(), 1);

    // f. 按归档时间排序（v24）：archiveDiary 写入 archived_at，最新归档在
    //    最上（idD 归档晚于 idC；即便毫秒并列，created_at DESC 兜底同序）
    final idD = await dbHelper.insertDiary('稍后归档的丁');
    await dbHelper.archiveDiary(idD);
    final byArchivedAt = await dbHelper.getDiaries(
      archived: true,
      sortByArchivedAt: true,
    );
    expect(idsOf(byArchivedAt), {idC, idD});
    expect(byArchivedAt.first['id'], idD);
    expect(byArchivedAt.last['id'], idC);

    // 存量/远端合入行 archived_at 为 NULL：按归档时间排序时垫底
    //（归档动作发生在升级前或对端设备，本机无从得知时间）
    final db = await dbHelper.db;
    await db.execute('UPDATE diary SET archived_at = NULL WHERE id = ?', [idC]);
    final withLegacy = await dbHelper.getDiaries(
      archived: true,
      sortByArchivedAt: true,
    );
    expect(withLegacy.first['id'], idD);
    expect(withLegacy.last['id'], idC);

    // 恢复清空 archived_at：不留上一次归档的旧时刻
    await dbHelper.restoreDiary(idD);
    final restored = await db.query(
      'diary',
      columns: ['archived_at', 'is_archived'],
      where: 'id = ?',
      whereArgs: [idD],
    );
    expect(restored.single['archived_at'], isNull);
    expect(restored.single['is_archived'], 0);
  });
}
