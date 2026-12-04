import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';

class OverlayImagePreview extends StatefulWidget {
  const OverlayImagePreview({
    super.key,
    required this.imagePaths,
    required this.onClose,
    this.initialIndex = 0,
    this.ownImagePath,
    this.onOwnImageDelete,
    this.onForeignImageTap,
  });

  final List<String> imagePaths;
  final int initialIndex;
  final VoidCallback onClose;

  final String? ownImagePath;

  final VoidCallback? onOwnImageDelete;

  final VoidCallback? onForeignImageTap;

  @visibleForTesting
  static Future<void> Function(String imagePath)? debugSaveOverride;

  @override
  State<OverlayImagePreview> createState() => _OverlayImagePreviewState();
}

const double _kSwipeDismissDistance = 88;

class _OverlayImagePreviewState extends State<OverlayImagePreview> {
  late final PageController _pageController;
  final TransformationController _transform = TransformationController();

  final Set<int> _pointers = <int>{};

  Offset? _swipeStart;

  Offset? _pageSwipeStart;
  double _pageSwipeDx = 0;
  double _pageSwipeDy = 0;

  double _swipeDx = 0;

  late int _index;

  bool _deleteConfirming = false;

  bool _zoomed = false;

  bool _saving = false;

  String? _saveFeedback;
  Timer? _saveFeedbackTimer;

  int get _count => widget.imagePaths.length;

  bool get _canDeleteOwn =>
      widget.onOwnImageDelete != null &&
      widget.ownImagePath != null &&
      widget.imagePaths.contains(widget.ownImagePath);

  bool get _currentIsOwn =>
      _index < _count && widget.imagePaths[_index] == widget.ownImagePath;

  void _onTapDelete() {
    if (_currentIsOwn) {
      setState(() => _deleteConfirming = true);
      return;
    }
    widget.onForeignImageTap?.call();
  }

  @override
  void initState() {
    super.initState();
    final maxIndex = _count == 0 ? 0 : _count - 1;
    _index = widget.initialIndex.clamp(0, maxIndex);
    _pageController = PageController(initialPage: _index);
    _transform.addListener(_onTransformChanged);
  }

  @override
  void dispose() {
    _transform.removeListener(_onTransformChanged);
    _transform.dispose();
    _pageController.dispose();
    _saveFeedbackTimer?.cancel();
    super.dispose();
  }

  void _onTransformChanged() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  void _onPointerDown(PointerDownEvent event) {
    _pointers.add(event.pointer);
    if (_pointers.length > 1) {
      _swipeStart = null;
      _pageSwipeStart = null;
      _resetSwipeDx();
      return;
    }
    if (_zoomed) {
      _swipeStart = null;
      _pageSwipeStart = null;
      return;
    }
    if (_count > 1) {
      _pageSwipeStart = event.position;
      _pageSwipeDx = 0;
      _pageSwipeDy = 0;
      return;
    }
    _swipeStart = event.position;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_count > 1) {
      final start = _pageSwipeStart;
      if (start == null || _pointers.length != 1) return;
      _pageSwipeDx = event.position.dx - start.dx;
      _pageSwipeDy = event.position.dy - start.dy;
      return;
    }
    final start = _swipeStart;
    if (start == null || _pointers.length != 1) return;
    final dx = event.position.dx - start.dx;
    final dy = event.position.dy - start.dy;
    if (dx <= 0 || dx.abs() < dy.abs()) {
      _resetSwipeDx();
      return;
    }
    setState(() => _swipeDx = dx);
  }

  void _onPointerUp(PointerUpEvent event) {
    _pointers.remove(event.pointer);
    if (_count > 1) {
      _finishPageSwipe();
      return;
    }
    _finishSwipe();
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _pointers.remove(event.pointer);
    _swipeStart = null;
    _pageSwipeStart = null;
    _pageSwipeDx = 0;
    _pageSwipeDy = 0;
    _resetSwipeDx();
  }

  static const double _kPageSwipeDistance = 56;

  void _finishPageSwipe() {
    final start = _pageSwipeStart;
    _pageSwipeStart = null;
    if (start == null) return;
    final dx = _pageSwipeDx;
    final dy = _pageSwipeDy;
    _pageSwipeDx = 0;
    _pageSwipeDy = 0;
    if (dx.abs() < _kPageSwipeDistance || dx.abs() <= dy.abs()) return;
    _goToPage(dx < 0 ? _index + 1 : _index - 1);
  }

  void _goToPage(int index) {
    if (index < 0 || index >= _count) return;
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  void _finishSwipe() {
    if (_swipeStart == null) return;
    _swipeStart = null;
    if (_swipeDx >= _kSwipeDismissDistance) {
      widget.onClose();
      return;
    }
    _resetSwipeDx();
  }

  void _resetSwipeDx() {
    if (_swipeDx == 0) return;
    setState(() => _swipeDx = 0);
  }

  void _onPageChanged(int index) {
    _transform.value = Matrix4.identity();
    _saveFeedbackTimer?.cancel();
    setState(() {
      _index = index;
      _deleteConfirming = false;
      _saveFeedback = null;
      _saving = false;
    });
  }

  Future<void> _saveToGallery() async {
    if (_saving || _index >= _count) return;
    final path = widget.imagePaths[_index];
    setState(() => _saving = true);
    try {
      final override = OverlayImagePreview.debugSaveOverride;
      if (override != null) {
        await override(path);
      } else if (await Gal.hasAccess() || await Gal.requestAccess()) {
        await Gal.putImage(path);
      } else {
        print('❌ [OverlayImagePreview] 保存图片被拒：未授权存储权限');
        _showSaveFeedback('未授权存储权限，无法保存');
        return;
      }
      print('✓ [OverlayImagePreview] 图片已保存到相册: $path');
      _showSaveFeedback('已保存到相册');
    } catch (e) {
      print('❌ [OverlayImagePreview] 保存图片到相册失败: $e');
      _showSaveFeedback('保存失败，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showSaveFeedback(String text) {
    _saveFeedbackTimer?.cancel();
    setState(() => _saveFeedback = text);
    _saveFeedbackTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _saveFeedback = null);
    });
  }

  Widget _buildDeleteSlot() {
    if (!_canDeleteOwn) return const SizedBox(width: 48, height: 48);
    if (!_deleteConfirming) {
      return _buildTopButton(Icons.delete_outline, _onTapDelete);
    }
    return Row(
      key: const Key('imageDeleteConfirm'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '确认删除？',
          style: TextStyle(
            fontSize: 13,
            color: Colors.white.withValues(alpha: 0.9),
          ),
        ),
        _buildTopButton(Icons.check, widget.onOwnImageDelete),
        _buildTopButton(
          Icons.close,
          () => setState(() => _deleteConfirming = false),
        ),
      ],
    );
  }

  Widget _buildTopButton(IconData icon, VoidCallback? onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 48,
        height: 48,
        child: Center(child: Icon(icon, size: 26, color: Colors.white)),
      ),
    );
  }

  Widget _buildPage(String path) {
    return InteractiveViewer(
      transformationController: _transform,
      minScale: 1,
      maxScale: 4,
      panEnabled: _zoomed,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onClose,
        child: Center(
          child: Image.file(
            File(path),
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => const Icon(
              Icons.broken_image_outlined,
              size: 48,
              color: Colors.white70,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSaveBar() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 20,
            child: _saveFeedback == null
                ? null
                : Text(
                    _saveFeedback!,
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.white.withValues(alpha: 0.95),
                    ),
                  ),
          ),
          GestureDetector(
            key: const Key('imageSaveButton'),
            behavior: HitTestBehavior.opaque,
            onTap: _saving ? null : _saveToGallery,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.save_alt,
                    size: 18,
                    color: Colors.white.withValues(alpha: _saving ? 0.5 : 1),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _saving ? '正在保存…' : '保存到相册',
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.white.withValues(alpha: _saving ? 0.5 : 1),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onClose,
              child: Container(color: Colors.black.withValues(alpha: 0.92)),
            ),
          ),
          SafeArea(
            child: AnimatedContainer(
              duration: _swipeStart == null
                  ? const Duration(milliseconds: 160)
                  : Duration.zero,
              curve: Curves.easeOut,
              transform: Matrix4.translationValues(_swipeDx, 0, 0),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _buildDeleteSlot(),
                        _buildTopButton(Icons.close, widget.onClose),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Stack(
                      children: [
                        PageView.builder(
                          controller: _pageController,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _count,
                          onPageChanged: _onPageChanged,
                          itemBuilder: (context, index) =>
                              _buildPage(widget.imagePaths[index]),
                        ),
                        if (_count > 1)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 16,
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.55),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  '${_index + 1} / $_count',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.white,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  _buildSaveBar(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
