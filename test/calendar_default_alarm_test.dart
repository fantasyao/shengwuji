// 新建提醒默认响铃设置回归测试（2026-11-09）：
// 缺省恒开（历史行为）+ 读写往返（SharedPreferences 持久化）。
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shengwuji_app/utils/calendar_default_alarm.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('缺省 = 默认响铃开（历史行为，已有用户零变化）', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await CalendarDefaultAlarm.defaultEnabled(), true);
  });

  test('读写往返：关→写→读回关，再开→读回开', () async {
    SharedPreferences.setMockInitialValues({});
    await CalendarDefaultAlarm.setDefaultEnabled(false);
    expect(await CalendarDefaultAlarm.defaultEnabled(), false);
    await CalendarDefaultAlarm.setDefaultEnabled(true);
    expect(await CalendarDefaultAlarm.defaultEnabled(), true);
  });

  test('读的就是 flutter.calendar_default_alarm_on 这个 key（手改/备份恢复可对上）', () async {
    SharedPreferences.setMockInitialValues({
      'flutter.calendar_default_alarm_on': false,
    });
    expect(await CalendarDefaultAlarm.defaultEnabled(), false);
  });
}
