import 'package:flutter/material.dart';
import '../overlay_constants.dart';

class OverlayHandle extends StatefulWidget {
  const OverlayHandle({
    super.key,
    required this.onTap,
    required this.onSwipeInward,
    this.dockLeft = false,
    this.sizePercent = OverlayConstants.handleSizeDefaultPercent,
    this.theme = HandleTheme.duo,
    this.onDragStart,
    this.onDragUpdate,
    this.onDragEnd,
    this.onDragCancel,
  });

  final VoidCallback onTap;

  final VoidCallback onSwipeInward;

  final bool dockLeft;

  final int sizePercent;

  final HandleTheme theme;

  final VoidCallback? onDragStart;

  final ValueChanged<double>? onDragUpdate;

  final VoidCallback? onDragEnd;

  final VoidCallback? onDragCancel;

  @override
  State<OverlayHandle> createState() => _OverlayHandleState();
}

class _OverlayHandleState extends State<OverlayHandle> {
  bool _dragging = false;

  bool _willExpand = false;

  void _onLongPressStart(LongPressStartDetails details) {
    setState(() => _dragging = true);
    widget.onDragStart?.call();
  }

  void _onLongPressMoveUpdate(LongPressMoveUpdateDetails details) {
    if (!_dragging) return;
    widget.onDragUpdate?.call(details.offsetFromOrigin.dy);
  }

  void _onLongPressEnd(LongPressEndDetails details) {
    if (!_dragging) return;
    setState(() => _dragging = false);
    widget.onDragEnd?.call();
  }

  void _onLongPressCancel() {
    if (!_dragging) return;
    setState(() => _dragging = false);
    widget.onDragCancel?.call();
  }

  @override
  void dispose() {
    if (_dragging) widget.onDragCancel?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final capsuleWidth = OverlayConstants.handleCapsuleWidth(
      widget.sizePercent,
    );
    final capsuleHeight = OverlayConstants.handleCapsuleHeight(
      widget.sizePercent,
    );
    final mini = OverlayConstants.isMiniHandleSize(widget.sizePercent);
    final theme = widget.theme;
    final showLabel = OverlayConstants.handleShowsLabel(
      widget.sizePercent,
      theme,
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onHorizontalDragUpdate: (details) {
        if (OverlayConstants.swipeExceeds(
          details.primaryDelta,
          towardLeft: !widget.dockLeft,
        )) {
          _willExpand = true;
        }
      },
      onHorizontalDragEnd: (_) {
        if (_willExpand) {
          _willExpand = false;
          widget.onSwipeInward();
        }
      },
      onHorizontalDragCancel: () => _willExpand = false,
      onLongPressStart: _onLongPressStart,
      onLongPressMoveUpdate: _onLongPressMoveUpdate,
      onLongPressEnd: _onLongPressEnd,
      onLongPressCancel: _onLongPressCancel,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: OverlayConstants.handleInsetHorizontalOf(
            widget.sizePercent,
          ),
          vertical: OverlayConstants.handleInsetVerticalOf(widget.sizePercent),
        ),
        child: AnimatedOpacity(
          duration: OverlayConstants.animationDuration,
          opacity: _dragging ? 1.0 : OverlayConstants.handleRestingOpacity,
          child: AnimatedContainer(
            duration: OverlayConstants.animationDuration,
            width: capsuleWidth,
            height: capsuleHeight,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  theme.capsuleTopColor,
                  theme.capsuleTopColor,
                  theme.capsuleBottomColor,
                  theme.capsuleBottomColor,
                ],
                stops: const [0.0, 0.5, 0.5, 1.0],
              ),
              borderRadius: BorderRadius.circular(capsuleWidth / 2),
              border: Border.all(
                color: Colors.white,
                width: _dragging ? 2.0 : OverlayConstants.cardBorderWidth,
              ),
            ),
            child: theme.isPill3d
                ? Stack(
                    children: [
                      Positioned(
                        left: 0,
                        right: 0,
                        top: capsuleHeight / 2 - 0.5,
                        child: Container(
                          height: 1,
                          color: OverlayConstants.handleSeamColor,
                        ),
                      ),
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              capsuleWidth / 2,
                            ),
                            gradient: const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color(0x00000000),
                                Color(0x14000000),
                                Color(0x33000000),
                              ],
                              stops: [0.0, 0.5, 1.0],
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: capsuleWidth * 0.14,
                        top: capsuleHeight * 0.07,
                        width: capsuleWidth * 0.2,
                        height: capsuleHeight * 0.6,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              capsuleWidth * 0.1,
                            ),
                            gradient: const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xA6FFFFFF), Color(0x00FFFFFF)],
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : Column(
                    children: [
                      Expanded(
                        child: Center(
                          child: theme.showsIcon
                              ? Icon(
                                  Icons.bolt,
                                  size: mini
                                      ? OverlayConstants.handleIconSizeMini
                                      : OverlayConstants.handleIconSize,
                                  color: theme.iconColor,
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                      Container(
                        width: double.infinity,
                        height: 1,
                        color: OverlayConstants.handleSeamColor,
                      ),
                      Expanded(
                        child: Center(
                          child: showLabel
                              ? Text(
                                  OverlayConstants.handleLabel.characters.join(
                                    '\n',
                                  ),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: OverlayConstants.handleFontSize,
                                    height: 1.25,
                                    fontWeight: FontWeight.w500,
                                    color: theme.labelColor,
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
