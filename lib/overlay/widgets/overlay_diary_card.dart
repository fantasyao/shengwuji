import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:intl/intl.dart' hide TextDirection;
import '../../utils/diary_tag.dart';
import '../../utils/checklist_edit.dart';
import '../../utils/link_text.dart';
import '../../utils/note_unlock_session.dart' show kLockedMaskText;
import '../../theme/app_theme_extension.dart';
import '../overlay_constants.dart';

const double _kExpandedCheckboxHitSize = 28;
const double _kExpandedCheckboxRightGap = 8;

const double _kExpandedThumbSize = 44;
const double _kExpandedThumbGap = 8;

const double _kCollapsedTodoBadgeHGap = 6;
const double _kCollapsedTodoBadgePadH = 4;
const double _kCollapsedTodoBadgePadV = 2;
const double _kCollapsedTodoBadgeBorderW = 1.4;
const double _kCollapsedTodoBadgeRadius = 4;
const double _kCollapsedTodoBadgeFontSize = 11;

final Map<String, double> _kCollapsedTextWidthCache = <String, double>{};

int _collapsedTextWidthMeasureCount = 0;

double _measureCollapsedTextWidth(
  String text,
  TextScaler textScaler,
  String? fontFamily,
  double fontSize,
) {
  final String key =
      '$text\u0000$textScaler\u0000${fontFamily ?? ''}\u0000$fontSize';
  final double? cached = _kCollapsedTextWidthCache[key];
  if (cached != null) return cached;
  double textWidth = 0.0;
  try {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontSize: fontSize, fontFamily: fontFamily),
      ),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    );
    painter.layout();
    textWidth = painter.width;
    painter.dispose();
  } catch (_) {
    textWidth = 0.0;
  }
  if (_kCollapsedTextWidthCache.length > 512) _kCollapsedTextWidthCache.clear();
  _kCollapsedTextWidthCache[key] = textWidth;
  _collapsedTextWidthMeasureCount++;
  return textWidth;
}

class OverlayDiaryCard extends StatelessWidget {
  final Map<String, dynamic> diary;

  final double maxWidth;

  final bool expanded;

  final ValueChanged<bool>? onCheckChanged;

  final ValueChanged<int>? onChecklistToggle;

  final bool isPlayingAudio;

  final VoidCallback? onPlayToggle;

  final bool isDeleteConfirming;

  final bool isSwipeDeleteConfirming;

  final VoidCallback? onSwipeDeleteCancel;

  final VoidCallback? onDelete;
  final VoidCallback? onCopy;

  final VoidCallback? onCopyLongPress;

  final VoidCallback? onImageTap;

  final VoidCallback? onAlarm;

  final VoidCallback? onAiChat;

  final VoidCallback? onAiChatLongPress;
  final VoidCallback? onCollapse;

  final VoidCallback? onDeleteCancel;

  final bool editing;

  final TextEditingController? editController;
  final FocusNode? editFocusNode;

  final ValueChanged<int>? onTextTap;

  final VoidCallback? onLongPressText;

  final ValueChanged<String>? onLinkTap;

  final VoidCallback? onEditSave;
  final VoidCallback? onEditCancel;

  final VoidCallback? onEditInsertChecklist;

  final ValueChanged<String?>? onTagToggle;

  final bool lockedHidden;

  final VoidCallback? onLockToggle;

  final VoidCallback? onCollapseLongPress;

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  final bool dockLeft;

  final int fontSizeStep;

  final DiaryTagStyleConfig? tagStyles;

  const OverlayDiaryCard({
    super.key,
    required this.diary,
    required this.maxWidth,
    this.expanded = false,
    this.onCheckChanged,
    this.onChecklistToggle,
    this.isPlayingAudio = false,
    this.onPlayToggle,
    this.isDeleteConfirming = false,
    this.isSwipeDeleteConfirming = false,
    this.onSwipeDeleteCancel,
    this.onDelete,
    this.onCopy,
    this.onCopyLongPress,
    this.onImageTap,
    this.onAlarm,
    this.onAiChat,
    this.onAiChatLongPress,
    this.onCollapse,

    this.onCollapseLongPress,
    this.onDeleteCancel,
    this.editing = false,
    this.editController,
    this.editFocusNode,
    this.onTextTap,
    this.onLongPressText,
    this.onLinkTap,
    this.onEditSave,
    this.onEditCancel,
    this.onEditInsertChecklist,
    this.onTagToggle,
    this.lockedHidden = false,
    this.onLockToggle,
    this.onTap,
    this.onLongPress,
    this.dockLeft = false,
    this.fontSizeStep = OverlayConstants.fontSizeStepDefault,
    this.tagStyles,
  });

  @visibleForTesting
  static int get collapsedTextMeasureCount => _collapsedTextWidthMeasureCount;

  double _fs(double base) => OverlayConstants.fontScaled(base, fontSizeStep);

  DiaryTagStyleConfig get _tagStyles => tagStyles ?? DiaryTagStyles.config;

  @visibleForTesting
  static double measureCollapsedTextWidthForTest(
    String text,
    TextScaler textScaler,
    String? fontFamily, {
    double fontSize = OverlayConstants.cardCollapsedFontSize,
  }) => _measureCollapsedTextWidth(text, textScaler, fontFamily, fontSize);

  @override
  Widget build(BuildContext context) {
    if (isSwipeDeleteConfirming)
      return _buildSwipeDeleteConfirmCapsule(context);
    final content = (diary['content'] as String?) ?? '';
    final isArchived = (diary['is_archived'] as int?) == 1;
    final isPinned = (diary['is_pinned'] as int? ?? 0) == 1;
    final audioPath = (diary['audio_path'] as String?) ?? '';
    final bool showPlayButton =
        onPlayToggle != null &&
        audioPath.isNotEmpty &&
        !isArchived &&
        !lockedHidden;

    final int? todoBadgeCount;
    if (lockedHidden || isArchived || onChecklistToggle == null) {
      todoBadgeCount = null;
    } else {
      final remaining = uncheckedChecklistCount(content);
      todoBadgeCount = remaining > 0 ? remaining : null;
    }
    final collapsedText = lockedHidden
        ? kLockedMaskText
        : _collapsedDisplayText(content);
    final textScaler = MediaQuery.textScalerOf(context);
    final textFontFamily = DefaultTextStyle.of(context).style.fontFamily;
    final tag = diary['tag'] as String?;
    final Color bgColor = isArchived
        ? Colors.blueGrey.shade300.withValues(alpha: 0.5)
        : (DiaryTag.isValid(tag)
              ? _tagStyles.styleOf(tag!).color
              : OverlayConstants.defaultCardColor);

    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Align(
        alignment: dockLeft ? Alignment.centerLeft : Alignment.centerRight,
        child: AnimatedContainer(
          duration: OverlayConstants.animationDuration,
          margin: const EdgeInsets.only(
            left: 14,
            right: 14,
            bottom: OverlayConstants.cardSpacing,
          ),
          constraints: BoxConstraints(
            minWidth: OverlayConstants.cardMinWidth,
            maxWidth: expanded
                ? maxWidth
                : _estimateCollapsedWidth(
                    collapsedText,
                    showPlayButton,
                    textScaler,
                    textFontFamily,
                    todoBadgeCount,
                  ),
            minHeight: OverlayConstants.cardHeight,
          ),
          padding: EdgeInsets.symmetric(
            horizontal: OverlayConstants.cardHPadding,
            vertical: expanded ? 10 : 0,
          ),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(
              expanded
                  ? OverlayConstants.cardExpandedRadius
                  : OverlayConstants.cardHeight / 2,
            ),
            border: Border.all(
              color: Colors.white,
              width: OverlayConstants.cardBorderWidth,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15),
                blurRadius: 4,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (isPinned && !isArchived && !expanded)
                Positioned(
                  top: 0,
                  bottom: 0,
                  right:
                      -OverlayConstants.cardHPadding -
                      OverlayConstants.cardBorderWidth / 2,
                  width: OverlayConstants.cardHeight / 2,
                  child: const IgnorePointer(
                    child: CustomPaint(painter: _PinnedCapFillPainter()),
                  ),
                ),
              AnimatedSwitcher(
                duration: OverlayConstants.animationDuration,
                layoutBuilder: (currentChild, previousChildren) => Stack(
                  alignment: dockLeft ? Alignment.topLeft : Alignment.topRight,
                  children: [
                    for (final child in previousChildren)
                      IgnorePointer(child: child),
                    ?currentChild,
                  ],
                ),
                transitionBuilder: (child, animation) {
                  if (child is KeyedSubtree &&
                      child.key == const ValueKey('card-expanded')) {
                    final double collapsedWidth = _estimateCollapsedWidth(
                      collapsedText,
                      showPlayButton,
                      textScaler,
                      textFontFamily,
                      todoBadgeCount,
                    );
                    final double expandedHeight = _estimateExpandedHeight(
                      content,
                      showPlayButton,
                      textScaler,
                      textFontFamily,
                    );
                    final double frozenWidth =
                        maxWidth -
                        2 * OverlayConstants.cardHPadding -
                        2 * OverlayConstants.cardBorderWidth;
                    final double minHeightFactor =
                        (OverlayConstants.cardHeight / expandedHeight).clamp(
                          0.0,
                          1.0,
                        );
                    return FadeTransition(
                      opacity: CurvedAnimation(
                        parent: animation,
                        curve: OverlayConstants.cardFadeInInterval,
                        reverseCurve: OverlayConstants.cardFadeOutInterval,
                      ),
                      child: AnimatedBuilder(
                        animation: animation,
                        child: child,
                        builder: (context, cachedChild) {
                          final double progress =
                              animation.status == AnimationStatus.reverse
                              ? 1.0 -
                                    OverlayConstants.cardResizeCurve.transform(
                                      1.0 - animation.value,
                                    )
                              : OverlayConstants.cardResizeCurve.transform(
                                  animation.value,
                                );
                          return ClipRect(
                            clipper: _CollapseWindowClipper(
                              progress: progress,
                              targetWidth: collapsedWidth,
                              targetHeight: OverlayConstants.cardHeight,
                              alignLeft: dockLeft,
                            ),
                            child: Align(
                              alignment: dockLeft
                                  ? Alignment.topLeft
                                  : Alignment.topRight,
                              heightFactor:
                                  minHeightFactor +
                                  (1.0 - minHeightFactor) * progress,
                              child: OverflowBox(
                                alignment: dockLeft
                                    ? Alignment.topLeft
                                    : Alignment.topRight,
                                fit: OverflowBoxFit.deferToChild,
                                minWidth: frozenWidth,
                                maxWidth: frozenWidth,
                                child: cachedChild,
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  }
                  return FadeTransition(
                    opacity: CurvedAnimation(
                      parent: animation,
                      curve: OverlayConstants.cardFadeInInterval,
                      reverseCurve: OverlayConstants.cardFadeOutInterval,
                    ),
                    child: child,
                  );
                },
                child: expanded
                    ? KeyedSubtree(
                        key: const ValueKey('card-expanded'),
                        child: _buildExpandedContent(
                          content,
                          isArchived,
                          showPlayButton,
                          textScaler,
                        ),
                      )
                    : KeyedSubtree(
                        key: const ValueKey('card-collapsed'),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight:
                                OverlayConstants.cardHeight -
                                2 * OverlayConstants.cardBorderWidth,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (onCheckChanged != null) ...[
                                _buildCheckbox(
                                  isArchived,
                                  () => onCheckChanged!(!isArchived),
                                  hitSize: 24,
                                ),
                                const SizedBox(width: 4),
                              ],
                              Flexible(
                                child: Text(
                                  collapsedText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: _fs(
                                      OverlayConstants.cardCollapsedFontSize,
                                    ),
                                    color: Colors.white,
                                    decoration: isArchived
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                              ),
                              if (todoBadgeCount != null)
                                _buildTodoBadge(todoBadgeCount),
                              if (showPlayButton) ...[
                                const SizedBox(width: 10),
                                _buildPlayButton(isPlayingAudio, hitSize: 24),
                              ],
                            ],
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSwipeDeleteConfirmCapsule(BuildContext context) {
    final danger = AppThemeExtension.of(context).dangerAccent;
    return Align(
      alignment: dockLeft ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(
          left: 14,
          right: 14,
          bottom: OverlayConstants.cardSpacing,
        ),
        constraints: const BoxConstraints(
          minWidth: OverlayConstants.cardMinWidth,
          minHeight:
              OverlayConstants.cardHeight -
              2 * OverlayConstants.cardBorderWidth,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: OverlayConstants.cardHPadding,
        ),
        decoration: BoxDecoration(
          color: danger,
          borderRadius: BorderRadius.circular(OverlayConstants.cardHeight / 2),
          border: Border.all(
            color: Colors.white,
            width: OverlayConstants.cardBorderWidth,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.delete_outline, size: _fs(16), color: Colors.white),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                OverlayConstants.swipeDeleteConfirmText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: _fs(OverlayConstants.cardCollapsedFontSize),
                  height: 1.2,
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 10),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onSwipeDeleteCancel,
              child: SizedBox(
                width: 28,
                height: 28,
                child: Center(
                  child: Icon(
                    Icons.close,
                    size: 18,
                    color: onSwipeDeleteCancel == null
                        ? Colors.white38
                        : Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExpandedContent(
    String content,
    bool isArchived,
    bool showPlayButton,
    TextScaler textScaler,
  ) {
    final createdAt = DateTime.tryParse((diary['created_at'] as String?) ?? '');
    final timeText = createdAt == null
        ? ''
        : DateFormat('yyyy-MM-dd HH:mm').format(createdAt);
    final currentTag = diary['tag'] as String?;
    return AnimatedSize(
      duration: OverlayConstants.animationDuration,
      alignment: Alignment.topCenter,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    if (!editing &&
                        !lockedHidden &&
                        onCheckChanged != null &&
                        onChecklistToggle != null &&
                        hasChecklistLine(content)) ...[
                      _buildCheckbox(
                        isArchived,
                        () => onCheckChanged!(!isArchived),
                        hitSize: _kExpandedCheckboxHitSize,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          timeText,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: _fs(12),
                            color: Colors.white.withValues(alpha: 0.75),
                          ),
                        ),
                      ),
                    ),
                    if (onTagToggle != null) ...[
                      const SizedBox(width: 4),
                      for (var i = 0; i < DiaryTag.tagIds.length; i++) ...[
                        if (i > 0) const SizedBox(width: 2),
                        _buildInlineTagButton(
                          _tagStyles.styleOf(DiaryTag.tagIds[i]).icon,
                          _tagStyles.styleOf(DiaryTag.tagIds[i]).color,
                          DiaryTag.tagIds[i],
                          currentTag == DiaryTag.tagIds[i],
                        ),
                      ],
                    ],
                  ],
                ),
              ),
              if (onCollapse != null)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onCollapse,
                  onLongPress: onCollapseLongPress,
                  child: const SizedBox(
                    width: 32,
                    height: 32,
                    child: Center(
                      child: Icon(
                        Icons.expand_less,
                        size: 22,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          AnimatedSwitcher(
            duration: OverlayConstants.cardEditFadeDuration,
            layoutBuilder: (currentChild, previousChildren) => Stack(
              alignment: Alignment.centerLeft,
              children: [
                for (final child in previousChildren)
                  IgnorePointer(child: child),
                ?currentChild,
              ],
            ),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: OverlayConstants.cardFadeInInterval,
                reverseCurve: OverlayConstants.cardFadeOutInterval,
              ),
              child: child,
            ),
            child: editing
                ? KeyedSubtree(
                    key: const ValueKey('card-body-editing'),
                    child: _buildEditingBody(isArchived),
                  )
                : KeyedSubtree(
                    key: const ValueKey('card-body-viewing'),
                    child: lockedHidden
                        ? _buildLockedBody()
                        : _buildViewingBodyWithThumbnail(
                            content,
                            isArchived,
                            textScaler,
                          ),
                  ),
          ),
          if (showPlayButton) ...[
            const SizedBox(height: 8),
            IgnorePointer(
              ignoring: editing,
              child: Opacity(
                opacity: editing ? 0.4 : 1,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onPlayToggle,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildPlayButton(isPlayingAudio),
                          const SizedBox(width: 6),
                          Text(
                            '重放录音',
                            style: TextStyle(
                              fontSize: _fs(13),
                              color: Colors.white.withValues(alpha: 0.9),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Divider(color: Colors.white.withValues(alpha: 0.3), height: 1),
          const SizedBox(height: 4),
          editing
              ? _buildEditActionRow()
              : isDeleteConfirming
              ? _buildDeleteConfirmRow()
              : _buildActionRow(),
        ],
      ),
    );
  }

  Widget _buildLockedBody() {
    return Row(
      children: [
        Icon(Icons.lock, size: 15, color: Colors.white.withValues(alpha: 0.9)),
        const SizedBox(width: 8),
        Text(
          kLockedMaskText,
          style: TextStyle(
            fontSize: _fs(OverlayConstants.cardFontSize),
            height: 1.4,
            color: Colors.white.withValues(alpha: 0.95),
            letterSpacing: 2,
          ),
        ),
      ],
    );
  }

  Widget _buildViewingBodyWithThumbnail(
    String content,
    bool isArchived,
    TextScaler textScaler,
  ) {
    final imagePath = _primaryImagePath;
    final body = _buildViewingBody(content, isArchived, textScaler);
    if (imagePath == null) return body;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: body),
        const SizedBox(width: _kExpandedThumbGap),
        _buildImageThumbnail(imagePath, _imageCount),
      ],
    );
  }

  String? get _primaryImagePath {
    for (final key in const ['primary_image_path', 'image_path']) {
      final path = diary[key] as String?;
      if (path != null && path.isNotEmpty) return path;
    }
    return null;
  }

  int get _imageCount => (diary['image_count'] as num?)?.toInt() ?? 0;

  Widget _buildImageThumbnail(String imagePath, int count) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onImageTap,
      child: SizedBox(
        width: _kExpandedThumbSize,
        height: _kExpandedThumbSize,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.file(
                File(imagePath),
                fit: BoxFit.cover,
                cacheWidth: 176,
                errorBuilder: (context, error, stackTrace) => Container(
                  color: Colors.white.withValues(alpha: 0.15),
                  child: const Icon(
                    Icons.broken_image_outlined,
                    size: 20,
                    color: Colors.white70,
                  ),
                ),
              ),
            ),
            if (count > 1)
              Positioned(
                right: 2,
                bottom: 2,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.62),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '$count',
                    style: const TextStyle(
                      fontSize: 9,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildViewingBody(
    String content,
    bool isArchived,
    TextScaler textScaler,
  ) {
    if (onChecklistToggle != null && hasChecklistLine(content)) {
      return _buildChecklistViewingBody(content, isArchived, textScaler);
    }
    final double bodyFontSize = _fs(OverlayConstants.cardFontSize);
    final double fontScale = textScaler.scale(bodyFontSize) / bodyFontSize;
    final body = Text.rich(
      TextSpan(
        children: [
          if (onCheckChanged != null)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: EdgeInsets.only(
                  right: _kExpandedCheckboxRightGap / fontScale,
                ),
                child: _buildCheckbox(
                  isArchived,
                  () => onCheckChanged!(!isArchived),
                  hitSize: _kExpandedCheckboxHitSize,
                  scale: fontScale,
                ),
              ),
            ),
          ...buildLinkSpans(
            text: content,
            linkStyle: TextStyle(
              color: Colors.white,
              decoration: combineUnderline(
                isArchived ? TextDecoration.lineThrough : null,
              ),
              decorationColor: Colors.white,
            ),
            onLinkTap: onLinkTap == null
                ? null
                : (link) => onLinkTap!(link.url),
          ),
        ],
      ),
      style: TextStyle(
        fontSize: _fs(OverlayConstants.cardFontSize),
        color: Colors.white,
        height: 1.4,
        decoration: isArchived ? TextDecoration.lineThrough : null,
        decorationColor: Colors.white,
      ),
    );
    if (onTextTap == null) return body;
    return LayoutBuilder(
      builder: (context, bodyConstraints) {
        final textScaler = MediaQuery.textScalerOf(context);
        final fontFamily = DefaultTextStyle.of(context).style.fontFamily;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) => onTextTap!(
            _charOffsetAt(
              content,
              details.localPosition,
              bodyConstraints.maxWidth,
              textScaler,
              fontFamily,
            ),
          ),
          onLongPress: onLongPressText,
          child: body,
        );
      },
    );
  }

  String _collapsedDisplayText(String content) {
    return content
        .split('\n')
        .map((line) {
          final match = checklistLineRegex.firstMatch(line);
          return match != null ? match.group(2)! : line;
        })
        .join(' ');
  }

  Widget _buildTodoBadge(int count) {
    return Container(
      margin: const EdgeInsets.only(left: _kCollapsedTodoBadgeHGap),
      padding: const EdgeInsets.symmetric(
        horizontal: _kCollapsedTodoBadgePadH,
        vertical: _kCollapsedTodoBadgePadV,
      ),
      decoration: BoxDecoration(
        border: Border.all(
          color: Colors.white70,
          width: _kCollapsedTodoBadgeBorderW,
        ),
        borderRadius: BorderRadius.circular(_kCollapsedTodoBadgeRadius),
      ),
      child: Text(
        '$count',
        style: TextStyle(
          fontSize: _fs(_kCollapsedTodoBadgeFontSize),
          color: Colors.white,
          height: 1.0,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildChecklistViewingBody(
    String content,
    bool isArchived,
    TextScaler textScaler,
  ) {
    if (onTextTap == null) {
      return _buildChecklistRows(content: content, isArchived: isArchived);
    }
    return LayoutBuilder(
      builder: (context, bodyConstraints) {
        return _buildChecklistRows(
          content: content,
          isArchived: isArchived,
          bodyMaxWidth: bodyConstraints.maxWidth,
          rowTextScaler: MediaQuery.textScalerOf(context),
          rowFontFamily: DefaultTextStyle.of(context).style.fontFamily,
        );
      },
    );
  }

  Widget _checklistRowRichText(
    String text, {
    required bool checked,
    required bool isArchived,
  }) {
    return Text.rich(
      TextSpan(
        children: buildLinkSpans(
          text: text,
          linkStyle: TextStyle(
            color: Colors.white,
            decoration: combineUnderline(
              checked || isArchived ? TextDecoration.lineThrough : null,
            ),
            decorationColor: Colors.white,
          ),
          onLinkTap: onLinkTap == null ? null : (link) => onLinkTap!(link.url),
        ),
      ),
      style: TextStyle(
        fontSize: _fs(OverlayConstants.cardFontSize),
        color: checked ? Colors.white.withValues(alpha: 0.55) : Colors.white,
        height: 1.4,
        decoration: checked || isArchived ? TextDecoration.lineThrough : null,
        decorationColor: Colors.white,
      ),
    );
  }

  Widget _buildChecklistRows({
    required String content,
    required bool isArchived,
    double bodyMaxWidth = 0,
    TextScaler? rowTextScaler,
    String? rowFontFamily,
  }) {
    final lines = content.split('\n');
    final rows = <Widget>[];
    var rawOffset = 0;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final match = checklistLineRegex.firstMatch(line);
      final isChecklist = match != null;
      final checked = isChecklist && match!.group(1)!.toLowerCase() == 'x';
      final itemText = isChecklist ? match.group(2)! : line;
      double leading = 0;
      if (isChecklist) {
        leading += _kExpandedCheckboxHitSize + _kExpandedCheckboxRightGap;
      }
      final textMaxWidth = (bodyMaxWidth - leading).clamp(0.0, double.infinity);
      final rawOffsetBase = isChecklist
          ? rawOffset + checklistPrefixUnchecked.length
          : rawOffset;

      Widget textWidget = _checklistRowRichText(
        itemText,
        checked: checked,
        isArchived: isArchived,
      );
      if (onTextTap != null && rowTextScaler != null) {
        textWidget = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) {
            var inLine = 0;
            try {
              final painter = TextPainter(
                text: TextSpan(
                  text: itemText,
                  style: TextStyle(
                    fontSize: _fs(OverlayConstants.cardFontSize),
                    height: 1.4,
                    fontFamily: rowFontFamily,
                  ),
                ),
                textDirection: TextDirection.ltr,
                textScaler: rowTextScaler,
              );
              painter.layout(maxWidth: textMaxWidth);
              inLine = painter
                  .getPositionForOffset(details.localPosition)
                  .offset;
              painter.dispose();
            } catch (_) {
              inLine = itemText.length;
            }
            onTextTap!((rawOffsetBase + inLine).clamp(0, content.length));
          },
          onLongPress: onLongPressText,
          child: textWidget,
        );
      }

      rows.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isChecklist) ...[
                _buildCheckbox(
                  checked,
                  () => onChecklistToggle!(i),
                  hitSize: _kExpandedCheckboxHitSize,
                ),
                const SizedBox(width: _kExpandedCheckboxRightGap),
              ],
              Expanded(child: textWidget),
            ],
          ),
        ),
      );
      rawOffset += line.length + 1;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: rows,
    );
  }

  int _charOffsetAt(
    String content,
    Offset localPosition,
    double maxWidth,
    TextScaler textScaler,
    String? fontFamily,
  ) {
    try {
      final hasCheckbox = onCheckChanged != null;
      final painter = TextPainter(
        text: TextSpan(
          children: [
            if (hasCheckbox)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: SizedBox(
                  width: _kExpandedCheckboxHitSize + _kExpandedCheckboxRightGap,
                  height: _kExpandedCheckboxHitSize,
                ),
              ),
            TextSpan(text: content),
          ],
          style: TextStyle(
            fontSize: _fs(OverlayConstants.cardFontSize),
            height: 1.4,
            fontFamily: fontFamily,
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      );
      if (hasCheckbox) {
        painter.setPlaceholderDimensions([
          PlaceholderDimensions(
            size: Size(
              _kExpandedCheckboxHitSize + _kExpandedCheckboxRightGap,
              _kExpandedCheckboxHitSize,
            ),
            alignment: PlaceholderAlignment.middle,
          ),
        ]);
      }
      painter.layout(maxWidth: maxWidth);
      if (localPosition.dy < 0 || localPosition.dy > painter.height) {
        return content.length;
      }
      final rawOffset = painter.getPositionForOffset(localPosition).offset;
      final offset = hasCheckbox ? rawOffset - 1 : rawOffset;
      if (offset <= 0 && hasCheckbox) return -1;
      return offset.clamp(0, content.length);
    } catch (_) {
      return content.length;
    }
  }

  double _estimateCollapsedWidth(
    String content,
    bool showPlayButton,
    TextScaler textScaler,
    String? fontFamily, [
    int? todoBadgeCount,
  ]) {
    final textWidth = _measureCollapsedTextWidth(
      content,
      textScaler,
      fontFamily,
      _fs(OverlayConstants.cardCollapsedFontSize),
    );
    final double badgeWidth = todoBadgeCount == null
        ? 0
        : _kCollapsedTodoBadgeHGap +
              2 * _kCollapsedTodoBadgePadH +
              2 * _kCollapsedTodoBadgeBorderW +
              _measureCollapsedTextWidth(
                '$todoBadgeCount',
                textScaler,
                fontFamily,
                _fs(_kCollapsedTodoBadgeFontSize),
              );
    final double raw =
        2 * OverlayConstants.cardHPadding +
        2 * OverlayConstants.cardBorderWidth +
        (onCheckChanged != null ? 24 + 4 : 0) +
        textWidth +
        badgeWidth +
        (showPlayButton ? 10 + 24 : 0);
    return (raw + 4).clamp(OverlayConstants.cardMinWidth, maxWidth).toDouble();
  }

  double _estimateExpandedHeight(
    String content,
    bool showPlayButton,
    TextScaler textScaler,
    String? fontFamily,
  ) {
    double bodyH = 0;
    try {
      final hasThumb = !lockedHidden && _primaryImagePath != null;
      final double thumbWidth = hasThumb
          ? _kExpandedThumbSize + _kExpandedThumbGap
          : 0;
      final double bodyMaxWidth =
          maxWidth -
          2 * OverlayConstants.cardHPadding -
          2 * OverlayConstants.cardBorderWidth -
          thumbWidth;
      if (!lockedHidden &&
          onChecklistToggle != null &&
          hasChecklistLine(content)) {
        final lines = content.split('\n');
        for (var i = 0; i < lines.length; i++) {
          final match = checklistLineRegex.firstMatch(lines[i]);
          double leading = 0;
          if (match != null) {
            leading += _kExpandedCheckboxHitSize + _kExpandedCheckboxRightGap;
          }
          final painter = TextPainter(
            text: TextSpan(
              text: match != null ? match.group(2)! : lines[i],
              style: TextStyle(
                fontSize: _fs(OverlayConstants.cardFontSize),
                height: 1.4,
                fontFamily: fontFamily,
              ),
            ),
            textDirection: TextDirection.ltr,
            textScaler: textScaler,
          );
          painter.layout(
            maxWidth: (bodyMaxWidth - leading).clamp(0.0, double.infinity),
          );
          bodyH += painter.height + 4;
          painter.dispose();
        }
      } else {
        final hasCheckbox = onCheckChanged != null;
        final painter = TextPainter(
          text: TextSpan(
            children: [
              if (hasCheckbox)
                const WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: SizedBox(
                    width:
                        _kExpandedCheckboxHitSize + _kExpandedCheckboxRightGap,
                    height: _kExpandedCheckboxHitSize,
                  ),
                ),
              TextSpan(text: content),
            ],
            style: TextStyle(
              fontSize: _fs(OverlayConstants.cardFontSize),
              height: 1.4,
              fontFamily: fontFamily,
            ),
          ),
          textDirection: TextDirection.ltr,
          textScaler: textScaler,
        );
        if (hasCheckbox) {
          painter.setPlaceholderDimensions([
            const PlaceholderDimensions(
              size: Size(
                _kExpandedCheckboxHitSize + _kExpandedCheckboxRightGap,
                _kExpandedCheckboxHitSize,
              ),
              alignment: PlaceholderAlignment.middle,
            ),
          ]);
        }
        painter.layout(maxWidth: bodyMaxWidth);
        bodyH = painter.height;
        painter.dispose();
      }
      if (hasThumb && bodyH < _kExpandedThumbSize) {
        bodyH = _kExpandedThumbSize;
      }
    } catch (_) {
      bodyH = 0;
    }
    final double timeRowH = (onCollapse != null || onTagToggle != null)
        ? 32
        : 17;
    final double audioRowH = showPlayButton ? 8 + 40 : 0;
    const double actionRowH = 8 + 1 + 4 + 40;
    return timeRowH + 4 + bodyH + audioRowH + actionRowH + 10;
  }

  Widget _buildEditingBody(bool isArchived) {
    final textField = TextField(
      controller: editController,
      focusNode: editFocusNode,
      maxLines: null,
      keyboardType: TextInputType.multiline,
      cursorColor: Colors.white,
      style: TextStyle(
        fontSize: _fs(OverlayConstants.cardFontSize),
        color: Colors.white,
        height: 1.4,
      ),
      decoration: const InputDecoration.collapsed(hintText: null),
    );
    if (onCheckChanged == null) return textField;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IgnorePointer(
          child: Opacity(
            opacity: 0.4,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _buildCheckbox(isArchived, () {}, hitSize: 28),
            ),
          ),
        ),
        Expanded(child: textField),
      ],
    );
  }

  Widget _buildActionRow() {
    final content = (diary['content'] as String?) ?? '';
    final isArchived = (diary['is_archived'] as int?) == 1;
    final showAiChat = onAiChat != null && content.isNotEmpty && !isArchived;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        if (onDelete != null)
          _buildActionButton(Icons.delete_outline, onDelete),
        _buildActionButton(Icons.alarm, onAlarm),
        if (onCopy != null)
          _buildActionButton(Icons.copy, onCopy, onLongPress: onCopyLongPress),
        if (showAiChat)
          _buildActionButton(
            Icons.chat_bubble_outline,
            onAiChat,
            onLongPress: onAiChatLongPress,
          ),
        if (onLockToggle != null)
          _buildActionButton(
            (diary['is_locked'] as int?) == 1 ? Icons.lock : Icons.lock_open,
            onLockToggle,
          ),
      ],
    );
  }

  Widget _buildEditActionRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _buildActionButton(Icons.close, onEditCancel),
        if (onEditInsertChecklist != null)
          _buildActionButton(Icons.check_box_outlined, onEditInsertChecklist),
        _buildActionButton(Icons.check, onEditSave),
      ],
    );
  }

  Widget _buildDeleteConfirmRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        Text(
          '确认删除？',
          style: TextStyle(
            fontSize: _fs(13),
            color: Colors.white.withValues(alpha: 0.9),
          ),
        ),
        _buildActionButton(Icons.check, onDelete),
        _buildActionButton(Icons.close, onDeleteCancel),
      ],
    );
  }

  Widget _buildInlineTagButton(
    IconData icon,
    Color color,
    String tag,
    bool selected,
  ) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onTagToggle?.call(selected ? null : tag),
      child: SizedBox(
        width: 28,
        height: 32,
        child: Center(
          child: selected
              ? Container(
                  width: 24,
                  height: 24,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white,
                  ),
                  child: Icon(icon, size: 15, color: color),
                )
              : Icon(icon, size: 17, color: Colors.white),
        ),
      ),
    );
  }

  Widget _buildActionButton(
    IconData icon,
    VoidCallback? onTap, {
    VoidCallback? onLongPress,
  }) {
    final enabled = onTap != null || onLongPress != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: SizedBox(
        width: 40,
        height: 40,
        child: Center(
          child: Icon(
            icon,
            size: 20,
            color: enabled ? Colors.white : Colors.white38,
          ),
        ),
      ),
    );
  }

  Widget _buildCheckbox(
    bool isArchived,
    VoidCallback onTap, {
    double hitSize = 40,
    double scale = 1,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: hitSize / scale,
        height: hitSize / scale,
        child: Center(
          child: AnimatedContainer(
            duration: OverlayConstants.animationDuration,
            width: 20 / scale,
            height: 20 / scale,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isArchived ? Colors.white : Colors.transparent,
              border: Border.all(
                color: isArchived ? Colors.white : Colors.white70,
                width: 1.8 / scale,
              ),
            ),
            child: isArchived
                ? Icon(
                    Icons.check,
                    size: 14 / scale,
                    color: Colors.blueGrey.shade700,
                  )
                : null,
          ),
        ),
      ),
    );
  }

  Widget _buildPlayButton(
    bool isPlaying, {
    double hitSize = OverlayConstants.cardPlayButtonHitSize,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onPlayToggle,
      child: SizedBox(
        width: hitSize,
        height: hitSize,
        child: Center(
          child: Container(
            width: OverlayConstants.cardPlayButtonSize,
            height: OverlayConstants.cardPlayButtonSize,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
            ),
            child: Icon(
              isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: OverlayConstants.cardPlayIconSize,
              color: Colors.blueGrey.shade700,
            ),
          ),
        ),
      ),
    );
  }
}

class _CollapseWindowClipper extends CustomClipper<Rect> {
  final double progress;

  final double targetWidth;

  final double targetHeight;

  final bool alignLeft;

  const _CollapseWindowClipper({
    required this.progress,
    required this.targetWidth,
    required this.targetHeight,
    this.alignLeft = false,
  });

  @override
  Rect getClip(Size size) {
    final double w = targetWidth + (size.width - targetWidth) * progress;
    final double h = targetHeight + (size.height - targetHeight) * progress;
    return alignLeft
        ? Rect.fromLTWH(0.0, 0.0, w, h)
        : Rect.fromLTWH(size.width - w, 0.0, w, h);
  }

  @override
  bool shouldReclip(_CollapseWindowClipper oldClipper) =>
      progress != oldClipper.progress ||
      targetWidth != oldClipper.targetWidth ||
      targetHeight != oldClipper.targetHeight ||
      alignLeft != oldClipper.alignLeft;
}

const double _pinCapArcStartFraction = 0.2;

@visibleForTesting
({double centerX, double radius, double clipX}) pinnedCapGeometry(
  double layerHeight,
) {
  final centerX = OverlayConstants.cardBorderWidth / 2;
  final radius = layerHeight / 2;
  final cutAngle = (0.5 - _pinCapArcStartFraction) * math.pi;
  return (
    centerX: centerX,
    radius: radius,
    clipX: centerX + radius * math.cos(cutAngle),
  );
}

class _PinnedCapFillPainter extends CustomPainter {
  const _PinnedCapFillPainter();

  static const Color _red = Color(0xFFE57373);

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    if (h > OverlayConstants.cardHeight + 0.5) return;
    final geometry = pinnedCapGeometry(h);
    final center = Offset(geometry.centerX, h / 2);
    canvas.save();
    canvas.clipRect(
      Rect.fromLTRB(geometry.clipX, -1, size.width + 1, size.height + 1),
    );
    canvas.drawCircle(center, geometry.radius, Paint()..color = _red);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PinnedCapFillPainter oldDelegate) => false;
}
