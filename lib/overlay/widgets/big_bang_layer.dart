import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart';

import '../accessibility_overlay.dart';
import '../big_bang_tokenizer.dart';
import '../overlay_constants.dart';

class BigBangLayer extends StatefulWidget {
  final String text;

  final List<BigBangToken>? initialTokens;

  final int fontSizeStep;

  final double topInset;

  final VoidCallback onClose;

  final Future<bool> Function(String text) onCopy;

  final Future<bool> Function(String text)? onSearch;

  final void Function(String type)? onHaptic;

  final bool? isDark;

  const BigBangLayer({
    super.key,
    required this.text,
    this.initialTokens,
    this.fontSizeStep = 0,
    this.topInset = OverlayConstants.panelHeaderTopPadding,
    required this.onClose,
    required this.onCopy,
    this.onSearch,
    this.onHaptic,
    this.isDark,
  });

  @override
  State<BigBangLayer> createState() => _BigBangLayerState();
}

class _BigBangLayerState extends State<BigBangLayer> {
  List<BigBangToken>? _tokens;
  final Set<int> _selected = {};

  final GlobalKey _areaKey = GlobalKey();
  List<GlobalKey> _tokenKeys = const [];
  final Map<int, Rect> _rects = {};

  int? _pressedToken;
  Offset _downPosition = Offset.zero;
  int? _dragAnchor;
  Set<int> _dragBase = const {};
  bool _dragDeselect = false;
  bool _scrollLocked = false;

  bool _copying = false;
  bool _searching = false;
  DateTime _lastTick = DateTime.fromMillisecondsSinceEpoch(0);

  static Color _primaryText(bool d) =>
      d ? Colors.white.withValues(alpha: 0.87) : Colors.black87;
  static Color _secondaryText(bool d) => d ? Colors.white38 : Colors.black38;
  static Color _actionText(bool d) => d ? Colors.white60 : Colors.black54;
  static Color _unselectedBg(bool d) => d
      ? Colors.white.withValues(alpha: 0.07)
      : Colors.black.withValues(alpha: 0.05);
  static Color _unselectedBorder(bool d) => d
      ? Colors.white.withValues(alpha: 0.14)
      : Colors.black.withValues(alpha: 0.10);
  static Color _disabledBg(bool d) => d
      ? Colors.white.withValues(alpha: 0.08)
      : Colors.black.withValues(alpha: 0.06);
  static Color _disabledIcon(bool d) => d ? Colors.white30 : Colors.black26;
  static Color _barBg(bool d) => d
      ? Colors.white.withValues(alpha: 0.06)
      : Colors.black.withValues(alpha: 0.05);
  static Color _barBorder(bool d) => d
      ? Colors.white.withValues(alpha: 0.10)
      : Colors.black.withValues(alpha: 0.08);

  @override
  void initState() {
    super.initState();
    if (widget.initialTokens != null) {
      _tokens = widget.initialTokens;
      _prepareKeys();
      _scheduleRecacheRects();
    } else {
      _loadTokens();
    }
  }

  Future<void> _loadTokens() async {
    final tokens = await BigBangTokenizer.tokenize(widget.text);
    if (!mounted) return;
    setState(() => _tokens = tokens);
    _prepareKeys();
    _scheduleRecacheRects();
  }

  void _prepareKeys() {
    _tokenKeys = [for (var i = 0; i < _tokens!.length; i++) GlobalKey()];
    _rects.clear();
  }

  void _scheduleRecacheRects() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _recacheRects());
  }

  void _recacheRects() {
    if (!mounted || _tokens == null) return;
    final areaBox = _areaKey.currentContext?.findRenderObject() as RenderBox?;
    if (areaBox == null || !areaBox.hasSize) return;
    _rects.clear();
    for (var i = 0; i < _tokenKeys.length; i++) {
      if (!_tokens![i].selectable) continue;
      final box =
          _tokenKeys[i].currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      final topLeft = box.localToGlobal(Offset.zero, ancestor: areaBox);
      _rects[i] = (topLeft & box.size).inflate(2);
    }
  }

  int? _hitToken(Offset globalPosition) {
    final areaBox = _areaKey.currentContext?.findRenderObject() as RenderBox?;
    if (areaBox == null) return null;
    final local = areaBox.globalToLocal(globalPosition);
    for (final entry in _rects.entries) {
      if (entry.value.contains(local)) return entry.key;
    }
    return null;
  }

  void _tick() {
    final now = DateTime.now();
    if (now.difference(_lastTick).inMilliseconds < 40) return;
    _lastTick = now;
    (widget.onHaptic ?? AccessibilityOverlay.performHaptic)('tick');
  }

  void _toggle(int i) {
    setState(() {
      if (!_selected.remove(i)) _selected.add(i);
    });
    _tick();
  }

  bool _applyRange(int a, int b) {
    final lo = math.min(a, b), hi = math.max(a, b);
    final range = [
      for (var i = lo; i <= hi; i++)
        if (_tokens![i].selectable) i,
    ];
    final next = <int>{..._dragBase};
    if (_dragDeselect) {
      next.removeAll(range);
    } else {
      next.addAll(range);
    }
    if (next.length == _selected.length && next.containsAll(_selected)) {
      return false;
    }
    setState(
      () => _selected
        ..clear()
        ..addAll(next),
    );
    return true;
  }

  void _onPointerDown(PointerDownEvent e) {
    _pressedToken = _hitToken(e.position);
    _downPosition = e.position;
    _dragAnchor = null;
    if (_pressedToken != null && !_scrollLocked) {
      setState(() => _scrollLocked = true);
    }
  }

  void _onPointerMove(PointerMoveEvent e) {
    final pressed = _pressedToken;
    if (pressed == null) return;
    if (_dragAnchor == null) {
      if ((e.position - _downPosition).distance < kTouchSlop) return;
      _dragAnchor = pressed;
      _dragBase = {..._selected};
      _dragDeselect = _dragBase.contains(pressed);
    }
    final idx = _hitToken(e.position) ?? _dragAnchor!;
    if (_applyRange(_dragAnchor!, idx)) _tick();
  }

  void _onPointerUpOrCancel() {
    _pressedToken = null;
    _dragAnchor = null;
    _dragBase = const {};
    _dragDeselect = false;
    if (_scrollLocked) setState(() => _scrollLocked = false);
  }

  Future<void> _doCopy() async {
    final text = BigBangTokenizer.joinSelected(_tokens!, _selected);
    if (text.isEmpty || _copying) return;
    _copying = true;
    final ok = await widget.onCopy(text);
    if (!mounted) return;
    _copying = false;
    if (ok) widget.onClose();
  }

  Future<void> _doSearch() async {
    final onSearch = widget.onSearch;
    if (onSearch == null) return;
    final text = BigBangTokenizer.joinSelected(_tokens!, _selected);
    if (text.isEmpty || _searching) return;
    _searching = true;
    _tick();
    final ok = await onSearch(text);
    if (!mounted) return;
    _searching = false;
    if (ok) widget.onClose();
  }

  int get _selectedCharCount =>
      _selected.fold(0, (sum, i) => sum + _tokens![i].text.length);

  bool get _canExplode =>
      _tokens != null &&
      _selected.any((i) => _tokens![i].text.runes.length > 1);

  void _doExplode() {
    if (!_canExplode) return;
    final old = _tokens!;
    final indices = _selected.toList()..sort();
    final next = <BigBangToken>[];
    final nextSelected = <int>{};
    var cursor = 0;
    for (final i in indices) {
      while (cursor < i) {
        next.add(old[cursor++]);
      }
      for (final p in BigBangTokenizer.explodeToChars(old[i].text)) {
        if (p.selectable) nextSelected.add(next.length);
        next.add(p);
      }
      cursor = i + 1;
    }
    while (cursor < old.length) {
      next.add(old[cursor++]);
    }
    setState(() {
      _tokens = next;
      _selected
        ..clear()
        ..addAll(nextSelected);
      _scrollLocked = false;
    });
    _pressedToken = null;
    _dragAnchor = null;
    _dragBase = const {};
    _dragDeselect = false;
    _prepareKeys();
    _scheduleRecacheRects();
    _tick();
  }

  @override
  Widget build(BuildContext context) {
    final isDark =
        widget.isDark ?? Theme.of(context).brightness == Brightness.dark;
    final fs = OverlayConstants.fontScaled(
      OverlayConstants.bigBangFontSize,
      widget.fontSizeStep,
    );
    return Column(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {},
          child: Container(
            width: double.infinity,
            height: widget.topInset,
            color: OverlayConstants.bigBangScrimColor,
          ),
        ),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: Container(
              color: OverlayConstants.bigBangScrimColor,
              child: Material(
                color: isDark
                    ? OverlayConstants.bigBangBackgroundDark
                    : OverlayConstants.bigBangBackground,
                borderRadius: BorderRadius.circular(
                  OverlayConstants.bigBangCornerRadius,
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    _buildTopBar(isDark),
                    Expanded(
                      child: _tokens == null
                          ? Center(
                              child: Text(
                                '分词中…',
                                style: TextStyle(
                                  color: _secondaryText(isDark),
                                  fontSize: 14,
                                ),
                              ),
                            )
                          : _buildTokenArea(fs, isDark),
                    ),
                    _buildBottomBar(isDark),
                  ],
                ),
              ),
            ),
          ),
        ),
        _buildCloseStrip(),
      ],
    );
  }

  Widget _buildCloseStrip() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onClose,
      child: Container(
        width: double.infinity,
        height: 48,
        color: OverlayConstants.bigBangScrimColor,
        child: Center(
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.55),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
            ),
            child: const Icon(Icons.close, color: Colors.white70, size: 18),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(bool isDark) {
    final count = _tokens == null ? 0 : _selectedCharCount;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          const SizedBox(width: 8),
          Text(
            '大爆炸',
            style: TextStyle(color: _primaryText(isDark), fontSize: 14),
          ),
          const SizedBox(width: 10),
          Text(
            '已选 $count 字',
            style: TextStyle(color: _secondaryText(isDark), fontSize: 12),
          ),
          const Spacer(),
          _buildTopAction(isDark, '全选', () {
            setState(
              () => _selected
                ..clear()
                ..addAll([
                  for (var i = 0; i < _tokens!.length; i++)
                    if (_tokens![i].selectable) i,
                ]),
            );
            _tick();
          }),
          _buildTopAction(isDark, '清空', () {
            if (_selected.isEmpty) return;
            setState(_selected.clear);
            _tick();
          }),
          IconButton(
            icon: Icon(Icons.close, color: _actionText(isDark), size: 22),
            tooltip: '关闭',
            onPressed: widget.onClose,
          ),
        ],
      ),
    );
  }

  Widget _buildTopAction(bool isDark, String label, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _tokens == null ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Text(
          label,
          style: TextStyle(color: _actionText(isDark), fontSize: 13),
        ),
      ),
    );
  }

  Widget _buildTokenArea(double fs, bool isDark) {
    return Listener(
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: (_) => _onPointerUpOrCancel(),
      onPointerCancel: (_) => _onPointerUpOrCancel(),
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          physics: _scrollLocked
              ? const NeverScrollableScrollPhysics()
              : const ClampingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(0, constraints.maxHeight - 24),
            ),
            child: Center(
              child: SizedBox(
                key: _areaKey,
                width: double.infinity,
                child: Wrap(
                  children: [
                    for (var i = 0; i < _tokens!.length; i++)
                      _buildToken(i, fs, isDark),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildToken(int i, double fs, bool isDark) {
    final token = _tokens![i];
    if (BigBangTokenizer.isWhitespace(token.text)) {
      return const SizedBox(width: 6);
    }
    if (!token.selectable) {
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 1, vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Text(
          token.text,
          style: TextStyle(
            color: _secondaryText(isDark),
            fontSize: fs,
            height: 1.2,
          ),
        ),
      );
    }
    final selected = _selected.contains(i);
    return GestureDetector(
      onTap: () => _toggle(i),
      child: Container(
        key: _tokenKeys[i],
        margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? OverlayConstants.defaultCardColor
              : _unselectedBg(isDark),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? OverlayConstants.defaultCardColor
                : _unselectedBorder(isDark),
          ),
        ),
        child: Text(
          token.text,
          style: TextStyle(
            color: selected ? Colors.white : _primaryText(isDark),
            fontSize: fs,
            height: 1.2,
          ),
        ),
      ),
    );
  }

  Widget _buildCapsuleIcon({
    required IconData icon,
    required String tooltip,
    required bool enabled,
    required VoidCallback onTap,
    required bool isDark,
  }) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onTap : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: enabled
                ? OverlayConstants.defaultCardColor
                : _disabledBg(isDark),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Icon(
            icon,
            size: 20,
            color: enabled ? Colors.white : _disabledIcon(isDark),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar(bool isDark) {
    final hasSelection = _tokens != null && _selected.isNotEmpty;
    final preview = _tokens == null
        ? ''
        : BigBangTokenizer.joinSelected(_tokens!, _selected);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: _barBg(isDark),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _barBorder(isDark)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              hasSelection ? preview : '点选或滑动选择词块',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: hasSelection
                    ? _primaryText(isDark)
                    : _secondaryText(isDark),
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(width: 12),
          _buildCapsuleIcon(
            icon: Icons.content_cut,
            tooltip: '再炸成单字',
            enabled: _canExplode,
            onTap: _doExplode,
            isDark: isDark,
          ),
          if (widget.onSearch != null) ...[
            const SizedBox(width: 8),
            _buildCapsuleIcon(
              icon: Icons.search,
              tooltip: '搜索',
              enabled: hasSelection,
              onTap: _doSearch,
              isDark: isDark,
            ),
          ],
          const SizedBox(width: 8),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: hasSelection ? _doCopy : null,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
              decoration: BoxDecoration(
                color: hasSelection
                    ? OverlayConstants.defaultCardColor
                    : _disabledBg(isDark),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '复制',
                style: TextStyle(
                  color: hasSelection ? Colors.white : _secondaryText(isDark),
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
