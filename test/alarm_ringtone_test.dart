// 闹钟铃声设置逻辑回归测试（2026-11-08 B+C 方案）：
// prefs 读写往返 + 展示名解析（空/内置 key/未知内置 key/自定义 URI）。
// 通道方法（openSystemPicker/preview）依赖原生，不在单元测试范围。
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shengwuji_app/utils/alarm_ringtone.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('选中源读写往返（SharedPreferences 持久化）', () async {
    SharedPreferences.setMockInitialValues({});
    // 缺省 = 跟随系统默认
    expect(await AlarmRingtone.selectedSource(), '');
    // 写内置铃声
    await AlarmRingtone.setSelectedSource('builtin:chime');
    expect(await AlarmRingtone.selectedSource(), 'builtin:chime');
    // 覆盖写自定义 URI
    await AlarmRingtone.setSelectedSource('content://media/internal/audio/media/99');
    expect(
      await AlarmRingtone.selectedSource(),
      'content://media/internal/audio/media/99',
    );
  });

  test('展示名解析：默认/内置/未知内置 key/自定义 URI', () {
    expect(AlarmRingtone.displayName(''), '跟随系统默认');
    for (final tone in AlarmRingtone.kBuiltinTones) {
      expect(
        AlarmRingtone.displayName('builtin:${tone.key}'),
        tone.name,
        reason: '内置 key ${tone.key} 应解析出清单名',
      );
    }
    // 未知 key（升级后清单变更/手改 prefs）：不裸奔 key 值，兜底「内置铃声」
    expect(AlarmRingtone.displayName('builtin:nonexistent'), '内置铃声');
    // 自定义 URI
    expect(AlarmRingtone.displayName('content://media/internal/audio/media/1'),
        '自定义铃声');
  });
}
