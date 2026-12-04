import '../app_logger.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import '../models/time_entity.dart';
import '../theme/app_theme_extension.dart';
import '../utils/link_text.dart';

class TimeAwareText extends StatefulWidget {
  final String text;
  final List<TimeEntity> timeEntities;
  final TextStyle? baseStyle;
  final Function(TimeEntity)? onTimeTap;

  final ValueChanged<Uri>? onLinkTap;

  final int? maxLines;
  final TextOverflow? overflow;

  const TimeAwareText({
    super.key,
    required this.text,
    required this.timeEntities,
    this.baseStyle,
    this.onTimeTap,
    this.onLinkTap,
    this.maxLines,
    this.overflow,
  });

  @override
  State<TimeAwareText> createState() => _TimeAwareTextState();
}

class _TimeAwareTextState extends State<TimeAwareText> {
  TimeEntity? _hoveredEntity;

  @override
  Widget build(BuildContext context) {
    final links = widget.onLinkTap == null
        ? const <TextLink>[]
        : findTextLinks(widget.text);
    if (widget.timeEntities.isEmpty && links.isEmpty) {
      return Text(
        widget.text,
        style: widget.baseStyle,
        maxLines: widget.maxLines,
        overflow: widget.overflow,
      );
    }

    final ext = AppThemeExtension.of(context);

    final sortedEntities = List<TimeEntity>.from(widget.timeEntities)
      ..sort((a, b) => a.start.compareTo(b.start));
    final timeCandidates = sortedEntities.where((entity) {
      return !links.any(
        (link) => entity.start < link.end && entity.end > link.start,
      );
    }).toList();

    final ranges = <({int start, int end, TimeEntity? time, TextLink? link})>[
      for (final entity in timeCandidates)
        (start: entity.start, end: entity.end, time: entity, link: null),
      for (final link in links)
        (start: link.start, end: link.end, time: null, link: link),
    ]..sort((a, b) => a.start.compareTo(b.start));

    final spans = <TextSpan>[];
    int lastEnd = 0;

    for (final range in ranges) {
      if (range.start < lastEnd) continue;

      if (range.start > lastEnd) {
        spans.add(
          TextSpan(
            text: widget.text.substring(lastEnd, range.start),
            style: widget.baseStyle,
          ),
        );
      }

      final entity = range.time;
      final link = range.link;
      if (link != null) {
        final linkStyle = (widget.baseStyle ?? const TextStyle()).copyWith(
          color: ext.linkColor,
          decoration: combineUnderline(widget.baseStyle?.decoration),
          decorationColor: ext.linkColor,
        );
        final recognizer = TapGestureRecognizer()
          ..onTap = () => widget.onLinkTap?.call(Uri.parse(link.url));
        spans.add(
          TextSpan(text: link.raw, style: linkStyle, recognizer: recognizer),
        );
      } else if (entity != null) {
        final isHovered = identical(_hoveredEntity, entity);
        final gestureRecognizer = TapGestureRecognizer()
          ..onTap = () => _handleTimeTap(entity);

        gestureRecognizer.onTapDown = (_) {
          setState(() => _hoveredEntity = entity);
        };
        gestureRecognizer.onTapUp = (_) {
          setState(() => _hoveredEntity = null);
        };
        gestureRecognizer.onTapCancel = () {
          setState(() => _hoveredEntity = null);
        };

        spans.add(
          TextSpan(
            text: entity.text,
            style: (widget.baseStyle ?? const TextStyle()).copyWith(
              color: ext.timeHighlight,
              fontWeight: FontWeight.bold,
              backgroundColor: isHovered
                  ? Color.lerp(ext.timeHighlightBg, ext.timeHighlight, 0.4)
                  : ext.timeHighlightBg,
              decoration: TextDecoration.underline,
              decorationColor: ext.timeHighlight,
            ),
            recognizer: gestureRecognizer,
          ),
        );
      }

      lastEnd = range.end;
    }

    if (lastEnd < widget.text.length) {
      spans.add(
        TextSpan(text: widget.text.substring(lastEnd), style: widget.baseStyle),
      );
    }

    return Text.rich(
      TextSpan(children: spans),
      maxLines: widget.maxLines,
      overflow: widget.overflow,
    );
  }

  void _handleTimeTap(TimeEntity entity) {
    log('点击时间: ${entity.text} -> ${entity.value}');
    widget.onTimeTap?.call(entity);
  }
}
