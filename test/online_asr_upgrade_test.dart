// 在线识别升级协调器单测（sqflite_common_ffi 真库 + 假转写器，不打真网）。
//
// ⚠️ 单一 test 内按阶段顺序执行：DbHelper._db 与 dbFileName 是静态状态，
// 多 test 会共享同一条打开的连接互相干扰（同 db_sort_order_test 的
// 「文件内只跑一个 test」纪律）。
// 覆盖阶段：
//   a. 未配置在线 → 零开销直通（不打标记不调转写）
//   b. 成功替换：asr_source=1、pending 清零、updated_at 前进
//   c. 编辑冲突保护：转写期间用户改内容 → 尊重编辑不覆盖
//   d. 失败留队列：pending=1、attempts+1、content 不动
//   e. 补跑队列按序推进 + 一条失败整轮中止（不白传剩余音频）
//   f. 用户已编辑的条目直接退出队列不发起转写
//   g. attempts 达上限跳过（坏 Key 不反复白传）
//   h. 在线结果过完整后处理管线（清单提取）后落库
//
// ⚠️ 独立库文件名：sqflite_common_ffi 的库文件是磁盘上共享的真实文件，
// 与其他 db_*_test 并行跑会撞锁（db_upgrade_v14_test 头注释）。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shengwuji_app/db_helper.dart';
import 'package:shengwuji_app/online_asr/online_asr_config.dart';
import 'package:shengwuji_app/online_asr/online_asr_upgrade.dart';
import 'package:shengwuji_app/online_asr/online_asr_usage.dart';
import 'package:shengwuji_app/online_asr/online_transcriber.dart';
import 'package:shengwuji_app/utils/diary_sync_bridge.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 假转写器：脚本化返回文本或抛错，记录调用次数
class _FakeTranscriber extends OnlineTranscriber {
  _FakeTranscriber({this.result, this.error, this.onTranscribe});

  String? result;
  Object? error;
  Future<void> Function(String wavPath)? onTranscribe;
  int calls = 0;

  @override
  Future<String> transcribeFile(
    String wavPath, {
    required String baseUrl,
    required String apiKey,
    required String model,
    OnlineAsrProvider provider = OnlineAsrProvider.openai,
    TencentAsrCredentials? tencent,
  }) async {
    calls++;
    await onTranscribe?.call(wavPath);
    if (error != null) throw error!;
    return result ?? '';
  }
}

Future<OnlineAsrConfig> _cfg() async => const OnlineAsrConfig(
  enabled: true,
  provider: OnlineAsrProvider.openai,
  baseUrl: 'https://api.example.com/v1',
  model: 'test-model',
  apiKey: 'sk-test',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('在线升级全链路：直通/替换/编辑保护/失败入队/补跑推进/上限跳过/后处理', () async {
    DbHelper.dbFileName = 'items_online_asr_upgrade_test.db';
    final dbPath = p.join(
      await databaseFactory.getDatabasesPath(),
      DbHelper.dbFileName,
    );
    await databaseFactory.deleteDatabase(dbPath);
    SharedPreferences.setMockInitialValues({});

    final dbHelper = DbHelper();
    final db = await dbHelper.db;

    final tmpDir = await Directory.systemTemp.createTemp(
      'online_asr_upgrade_test',
    );
    final wavPath = p.join(tmpDir.path, 'diary_test.wav');
    File(wavPath).writeAsBytesSync(List.filled(256, 1));
    addTearDown(() => tmpDir.deleteSync(recursive: true));

    Future<Map<String, Object?>> row(int id) async =>
        (await db.query('diary', where: 'id = ?', whereArgs: [id])).single;

    Future<int> insertDiary(String content) =>
        dbHelper.insertDiary(content, audioPath: wavPath, duration: 3);

    // ---- a. 未配置在线：零开销直通 ----
    final idA = await insertDiary('未配置-本地');
    final fakeA = _FakeTranscriber(result: '在线结果');
    await OnlineAsrUpgrade(
      transcriber: fakeA,
      configLoader: () async => const OnlineAsrConfig(
        enabled: false,
        provider: OnlineAsrProvider.openai,
        baseUrl: 'https://x/v1',
        model: 'm',
        apiKey: 'k',
      ),
    ).upgradeDiary(diaryId: idA, localText: '未配置-本地');
    expect(fakeA.calls, 0);
    expect((await row(idA))['content'], '未配置-本地');
    expect((await row(idA))['asr_pending'], 0);

    // ---- b. 成功替换 ----
    final idB = await insertDiary('本地结果');
    final updatedAtB0 = (await row(idB))['updated_at'] as int;
    var replacedCallbacks = 0;
    final prefsB = await SharedPreferences.getInstance();
    final bridgeBeforeB = DiarySyncBridge.current(prefsB);
    final upgraderB = OnlineAsrUpgrade(
      transcriber: _FakeTranscriber(result: '在线结果更好'),
      configLoader: _cfg,
    )..onContentReplaced = () => replacedCallbacks++;
    await upgraderB.upgradeDiary(diaryId: idB, localText: '本地结果');
    final rb = await row(idB);
    expect(rb['content'], '在线结果更好');
    expect(rb['asr_source'], 1);
    expect(rb['asr_pending'], 0);
    expect(rb['local_text'], '本地结果');
    expect(rb['updated_at'] as int, greaterThan(updatedAtB0));
    expect(replacedCallbacks, 1, reason: '替换成功只触发一次同 engine 刷新回调');
    expect(
      DiarySyncBridge.current(await SharedPreferences.getInstance()),
      bridgeBeforeB + 1,
      reason: '在线替换是用户可见内容变更，必须 bump 跨 engine 计数桥（另一侧才会刷新）',
    );

    // ---- c. 编辑冲突保护：转写"进行中"模拟用户编辑 ----
    final idC = await insertDiary('本地结果C');
    await OnlineAsrUpgrade(
      transcriber: _FakeTranscriber(
        result: '在线结果C',
        onTranscribe: (_) async {
          await dbHelper.updateDiary(idC, '用户手改的C');
        },
      ),
      configLoader: _cfg,
    ).upgradeDiary(diaryId: idC, localText: '本地结果C');
    final rc = await row(idC);
    expect(rc['content'], '用户手改的C');
    expect(rc['asr_source'], 0);
    expect(rc['asr_pending'], 0);

    // ---- d. 失败留队列 ----
    final idD = await insertDiary('本地结果D');
    await OnlineAsrUpgrade(
      transcriber: _FakeTranscriber(
        error: const OnlineTranscribeException('网络错误(401)'),
      ),
      configLoader: _cfg,
    ).upgradeDiary(diaryId: idD, localText: '本地结果D');
    final rd = await row(idD);
    expect(rd['content'], '本地结果D');
    expect(rd['asr_pending'], 1);
    expect(rd['asr_attempts'], 1);
    expect(rd['asr_source'], 0);
    // 退出队列，给 e 阶段让出干净的 pending 集
    await dbHelper.clearDiaryPendingOnline(idD);

    // ---- e. 补跑队列：按序推进，第 2 条失败整轮中止 ----
    final idE = await insertDiary('第一条-本地');
    final idF = await insertDiary('第二条-本地');
    final idG = await insertDiary('第三条-本地');
    await dbHelper.markDiaryPendingOnline(idE, '第一条-本地');
    await dbHelper.markDiaryPendingOnline(idF, '第二条-本地');
    await dbHelper.markDiaryPendingOnline(idG, '第三条-本地');
    final fakeE = _FakeTranscriber();
    var callCount = 0;
    fakeE.onTranscribe = (_) async {
      callCount++;
      if (callCount == 2) {
        throw const OnlineTranscribeException('断网');
      }
      fakeE.result = '在线结果-$callCount';
    };
    await OnlineAsrUpgrade(
      transcriber: fakeE,
      configLoader: _cfg,
    ).processPendingQueue();
    expect(callCount, 2, reason: '第 2 条失败后整轮中止，第 3 条不尝试');
    expect((await row(idE))['content'], '在线结果-1');
    expect((await row(idE))['asr_pending'], 0);
    expect((await row(idF))['content'], '第二条-本地');
    expect((await row(idF))['asr_pending'], 1);
    expect((await row(idF))['asr_attempts'], 1);
    expect((await row(idG))['asr_attempts'], 0);
    // 退出 F，给后续阶段让出干净队列（G 留 pending，f 阶段会被推进）
    await dbHelper.clearDiaryPendingOnline(idF);

    // ---- f. 用户已编辑的条目退出队列不发起转写；G 正常被推进替换 ----
    final idH = await insertDiary('本地结果H');
    await dbHelper.markDiaryPendingOnline(idH, '本地结果H');
    await dbHelper.updateDiary(idH, '用户改过了H');
    final fakeH = _FakeTranscriber();
    fakeH.onTranscribe = (_) async {
      fakeH.result = '在线结果-G';
    };
    await OnlineAsrUpgrade(
      transcriber: fakeH,
      configLoader: _cfg,
    ).processPendingQueue();
    // 队列里剩 G（pending、未编辑）与 H（已编辑）：G 转写成功，
    // H 被编辑守卫拦下不发起转写
    expect(fakeH.calls, 1, reason: '只有 G 发起转写，H 被编辑守卫跳过');
    expect((await row(idG))['content'], '在线结果-G');
    expect((await row(idH))['content'], '用户改过了H');
    expect((await row(idH))['asr_pending'], 0);

    // ---- g. attempts 达上限跳过 ----
    final idI = await insertDiary('本地结果I');
    await dbHelper.markDiaryPendingOnline(idI, '本地结果I');
    for (var i = 0; i < 5; i++) {
      await dbHelper.bumpDiaryOnlineAttempts(idI);
    }
    final fakeI = _FakeTranscriber(result: '在线结果I');
    await OnlineAsrUpgrade(
      transcriber: fakeI,
      configLoader: _cfg,
    ).processPendingQueue();
    expect(fakeI.calls, 0);
    expect((await row(idI))['asr_pending'], 1);

    // ---- h. 在线结果过完整后处理管线（清单提取）后落库 ----
    final idJ = await insertDiary('本地结果J');
    await OnlineAsrUpgrade(
      // ⚠️ ListExtractor 拆分后 <2 条不算清单（list_extractor.dart Stage 3
      // 门禁），测试输入必须给两条才会转 markdown
      transcriber: _FakeTranscriber(result: '代办买牛奶，扔垃圾'),
      configLoader: _cfg,
    ).upgradeDiary(diaryId: idJ, localText: '本地结果J');
    final rj = await row(idJ);
    expect(rj['content'], contains('- [ ] 买牛奶'));
    expect(rj['content'], contains('- [ ] 扔垃圾'));

    // ---- 用量统计：成功返回才算（b/c/e 第一条/f/h 共 5 次），失败不计 ----
    final usage = await OnlineAsrUsageStore.load(OnlineAsrProvider.openai);
    expect(usage.count, 5);
    expect(usage.seconds, 5, reason: '256 字节 WAV 不足 1 秒，按 1 秒记');
  });
}
