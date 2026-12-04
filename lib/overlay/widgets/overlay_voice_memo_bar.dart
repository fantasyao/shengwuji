import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:shengwuji_app/overlay/accessibility_overlay.dart';
import 'package:shengwuji_app/overlay/overlay_constants.dart';
import 'package:shengwuji_app/overlay/overlay_voice_memo.dart';
import 'package:shengwuji_app/overlay/widgets/voice_memo_capsule_shell.dart';
import 'package:shengwuji_app/overlay/widgets/voice_waveform.dart';

class OverlayVoiceMemoBar extends StatelessWidget {
  final OverlayVoiceMemoController controller;

  final bool dockLeft;

  final VoiceMemoCapsuleStyle capsuleStyle;

  const OverlayVoiceMemoBar({
    super.key,
    required this.controller,
    this.dockLeft = false,
    this.capsuleStyle = VoiceMemoCapsuleStyle.black,
  });

  @override
  Widget build(BuildContext context) {
    final isRecording = controller.state == OverlayVoiceMemoState.recording;
    return Align(
      alignment: dockLeft ? Alignment.centerLeft : Alignment.centerRight,
      child: isRecording
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: dockLeft
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.end,
              children: [
                _RecordingCapsule(
                  controller: controller,
                  dockLeft: dockLeft,
                  capsuleStyle: capsuleStyle,
                ),
                if (controller.showStopHint) ...[
                  const SizedBox(height: OverlayConstants.voiceMemoHintGap),
                  _StopHintPill(
                    dockLeft: dockLeft,
                    capsuleStyle: capsuleStyle,
                    singleClickStop: controller.singleClickStopEnabled,
                    ptt: controller.isPttSession,
                  ),
                ],
              ],
            )
          : _TranscribingCapsule(
              dockLeft: dockLeft,
              capsuleStyle: capsuleStyle,
            ),
    );
  }
}

class _RecordingCapsule extends StatelessWidget {
  final OverlayVoiceMemoController controller;

  final bool dockLeft;

  final VoiceMemoCapsuleStyle capsuleStyle;

  const _RecordingCapsule({
    required this.controller,
    required this.dockLeft,
    required this.capsuleStyle,
  });

  @override
  Widget build(BuildContext context) {
    final countdown = controller.silenceCountdownSeconds;
    final elapsed = math.min(
      controller.elapsedSeconds,
      OverlayConstants.voiceMemoMaxSeconds.toDouble(),
    );
    final width = math.max(
      math.min(
        OverlayConstants.voiceMemoBaseWidth +
            elapsed * OverlayConstants.voiceMemoGrowthPerSec,
        OverlayConstants.voiceMemoMaxWidth,
      ),
      countdown != null ? OverlayConstants.voiceMemoAutoStopMinWidth : 0.0,
    );
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      curve: Curves.linear,
      width: width,
      height: OverlayConstants.voiceMemoCapsuleHeight,
      margin: EdgeInsets.only(
        left: dockLeft ? OverlayConstants.voiceMemoEdgeMargin : 0,
        right: dockLeft ? 0 : OverlayConstants.voiceMemoEdgeMargin,
      ),
      child: VoiceMemoCapsuleShell(
        dockLeft: dockLeft,
        capsuleStyle: capsuleStyle,
        child: Stack(
          children: [
            Positioned.fill(
              left: dockLeft ? OverlayConstants.voiceMemoStopZoneWidth : 0,
              right: dockLeft ? 0 : OverlayConstants.voiceMemoStopZoneWidth,
              child: _buildContent(countdown, elapsed),
            ),
            Positioned(
              left: dockLeft ? OverlayConstants.voiceMemoStopZoneWidth : null,
              right: dockLeft ? null : OverlayConstants.voiceMemoStopZoneWidth,
              top: 12,
              bottom: 12,
              child: Container(width: 1, color: capsuleStyle.dividerColor),
            ),
            Positioned(
              left: dockLeft ? 0 : null,
              right: dockLeft ? null : 0,
              top: 0,
              bottom: 0,
              width: OverlayConstants.voiceMemoStopZoneWidth,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _stopRecording,
                child: Center(
                  child: Semantics(
                    label: '停止录音',
                    button: true,
                    child: Container(
                      width: OverlayConstants.voiceMemoStopVisualSize,
                      height: OverlayConstants.voiceMemoStopVisualSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: capsuleStyle.stopCircleColor,
                      ),
                      child: const Icon(
                        Icons.stop,
                        size: 16,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(int? countdown, double elapsed) {
    if (countdown != null) {
      return Center(
        child: Text(
          '$countdown 秒后自动停',
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: Colors.white,
          ),
        ),
      );
    }
    final showClock = elapsed >= OverlayConstants.voiceMemoTimerRevealSeconds;
    final clock = AnimatedContainer(
      duration: OverlayConstants.voiceMemoTimerFadeDuration,
      curve: Curves.ease,
      width: showClock ? OverlayConstants.voiceMemoTimerSlotWidth : 0,
      height: OverlayConstants.voiceMemoWaveHeight,
      alignment: Alignment.centerLeft,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.centerLeft,
          minWidth: 0,
          maxWidth: double.infinity,
          child: AnimatedOpacity(
            duration: OverlayConstants.voiceMemoTimerFadeDuration,
            curve: Curves.ease,
            opacity: showClock ? 1 : 0,
            child: SizedBox(
              width: OverlayConstants.voiceMemoTimerSlotWidth,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _formatClock(elapsed),
                  style: TextStyle(
                    fontSize: OverlayConstants.voiceMemoTimerFontSize,
                    fontWeight: FontWeight.w500,
                    color: Colors.white.withValues(
                      alpha: OverlayConstants.voiceMemoTimerOpacity,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final children = <Widget>[
      clock,
      const SizedBox(width: 4),
      Expanded(
        child: SizedBox(
          height: OverlayConstants.voiceMemoWaveHeight,
          child: VoiceWaveform(
            levels: controller.waveLevels,
            dockLeft: dockLeft,
          ),
        ),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: OverlayConstants.voiceMemoContentInset,
      ),
      child: Row(
        children: dockLeft
            ? children.reversed.toList(growable: false)
            : children,
      ),
    );
  }

  void _stopRecording() {
    AccessibilityOverlay.performHaptic('tick').ignore();
    unawaited(controller.stop());
  }

  String _formatClock(double seconds) {
    final total = seconds.floor();
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

class _TranscribingCapsule extends StatefulWidget {
  final bool dockLeft;

  final VoiceMemoCapsuleStyle capsuleStyle;

  const _TranscribingCapsule({
    required this.dockLeft,
    required this.capsuleStyle,
  });

  @override
  State<_TranscribingCapsule> createState() => _TranscribingCapsuleState();
}

class _TranscribingCapsuleState extends State<_TranscribingCapsule>
    with SingleTickerProviderStateMixin {
  late final AnimationController _dotsController;

  @override
  void initState() {
    super.initState();
    _dotsController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _dotsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: OverlayConstants.voiceMemoTranscribingWidth,
      height: OverlayConstants.voiceMemoCapsuleHeight,
      margin: EdgeInsets.only(
        left: widget.dockLeft ? OverlayConstants.voiceMemoEdgeMargin : 0,
        right: widget.dockLeft ? 0 : OverlayConstants.voiceMemoEdgeMargin,
      ),
      child: VoiceMemoCapsuleShell(
        dockLeft: widget.dockLeft,
        capsuleStyle: widget.capsuleStyle,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text(
              '转写中',
              style: TextStyle(fontSize: 14, color: Colors.white),
            ),
            const SizedBox(width: 6),
            AnimatedBuilder(
              animation: _dotsController,
              builder: (context, _) {
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < 3; i++)
                      Transform.translate(
                        offset: Offset(0, -3.5 * _dotWave(i)),
                        child: Container(
                          width: 4,
                          height: 4,
                          margin: const EdgeInsets.symmetric(horizontal: 1.5),
                          decoration: const BoxDecoration(
                            color: Colors.white70,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  double _dotWave(int i) {
    final phase = (_dotsController.value + i / 3) % 1.0;
    return phase < 0.5 ? phase * 2 : (1 - phase) * 2;
  }
}

class _StopHintPill extends StatelessWidget {
  final bool dockLeft;

  final VoiceMemoCapsuleStyle capsuleStyle;

  final bool singleClickStop;

  final bool ptt;

  const _StopHintPill({
    required this.dockLeft,
    required this.capsuleStyle,
    this.singleClickStop = false,
    this.ptt = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.only(
        left: dockLeft ? OverlayConstants.voiceMemoEdgeMargin : 0,
        right: dockLeft ? 0 : OverlayConstants.voiceMemoEdgeMargin,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: capsuleStyle.backgroundColor,
        borderRadius: BorderRadius.circular(12),
        border: capsuleStyle.borderColor == null
            ? null
            : Border.all(
                color: capsuleStyle.borderColor!,
                width: OverlayConstants.voiceMemoHintBorderWidth,
              ),
      ),
      child: Text(
        ptt
            ? '松开音量键，停止并转写'
            : singleClickStop
            ? '单击音量键，停止并转写'
            : '再次长按音量上键，停止并转写',
        style: const TextStyle(fontSize: 11, height: 1.2, color: Colors.white),
      ),
    );
  }
}
