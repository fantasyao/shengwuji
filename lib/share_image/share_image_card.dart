library;

import 'dart:io';

import 'package:flutter/material.dart';

import '../utils/checklist_edit.dart';
import 'share_image_data.dart';

const double kShareImageCardWidth = 540;

const double kShareImageExportPixelRatio = 3;

const double _kAttachmentGap = 12;
const double _kAttachmentInnerGap = 12;
const double _kAttachmentRadius = 8;

const double _kPlainPaddingX = 46;
const double _kPlainPaddingTop = 58;
const double _kPlainPaddingBottom = 48;
const double _kSlateBandPaddingX = 30;
const double _kDayPartPaddingX = 46;

const double _kDayPartMinProgressWidth = 48;

enum ShareImageTemplate {
  quote('引文章节'),
  calendar('日历渐变'),
  pink('粉色极简'),
  olive('橄榄绿卡片'),
  mono('极简白绿'),
  mint('薄荷便签'),
  receipt('小票'),
  plain('白纸黑字'),
  slate('场记板'),
  daypart('时段色卡');

  const ShareImageTemplate(this.label);

  final String label;

  static ShareImageTemplate fromId(String id) {
    for (final t in ShareImageTemplate.values) {
      if (t.id == id) return t;
    }
    return availableShareImageTemplates().first;
  }

  String get id => name;
}

typedef ShareImageCardBuilder = Widget Function(ShareImageData data);

final Map<ShareImageTemplate, ShareImageCardBuilder> _cardBuilders = {
  ShareImageTemplate.plain: _plainCard,
  ShareImageTemplate.slate: _slateCard,
  ShareImageTemplate.daypart: _dayPartCard,
};

void registerShareImageCard(
  ShareImageTemplate template,
  ShareImageCardBuilder builder,
) {
  _cardBuilders[template] = builder;
}

bool _replicaRegistrationTried = false;

void _ensureReplicaCardsRegistered() {
  if (_replicaRegistrationTried) return;
  _replicaRegistrationTried = true;
}

List<ShareImageTemplate> availableShareImageTemplates() {
  _ensureReplicaCardsRegistered();
  return [
    for (final t in ShareImageTemplate.values)
      if (_cardBuilders.containsKey(t)) t,
  ];
}

Widget buildShareImageCard(ShareImageTemplate template, ShareImageData data) {
  _ensureReplicaCardsRegistered();
  final builder =
      _cardBuilders[template] ??
      _cardBuilders[availableShareImageTemplates().first]!;
  return builder(data);
}

Widget shareImageBody(
  ShareImageData data, {
  required double fontSize,
  required double height,
  required Color color,
  double letterSpacing = 0.5,
}) {
  final content = data.content;
  if (!hasChecklistLine(content)) {
    return Text(
      content,
      style: TextStyle(
        fontSize: fontSize,
        height: height,
        color: color,
        letterSpacing: letterSpacing,
      ),
    );
  }
  final lines = content.split('\n');
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < lines.length; i++)
        ...() {
          final match = checklistLineRegex.firstMatch(lines[i]);
          if (match == null) {
            final line = lines[i];
            return <Widget>[
              line.isEmpty
                  ? SizedBox(height: fontSize * height)
                  : Text(
                      line,
                      style: TextStyle(
                        fontSize: fontSize,
                        height: height,
                        color: color,
                        letterSpacing: letterSpacing,
                      ),
                    ),
            ];
          }
          final checked = match.group(1)!.toLowerCase() == 'x';
          final itemText = match.group(2)!;
          final boxSize = fontSize * 0.92;
          return <Widget>[
            Padding(
              padding: EdgeInsets.symmetric(vertical: fontSize * 0.12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: boxSize,
                    height: boxSize,
                    decoration: BoxDecoration(
                      border: Border.all(color: color, width: 1.5),
                      borderRadius: BorderRadius.circular(boxSize * 0.22),
                    ),
                    child: checked
                        ? Icon(Icons.check, size: boxSize * 0.72, color: color)
                        : null,
                  ),
                  SizedBox(width: fontSize * 0.45),
                  Expanded(
                    child: Text(
                      itemText,
                      style: TextStyle(
                        fontSize: fontSize,
                        height: height,
                        color: checked ? color.withValues(alpha: 0.55) : color,
                        letterSpacing: letterSpacing,
                        decoration: checked ? TextDecoration.lineThrough : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ];
        }(),
    ],
  );
}

String shareImagePad2(int v) => v.toString().padLeft(2, '0');

Widget shareImageAttachments(ShareImageData data) {
  if (data.imagePaths.isEmpty) return const SizedBox.shrink();
  return Padding(
    padding: const EdgeInsets.only(top: _kAttachmentGap),
    child: Column(
      key: const Key('shareImageAttachments'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < data.imagePaths.length; i++) ...[
          if (i > 0) const SizedBox(height: _kAttachmentInnerGap),
          ClipRRect(
            borderRadius: BorderRadius.circular(_kAttachmentRadius),
            child: Image.file(
              File(data.imagePaths[i]),
              key: Key('shareImageAttachment_$i'),
              fit: BoxFit.contain,
              cacheWidth: (kShareImageCardWidth * kShareImageExportPixelRatio)
                  .round(),
              errorBuilder: (context, error, stack) => const SizedBox.shrink(),
            ),
          ),
        ],
      ],
    ),
  );
}

String _isoDate(DateTime d) =>
    '${d.year}-${shareImagePad2(d.month)}-${shareImagePad2(d.day)}';

const List<String> _kWeekdayChars = ['一', '二', '三', '四', '五', '六', '日'];

String _weekdayCn(int weekday) => '周${_kWeekdayChars[weekday - 1]}';

const List<String> _kWeekdayUpper = [
  'MON',
  'TUE',
  'WED',
  'THU',
  'FRI',
  'SAT',
  'SUN',
];

String _weekdayUpperAbbr(int weekday) => _kWeekdayUpper[weekday - 1];

Widget _plainCard(ShareImageData data) {
  return Container(
    key: const Key('shareImageCard_plain'),
    color: Colors.white,
    padding: const EdgeInsets.only(
      left: _kPlainPaddingX,
      right: _kPlainPaddingX,
      top: _kPlainPaddingTop,
      bottom: _kPlainPaddingBottom,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              _isoDate(data.date),
              style: const TextStyle(
                fontSize: 17,
                color: Color(0xFF8A8A8A),
                letterSpacing: 1,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              _weekdayCn(data.date.weekday),
              style: const TextStyle(fontSize: 15, color: Color(0xFFA8A8A8)),
            ),
            const Spacer(),
            Text(
              data.clockLabel,
              style: const TextStyle(
                fontSize: 15,
                color: Color(0xFFB8B8B8),
                letterSpacing: 1,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        const SizedBox(
          key: Key('plainRule'),
          height: 1,
          width: double.infinity,
          child: ColoredBox(color: Color(0xFFE3E3E3)),
        ),
        const SizedBox(height: 42),
        shareImageBody(
          data,
          fontSize: 25,
          height: 1.9,
          color: const Color(0xFF1F1F1F),
          letterSpacing: 0.6,
        ),
        shareImageAttachments(data),
        const SizedBox(height: 56),
        SizedBox(
          width: double.infinity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      data.nickname,
                      style: const TextStyle(
                        fontSize: 18,
                        color: Color(0xFF5A5A5A),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      data.chapterLabel,
                      style: const TextStyle(
                        fontSize: 15,
                        color: Color(0xFFA0A0A0),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Text(
                '声物记',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15,
                  color: Color(0xFFDADADA),
                  letterSpacing: 6,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

const double _kSlateHatchHeight = 16;

Widget _slateCard(ShareImageData data) {
  const band = Color(0xFF1D242B);
  const paper = Color(0xFFF4F1EC);
  const accent = Color(0xFFC8842E);

  Widget cell(String tag, String value) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tag,
            maxLines: 1,
            style: const TextStyle(
              fontSize: 10,
              color: Color(0xFF7E8B96),
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget divider() => Container(
    width: 1,
    margin: const EdgeInsets.only(left: 14, right: 14, top: 2, bottom: 2),
    color: Colors.white.withValues(alpha: 0.22),
  );

  return Container(
    key: const Key('shareImageCard_slate'),
    color: paper,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          color: band,
          padding: const EdgeInsets.only(
            left: _kSlateBandPaddingX,
            right: _kSlateBandPaddingX,
            top: 20,
            bottom: 22,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              cell(
                'DATE',
                '${data.date.year}.${shareImagePad2(data.date.month)}.${shareImagePad2(data.date.day)}',
              ),
              divider(),
              cell('TAKE', '${data.chapter}'),
              divider(),
              cell('DAY', _weekdayUpperAbbr(data.date.weekday)),
              divider(),
              cell('CLOCK', data.clockLabel),
            ],
          ),
        ),
        const _HatchBar(),
        Padding(
          padding: const EdgeInsets.only(
            left: 42,
            right: 42,
            top: 40,
            bottom: 26,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              shareImageBody(
                data,
                fontSize: 23,
                height: 1.9,
                color: const Color(0xFF2A2A2A),
              ),
              shareImageAttachments(data),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 42, right: 42, bottom: 30),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                data.statsLabelCn,
                style: const TextStyle(
                  fontSize: 15,
                  color: Color(0xFF8B857C),
                  letterSpacing: 1,
                ),
              ),
              const Spacer(),
              const Text(
                '声物记',
                style: TextStyle(
                  fontSize: 15,
                  color: Color(0xFFB5AEA2),
                  letterSpacing: 4,
                ),
              ),
            ],
          ),
        ),
        Container(height: 6, color: accent),
      ],
    ),
  );
}

class _HatchBar extends StatelessWidget {
  const _HatchBar();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      key: Key('slateHatch'),
      height: _kSlateHatchHeight,
      width: double.infinity,
      child: CustomPaint(painter: _HatchPainter()),
    );
  }
}

class _HatchPainter extends CustomPainter {
  const _HatchPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF1D242B)
      ..strokeWidth = 5
      ..style = PaintingStyle.stroke;
    for (var x = -size.height; x <= size.width; x += 14) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x + size.height, size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _DayPart {
  const _DayPart({
    required this.label,
    required this.background,
    required this.ink,
    required this.muted,
    required this.accent,
  });

  final String label;
  final Color background;

  final Color ink;

  final Color muted;

  final Color accent;

  bool get isDark => background.computeLuminance() < 0.4;

  static const _dawn = _DayPart(
    label: '清晨',
    background: Color(0xFFEDF2F0),
    ink: Color(0xFF26302C),
    muted: Color(0xFF7A8C86),
    accent: Color(0xFF4E7A66),
  );
  static const _morning = _DayPart(
    label: '午前',
    background: Color(0xFFF1F4F8),
    ink: Color(0xFF22293A),
    muted: Color(0xFF77809A),
    accent: Color(0xFF47608C),
  );
  static const _afternoon = _DayPart(
    label: '午后',
    background: Color(0xFFF7F2E9),
    ink: Color(0xFF33291B),
    muted: Color(0xFF8C8070),
    accent: Color(0xFF9A7B3F),
  );
  static const _evening = _DayPart(
    label: '傍晚',
    background: Color(0xFFF3EAF0),
    ink: Color(0xFF33212F),
    muted: Color(0xFF8A7683),
    accent: Color(0xFF8A5577),
  );
  static const _late = _DayPart(
    label: '夜里',
    background: Color(0xFF22262F),
    ink: Color(0xFFE6E3DA),
    muted: Color(0xFF9A9C96),
    accent: Color(0xFFC8A96A),
  );
  static const _night = _DayPart(
    label: '深夜',
    background: Color(0xFF171B24),
    ink: Color(0xFFD6D3CC),
    muted: Color(0xFF84868C),
    accent: Color(0xFF6E8FB5),
  );

  static _DayPart of(DateTime time) {
    final h = time.hour;
    if (h < 5) return _night;
    if (h < 9) return _dawn;
    if (h < 13) return _morning;
    if (h < 17) return _afternoon;
    if (h < 21) return _evening;
    return _late;
  }
}

Widget _dayPartCard(ShareImageData data) {
  final part = _DayPart.of(data.date);
  final watermarkColor = part.isDark
      ? Colors.white.withValues(alpha: 0.28)
      : part.muted.withValues(alpha: 0.55);
  final ratio = data.totalCount <= 0
      ? 1.0
      : (data.chapter / data.totalCount).clamp(0.0, 1.0);
  const contentWidth = kShareImageCardWidth - _kDayPartPaddingX * 2;
  final progressFactor = ratio * contentWidth < _kDayPartMinProgressWidth
      ? _kDayPartMinProgressWidth / contentWidth
      : ratio;

  return Container(
    key: const Key('shareImageCard_daypart'),
    color: part.background,
    padding: const EdgeInsets.only(
      left: _kDayPartPaddingX,
      right: _kDayPartPaddingX,
      top: 54,
      bottom: 46,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              part.label,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w600,
                color: part.accent,
                letterSpacing: 4,
              ),
            ),
            const SizedBox(width: 14),
            Text(
              data.clockLabel,
              style: TextStyle(fontSize: 16, color: part.muted),
            ),
            const Spacer(),
            Text(
              _weekdayCn(data.date.weekday),
              style: TextStyle(fontSize: 15, color: part.muted),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          _isoDate(data.date),
          style: TextStyle(fontSize: 14, color: part.muted, letterSpacing: 1),
        ),
        const SizedBox(height: 34),
        shareImageBody(data, fontSize: 24, height: 1.9, color: part.ink),
        shareImageAttachments(data),
        const SizedBox(height: 46),
        SizedBox(
          width: double.infinity,
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: progressFactor,
            child: Container(
              key: const Key('daypartProgress'),
              height: 3,
              color: part.accent,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              data.nickname,
              style: TextStyle(fontSize: 17, color: part.muted),
            ),
            const SizedBox(width: 12),
            Text(
              data.statsLabelCn,
              style: TextStyle(fontSize: 14, color: part.muted),
            ),
            const Spacer(),
            Text(
              data.chapterLabel,
              style: TextStyle(fontSize: 14, color: part.muted),
            ),
          ],
        ),
        const SizedBox(height: 26),
        SizedBox(
          width: double.infinity,
          child: Text(
            '声物记',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              color: watermarkColor,
              letterSpacing: 5,
            ),
          ),
        ),
      ],
    ),
  );
}
