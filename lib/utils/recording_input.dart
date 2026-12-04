import 'dart:io';

import 'package:flutter/services.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum RecordingInputMode {
  auto('自动'),
  builtin('手机麦克风'),
  headset('耳机麦克风');

  const RecordingInputMode(this.label);

  final String label;

  static const String prefKey = 'recording_input_mode';

  static RecordingInputMode normalize(String? raw) {
    for (final mode in values) {
      if (mode.name == raw) return mode;
    }
    return auto;
  }
}

class RecordingInputStatus {
  const RecordingInputStatus({
    required this.mode,
    required this.effective,
    required this.hasProximitySensor,
    required this.proximityCovered,
  });

  final RecordingInputMode mode;

  final RecordingInputMode effective;

  final bool hasProximitySensor;
  final bool proximityCovered;
}

RecordingInputMode resolveRecordingInput({
  required RecordingInputMode mode,
  required bool proximityCovered,
  required bool hasProximitySensor,
}) {
  if (mode != RecordingInputMode.auto) return mode;
  return proximityCovered && hasProximitySensor
      ? RecordingInputMode.headset
      : RecordingInputMode.builtin;
}

Future<RecordingInputStatus> readRecordingInputStatus({
  required MethodChannel channel,
}) async {
  final prefs = await SharedPreferences.getInstance();
  try {
    await prefs.reload();
  } catch (_) {}
  final mode = RecordingInputMode.normalize(
    prefs.getString(RecordingInputMode.prefKey),
  );

  var covered = false;
  var hasSensor = false;
  if (mode == RecordingInputMode.auto) {
    try {
      final raw = await channel.invokeMethod<Map<dynamic, dynamic>>(
        'getProximityState',
      );
      covered = raw?['covered'] == true;
      hasSensor = raw?['hasSensor'] == true;
    } catch (e) {
      print('⚠️ [RecordingInput] 读取距离传感器失败（按未遮挡/手机麦兜底）: $e');
    }
  }

  return RecordingInputStatus(
    mode: mode,
    effective: resolveRecordingInput(
      mode: mode,
      proximityCovered: covered,
      hasProximitySensor: hasSensor,
    ),
    hasProximitySensor: hasSensor,
    proximityCovered: covered,
  );
}

Future<RecordConfig> buildRecordingConfig({
  required AudioRecorder recorder,
  required MethodChannel channel,
}) async {
  final status = await readRecordingInputStatus(channel: channel);
  final useBuiltin = status.effective == RecordingInputMode.builtin;
  final device = useBuiltin ? await _findBuiltinMic(recorder) : null;

  final sensorText = status.hasProximitySensor
      ? (status.proximityCovered ? '遮挡' : '未遮挡')
      : '无传感器';
  print(
    '🎙️ [RecordingInput] 档位=${status.mode.label} 实际=${status.effective.label} '
    '传感器=$sensorText 指定设备=${device?.label ?? "系统默认"}',
  );

  return RecordConfig(
    encoder: AudioEncoder.pcm16bits,
    sampleRate: 16000,
    numChannels: 1,
    device: device,
    androidConfig: AndroidRecordConfig(manageBluetooth: !useBuiltin),
  );
}

const String _builtinMicLabelFragment = 'built-in microphone';

Future<InputDevice?> _findBuiltinMic(AudioRecorder recorder) async {
  if (!Platform.isAndroid) return null;
  try {
    final devices = await recorder.listInputDevices();
    for (final device in devices) {
      if (device.label.toLowerCase().contains(_builtinMicLabelFragment)) {
        return device;
      }
    }
    print('⚠️ [RecordingInput] 未枚举到内置麦克风，仅用 manageBluetooth=false 兜底');
  } catch (e) {
    print('⚠️ [RecordingInput] 枚举输入设备失败（仅用 manageBluetooth=false 兜底）: $e');
  }
  return null;
}
