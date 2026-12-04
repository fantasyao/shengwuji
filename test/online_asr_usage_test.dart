// 在线识别用量统计单测（SharedPreferences mock，不碰真实存储）。
//
// 覆盖：初始为零 / 按服务商分开累计 / 按自然月隔离 / 不足 1 秒按 1 秒记
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shengwuji_app/online_asr/online_asr_config.dart';
import 'package:shengwuji_app/online_asr/online_asr_usage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('初始为零', () async {
    final usage = await OnlineAsrUsageStore.load(OnlineAsrProvider.openai);
    expect(usage.count, 0);
    expect(usage.seconds, 0);
  });

  test('按服务商分开累计次数与时长', () async {
    await OnlineAsrUsageStore.record(
      OnlineAsrProvider.tencent,
      audioSeconds: 12.3,
    );
    await OnlineAsrUsageStore.record(
      OnlineAsrProvider.tencent,
      audioSeconds: 0.5,
    );
    await OnlineAsrUsageStore.record(
      OnlineAsrProvider.openai,
      audioSeconds: 30,
    );

    final tencent = await OnlineAsrUsageStore.load(OnlineAsrProvider.tencent);
    final openai = await OnlineAsrUsageStore.load(OnlineAsrProvider.openai);
    expect(tencent.count, 2);
    expect(tencent.seconds, 14, reason: '每次单独向上取整：13 + 1');
    expect(openai.count, 1);
    expect(openai.seconds, 30);
  });

  test('不足 1 秒与非法时长按 1 秒记', () async {
    await OnlineAsrUsageStore.record(
      OnlineAsrProvider.volcengine,
      audioSeconds: 0,
    );
    final usage = await OnlineAsrUsageStore.load(OnlineAsrProvider.volcengine);
    expect(usage.count, 1);
    expect(usage.seconds, 1);
  });

  test('按本机日期自然月隔离，跨月自动归零', () async {
    final nov = DateTime(2026, 11, 30, 23, 59);
    final dec = DateTime(2026, 12, 1, 0, 1);
    await OnlineAsrUsageStore.record(
      OnlineAsrProvider.aliyun,
      audioSeconds: 5,
      now: nov,
    );
    expect(
      (await OnlineAsrUsageStore.load(
        OnlineAsrProvider.aliyun,
        now: nov,
      )).count,
      1,
    );
    final nextMonth = await OnlineAsrUsageStore.load(
      OnlineAsrProvider.aliyun,
      now: dec,
    );
    expect(nextMonth.count, 0);
    expect(nextMonth.seconds, 0);
  });
}
