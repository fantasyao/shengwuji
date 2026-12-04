import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme_extension.dart';
import 'neu_widgets.dart';

class DiaryFloatingButton extends StatefulWidget {
  final bool modelAvailable;
  final bool isReady;
  final bool isListening;
  final bool isProcessing;

  final bool isLockedRecording;

  final bool isSilenceCountdown;

  final String statusText;

  final VoidCallback onStartListening;
  final VoidCallback onStopListening;

  final VoidCallback onNewTextNote;

  const DiaryFloatingButton({
    super.key,
    required this.modelAvailable,
    required this.isReady,
    required this.isListening,
    required this.isProcessing,
    required this.isLockedRecording,
    this.isSilenceCountdown = false,
    required this.statusText,
    required this.onStartListening,
    required this.onStopListening,
    required this.onNewTextNote,
  });

  @override
  State<DiaryFloatingButton> createState() => _DiaryFloatingButtonState();
}

class _DiaryFloatingButtonState extends State<DiaryFloatingButton> {
  static const double _kSwipeThreshold = 70.0;
  static const double _kSwipeVelocity = 250.0;
  static const double _kMaxDragDistance = 72.0;
  static const double _kAaDamping = 0.65;
  static const double _kAaAppearStart = 10.0;
  static const double _kAaAppearFull = 35.0;
  static const double _kAaTriggerScale = 1.08;
  static const double _kMicTriggerScale = 0.96;

  double _dragOffset = 0.0;
  double _dragOffsetX = 0.0;
  bool _isDragging = false;
  bool _isTriggered = false;

  void _resetSwipeState() {
    _isDragging = false;
    _dragOffset = 0.0;
    _dragOffsetX = 0.0;
    _isTriggered = false;
  }

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);

    final bool isNeu = ext.isNeumorphic;
    Color btnColor = ext.fabReady;
    Widget btnChild = Icon(
      Icons.mic,
      color: isNeu ? ext.primary : ext.fabContentColor,
      size: 46,
    );

    if (!widget.isReady && !widget.modelAvailable) {
      btnColor = ext.fabDisabled;
      btnChild = Icon(
        Icons.mic,
        color: isNeu ? ext.textHint : ext.fabContentColor,
        size: 46,
      );
    } else if (widget.isListening) {
      btnColor = ext.fabRecording;
      btnChild = Icon(
        Icons.fiber_manual_record,
        color: isNeu ? ext.fabRecording : ext.fabContentColor,
        size: 46,
      );
    } else if (widget.isProcessing) {
      btnColor = ext.fabProcessing;
      btnChild = SizedBox(
        width: 40,
        height: 40,
        child: CircularProgressIndicator(
          color: isNeu ? ext.fabProcessing : ext.fabContentColor,
          strokeWidth: 3,
        ),
      );
    } else {
      btnChild = Icon(
        Icons.mic,
        color: isNeu ? ext.primary : ext.fabContentColor,
        size: 46,
      );
    }

    return Positioned(
      left: 0,
      right: 0,
      bottom: 90,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onVerticalDragStart: (details) {
              if (widget.isLockedRecording) return;
              setState(() {
                _isDragging = true;
                _dragOffset = 0.0;
                _dragOffsetX = 0.0;
                _isTriggered = false;
              });
            },
            onVerticalDragUpdate: (details) {
              if (!_isDragging) return;
              final newOffset = (_dragOffset + details.delta.dy).clamp(
                -_kMaxDragDistance,
                _kMaxDragDistance,
              );
              final upDistance = (-newOffset).clamp(0.0, _kMaxDragDistance);
              final willTrigger = upDistance >= _kSwipeThreshold;
              if (willTrigger && !_isTriggered) {
                HapticFeedback.lightImpact();
              }
              setState(() {
                _dragOffsetX += details.delta.dx;
                if (_dragOffsetX.abs() > 24.0) {
                  _resetSwipeState();
                  return;
                }
                _dragOffset = newOffset;
                _isTriggered = willTrigger;
              });
            },
            onVerticalDragEnd: (details) {
              if (!_isDragging) return;
              final shouldTrigger =
                  _isTriggered ||
                  (details.primaryVelocity ?? 0) < -_kSwipeVelocity;

              if (shouldTrigger && !widget.isLockedRecording) {
                setState(_resetSwipeState);
                widget.onNewTextNote();
                return;
              }

              setState(_resetSwipeState);
            },
            onVerticalDragCancel: () {
              if (!_isDragging) return;
              setState(_resetSwipeState);
            },
            child: SizedBox(
              width: 94,
              height: 94,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 96,
                    child: Center(child: _buildAaBadge(ext)),
                  ),
                  AnimatedScale(
                    scale: _isTriggered ? _kMicTriggerScale : 1.0,
                    duration: const Duration(milliseconds: 120),
                    child: isNeu
                        ? GestureDetector(
                            onTap: () {
                              if (widget.isLockedRecording) {
                                widget.onStopListening();
                              }
                            },
                            onLongPressStart: (_) {
                              if (!widget.isLockedRecording) {
                                widget.onStartListening();
                              }
                            },
                            onLongPressEnd: (_) {
                              if (!widget.isLockedRecording) {
                                widget.onStopListening();
                              }
                            },
                            child: NeuVoiceFab(size: 94, child: btnChild),
                          )
                        : AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: 94,
                            height: 94,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: btnColor,
                              boxShadow: ext.fabClayShadow,
                            ),
                            child: GestureDetector(
                              onTap: () {
                                if (widget.isLockedRecording) {
                                  widget.onStopListening();
                                }
                              },
                              onLongPressStart: (_) {
                                if (!widget.isLockedRecording) {
                                  widget.onStartListening();
                                }
                              },
                              onLongPressEnd: (_) {
                                if (!widget.isLockedRecording) {
                                  widget.onStopListening();
                                }
                              },
                              child: Center(child: btnChild),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 22,
            child: Center(
              child: Text(
                _isTriggered
                    ? '松手新建文本笔记'
                    : (widget.isSilenceCountdown && widget.statusText.isNotEmpty
                          ? widget.statusText
                          : (widget.isLockedRecording
                                ? '点击停止'
                                : widget.statusText)),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.fontFamily,
                  fontSize: 16,
                  color: ext.textHint,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAaBadge(AppThemeExtension ext) {
    final distance = (-_dragOffset).clamp(0.0, _kMaxDragDistance);
    final visualOffset = distance * _kAaDamping;
    final opacity =
        ((distance - _kAaAppearStart) / (_kAaAppearFull - _kAaAppearStart))
            .clamp(0.0, 1.0);
    final Duration animDur = _isDragging
        ? Duration.zero
        : const Duration(milliseconds: 180);

    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: opacity,
        duration: animDur,
        child: AnimatedContainer(
          transform: Matrix4.translationValues(0, -visualOffset, 0),
          duration: animDur,
          child: AnimatedScale(
            scale: _isTriggered ? _kAaTriggerScale : 1.0,
            duration: const Duration(milliseconds: 120),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: ext.fabReady.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.keyboard_arrow_up, size: 18, color: ext.fabReady),
                  const SizedBox(width: 2),
                  Text(
                    'Aa',
                    style: TextStyle(
                      fontFamily: Theme.of(
                        context,
                      ).textTheme.bodyMedium?.fontFamily,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: ext.fabReady,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 120),
                    child: _isTriggered
                        ? Padding(
                            key: const ValueKey('aa-check'),
                            padding: const EdgeInsets.only(left: 3),
                            child: Icon(
                              Icons.check,
                              size: 16,
                              color: ext.fabReady,
                            ),
                          )
                        : const SizedBox.shrink(key: ValueKey('aa-no-check')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
