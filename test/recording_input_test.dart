import 'package:flutter_test/flutter_test.dart';
import 'package:shengwuji_app/utils/recording_input.dart';

/// 录音输入自动档判定（2026-11-24 用户要求）
///
/// 背景：戴着耳机录音会走耳机麦（用户自评耳机麦差），但手机放兜里盲按时
/// 又需要耳机麦。「双份同时录」在 Android 上跨机型不可靠，改为开麦前按
/// 档位 + 距离传感器选一路。这里锁定纯判定逻辑，不含通道/插件调用。
void main() {
  group('自动档：传感器解算', () {
    test('遮挡且本机有传感器 → 耳机麦', () {
      expect(
        resolveRecordingInput(
          mode: RecordingInputMode.auto,
          proximityCovered: true,
          hasProximitySensor: true,
        ),
        RecordingInputMode.headset,
      );
    });

    test('未遮挡 → 手机麦', () {
      expect(
        resolveRecordingInput(
          mode: RecordingInputMode.auto,
          proximityCovered: false,
          hasProximitySensor: true,
        ),
        RecordingInputMode.builtin,
      );
    });

    test('遮挡但无传感器 → 手机麦（没有口袋依据，音质优先）', () {
      expect(
        resolveRecordingInput(
          mode: RecordingInputMode.auto,
          proximityCovered: true,
          hasProximitySensor: false,
        ),
        RecordingInputMode.builtin,
      );
    });
  });

  group('手动档：不被传感器状态覆盖', () {
    test('始终手机麦：遮挡也用手机麦', () {
      expect(
        resolveRecordingInput(
          mode: RecordingInputMode.builtin,
          proximityCovered: true,
          hasProximitySensor: true,
        ),
        RecordingInputMode.builtin,
      );
    });

    test('始终耳机麦：未遮挡也用耳机麦', () {
      expect(
        resolveRecordingInput(
          mode: RecordingInputMode.headset,
          proximityCovered: false,
          hasProximitySensor: true,
        ),
        RecordingInputMode.headset,
      );
    });
  });

  group('档位解析', () {
    test('缺失/未知值回落自动（旧版本升级无此 key）', () {
      expect(RecordingInputMode.normalize(null), RecordingInputMode.auto);
      expect(RecordingInputMode.normalize(''), RecordingInputMode.auto);
      expect(RecordingInputMode.normalize('garbage'), RecordingInputMode.auto);
    });

    test('合法值原样返回', () {
      expect(
        RecordingInputMode.normalize(RecordingInputMode.builtin.name),
        RecordingInputMode.builtin,
      );
      expect(
        RecordingInputMode.normalize(RecordingInputMode.headset.name),
        RecordingInputMode.headset,
      );
    });
  });
}
