import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shengwuji_app/overlay/overlay_constants.dart';
import 'package:shengwuji_app/overlay/overlay_voice_memo.dart';
import 'package:shengwuji_app/overlay/widgets/overlay_voice_memo_bar.dart';
import 'package:shengwuji_app/overlay/widgets/voice_waveform.dart';

Uint8List _pcm16(List<int> samples) {
  final bytes = ByteData(samples.length * 2);
  for (var i = 0; i < samples.length; i++) {
    bytes.setInt16(i * 2, samples[i], Endian.little);
  }
  return bytes.buffer.asUint8List();
}

void main() {
  group('PCM16 振幅映射', () {
    test('静音取地板值', () {
      expect(
        OverlayVoiceMemoController.waveformLevelForPcm16(Uint8List(200)),
        OverlayConstants.voiceMemoWaveFloor,
      );
      expect(
        OverlayVoiceMemoController.waveformLevelForPcm16(Uint8List(0)),
        OverlayConstants.voiceMemoWaveFloor,
      );
    });

    test('满幅削顶到 1.0，轻声高于地板且低于大声', () {
      final loud = OverlayVoiceMemoController.waveformLevelForPcm16(
        _pcm16(List<int>.filled(80, 16384)),
      );
      final quiet = OverlayVoiceMemoController.waveformLevelForPcm16(
        _pcm16(List<int>.filled(80, 200)),
      );
      expect(loud, 1.0);
      expect(quiet, greaterThan(OverlayConstants.voiceMemoWaveFloor));
      expect(quiet, lessThan(loud));
    });

    test('小端解析与奇数尾字节', () {
      final level = OverlayVoiceMemoController.waveformLevelForPcm16(
        Uint8List.fromList([0x00, 0x40, 0x7f]),
      );
      expect(level, greaterThan(OverlayConstants.voiceMemoWaveFloor));
    });
  });

  group('VoiceWaveform', () {
    test('重绘判定按数据而非列表身份', () {
      const a = VoiceWaveformPainter(levels: [0.2, 0.6], dockLeft: false);
      const b = VoiceWaveformPainter(levels: [0.2, 0.6], dockLeft: false);
      const c = VoiceWaveformPainter(levels: [0.2, 0.7], dockLeft: false);
      const d = VoiceWaveformPainter(levels: [0.2, 0.6], dockLeft: true);
      expect(b.shouldRepaint(a), isFalse);
      expect(c.shouldRepaint(a), isTrue);
      expect(d.shouldRepaint(a), isTrue);
    });

    testWidgets('0 电平与超窄宽度不抛异常', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 0,
                  height: OverlayConstants.voiceMemoWaveHeight,
                  child: VoiceWaveform(levels: []),
                ),
                SizedBox(
                  width: 40,
                  height: OverlayConstants.voiceMemoWaveHeight,
                  child: VoiceWaveform(levels: [0.1]),
                ),
                SizedBox(
                  width: 300,
                  height: OverlayConstants.voiceMemoWaveHeight,
                  child: VoiceWaveform(levels: [0.3, 0.9, 0.5], dockLeft: true),
                ),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(VoiceWaveform), findsNWidgets(3));
    });
  });

  testWidgets('录音胶囊开录即显示声纹，转写态不渲染', (tester) async {
    final bar = find.byType(OverlayVoiceMemoBar);
    final controller = OverlayVoiceMemoController()
      ..setStateForTest(OverlayVoiceMemoState.recording)
      ..setWaveLevelsForTest([0.2, 0.6, 0.9]);

    Future<void> pump() => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: OverlayVoiceMemoBar(controller: controller)),
      ),
    );

    await pump();
    await tester.pump();

    final wave = tester.widget<VoiceWaveform>(
      find.descendant(of: bar, matching: find.byType(VoiceWaveform)),
    );
    expect(wave.levels, [0.2, 0.6, 0.9]);
    expect(wave.dockLeft, isFalse);
    expect(tester.takeException(), isNull);

    controller.setStateForTest(OverlayVoiceMemoState.transcribing);
    await pump();
    await tester.pump();
    expect(
      find.descendant(of: bar, matching: find.byType(VoiceWaveform)),
      findsNothing,
    );
  });
}
