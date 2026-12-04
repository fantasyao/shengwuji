import '../app_logger.dart';
import '../models/time_entity.dart';

class DartChronoParser {
  DartChronoParser._internal();

  static final DartChronoParser _instance = DartChronoParser._internal();

  factory DartChronoParser() => _instance;

  Future<List<TimeEntity>> parseDateTimeEntities(
    String text, {
    String? refDate,
  }) async {
    if (text.isEmpty) return [];

    final now = refDate != null ? DateTime.parse(refDate) : DateTime.now();

    final results = <TimeEntity>[];

    results.addAll(_parseRelativeTime(text, now));
    results.addAll(_parseWeekday(text, now));
    results.addAll(_parseSpecificDate(text, now));
    results.addAll(_parseTime(text, now));
    results.addAll(_parseOffset(text, now));

    results.sort((a, b) => a.start.compareTo(b.start));

    final uniqueResults = <TimeEntity>[];
    final seen = <String>{};
    for (final entity in results) {
      final key = '${entity.start}_${entity.text}';
      if (!seen.contains(key)) {
        seen.add(key);
        uniqueResults.add(entity);
      }
    }

    final merged = _mergeAdjacentEntities(uniqueResults, text);

    if (merged.isNotEmpty) {
      log('🕐 Dart Chrono 解析到 ${merged.length} 个时间实体: $merged');
    }

    return merged;
  }

  List<TimeEntity> _parseRelativeTime(String text, DateTime now) {
    final results = <TimeEntity>[];

    final todayMatch = _findFirstMatch(text, '今天');
    if (todayMatch != null) {
      results.add(_createEntity(text: '今天', index: todayMatch, date: now));
    }

    final tomorrowMatch = _findFirstMatch(text, '明天');
    if (tomorrowMatch != null) {
      final date = now.add(const Duration(days: 1));
      results.add(
        _createEntity(text: '明天', index: tomorrowMatch, date: date, hour: 12),
      );
    }

    final afterTomorrowMatch = _findFirstMatch(text, '后天');
    if (afterTomorrowMatch != null) {
      final date = now.add(const Duration(days: 2));
      results.add(
        _createEntity(
          text: '后天',
          index: afterTomorrowMatch,
          date: date,
          hour: 12,
        ),
      );
    }

    final yesterdayMatch = _findFirstMatch(text, '昨天');
    if (yesterdayMatch != null) {
      final date = now.subtract(const Duration(days: 1));
      results.add(
        _createEntity(text: '昨天', index: yesterdayMatch, date: date, hour: 12),
      );
    }

    final beforeYesterdayMatch = _findFirstMatch(text, '前天');
    if (beforeYesterdayMatch != null) {
      final date = now.subtract(const Duration(days: 2));
      results.add(
        _createEntity(
          text: '前天',
          index: beforeYesterdayMatch,
          date: date,
          hour: 12,
        ),
      );
    }

    return results;
  }

  List<TimeEntity> _parseWeekday(String text, DateTime now) {
    final results = <TimeEntity>[];

    final weekdayMap = {
      '一': 1,
      '二': 2,
      '三': 3,
      '四': 4,
      '五': 5,
      '六': 6,
      '日': 0,
      '天': 0,
      '1': 1,
      '2': 2,
      '3': 3,
      '4': 4,
      '5': 5,
      '6': 6,
      '7': 0,
      '0': 0,
    };

    final weekPattern = RegExp(r'(?<!下)(?:星期|周)([一二三四五六日天12345670])');
    for (final match in weekPattern.allMatches(text)) {
      final weekday = weekdayMap[match.group(1)];
      if (weekday != null) {
        final date = _getNextWeekday(now, weekday);
        results.add(
          _createEntity(
            text: match.group(0)!,
            index: match.start,
            date: date,
            hour: 12,
          ),
        );
      }
    }

    final nextWeekPattern = RegExp(
      r'(?:下(?:周|星期))(?:一|二|三|四|五|六|日|天|1|2|3|4|5|6|7|0)',
    );
    for (final match in nextWeekPattern.allMatches(text)) {
      final weekdayStr = match.group(0)!.replaceFirst(RegExp(r'下(?:周|星期)'), '');
      final weekday = weekdayMap[weekdayStr];
      if (weekday != null) {
        final date = _getNextWeekday(now, weekday, offsetDays: 7);
        results.add(
          _createEntity(
            text: match.group(0)!,
            index: match.start,
            date: date,
            hour: 12,
          ),
        );
      }
    }

    return results;
  }

  List<TimeEntity> _parseSpecificDate(String text, DateTime now) {
    final results = <TimeEntity>[];

    const numCls = r'[零〇一二两三四五六七八九十\d]+';

    final pattern1 = RegExp('($numCls)月($numCls)[日号]');
    for (final match in pattern1.allMatches(text)) {
      final month = _cnNumToInt(match.group(1)!);
      final day = _cnNumToInt(match.group(2)!);
      if (month == null || day == null) continue;

      if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        var date = DateTime(now.year, month, day);

        if (date.isBefore(now) &&
            date.month == now.month &&
            date.day < now.day) {
          date = DateTime(now.year + 1, month, day);
        }

        results.add(
          _createEntity(
            text: match.group(0)!,
            index: match.start,
            date: date,
            hour: 12,
          ),
        );
      }
    }

    final monthWordPattern = RegExp('(下下个月|下个月|下月|这个月|这月|本月)($numCls)[日号]');
    for (final match in monthWordPattern.allMatches(text)) {
      final monthWord = match.group(1)!;
      final day = _cnNumToInt(match.group(2)!);
      if (day == null || day < 1 || day > 31) continue;
      final monthOffset = monthWord == '下下个月'
          ? 2
          : (monthWord.startsWith('下') ? 1 : 0);
      final targetMonth = now.month + monthOffset;
      var date = DateTime(now.year, targetMonth, day);
      final normalizedMonth = ((targetMonth - 1) % 12) + 1;
      if (date.month != normalizedMonth) {
        date = DateTime(now.year, targetMonth + 1, 0);
      }
      results.add(
        _createEntity(
          text: match.group(0)!,
          index: match.start,
          date: date,
          hour: 12,
        ),
      );
    }

    final bareNextMonthPattern = RegExp('(下下个月|下个月|下月)(?!$numCls[日号])');
    for (final match in bareNextMonthPattern.allMatches(text)) {
      final monthOffset = match.group(1) == '下下个月' ? 2 : 1;
      results.add(
        _createEntity(
          text: match.group(0)!,
          index: match.start,
          date: DateTime(now.year, now.month + monthOffset, 1),
          hour: 12,
        ),
      );
    }

    final bareDayPattern = RegExp(
      '(?<![月\\d第])($numCls)[日号](?![楼栋楼幢单元室层电池线后])',
    );
    for (final match in bareDayPattern.allMatches(text)) {
      final day = _cnNumToInt(match.group(1)!);
      if (day == null || day < 1 || day > 31) continue;
      final date = _resolveDayOfMonth(now, day);
      if (date == null) continue;
      results.add(
        _createEntity(
          text: match.group(0)!,
          index: match.start,
          date: date,
          hour: 12,
        ),
      );
    }

    return results;
  }

  static DateTime? _resolveDayOfMonth(DateTime now, int day) {
    for (var offset = 0; offset <= 12; offset++) {
      if (offset == 0 && day < now.day) continue;
      final month = now.month + offset;
      final daysInMonth = DateTime(now.year, month + 1, 0).day;
      if (day <= daysInMonth) return DateTime(now.year, month, day);
    }
    return null;
  }

  List<TimeEntity> _parseTime(String text, DateTime now) {
    final results = <TimeEntity>[];

    const numCls = r'[零〇一二两三四五六七八九十\d]+';

    final periodPatterns = <(RegExp, bool, bool)>[
      (
        RegExp('(?:上午|早上|早)($numCls)点(?:钟)?(?:(?:($numCls)(?:分)?)|(半))?'),
        false,
        true,
      ),
      (
        RegExp('(?:下午|中午)($numCls)点(?:钟)?(?:(?:($numCls)(?:分)?)|(半))?'),
        true,
        false,
      ),
      (
        RegExp('(?:晚上|夜间|晚)($numCls)点(?:钟)?(?:(?:($numCls)(?:分)?)|(半))?'),
        true,
        true,
      ),
    ];

    final covered = <({int start, int end})>[];

    for (final (pattern, isPm, skipPureOne) in periodPatterns) {
      for (final match in pattern.allMatches(text)) {
        covered.add((start: match.start, end: match.end));
        if (skipPureOne && match.group(1) == '一') continue;
        final hourRaw = _cnNumToInt(match.group(1)!);
        if (hourRaw == null || hourRaw > 23) continue;
        final minute = _minuteFrom(match.group(2), match.group(3));
        if (minute == null || minute > 59) continue;

        var hour = hourRaw;
        if (isPm && hour < 12) {
          hour += 12;
        } else if (!isPm && hour >= 12) {
          hour -= 12;
        }

        results.add(
          _createEntity(
            text: match.group(0)!,
            index: match.start,
            date: now,
            hour: hour,
            minute: minute,
          ),
        );
      }
    }

    final barePattern = RegExp(
      '(?<!第)($numCls)点(?:钟)?(?:(?:($numCls)(?:分)?)|(半))?',
    );
    for (final match in barePattern.allMatches(text)) {
      if (match.group(1) == '一') continue;
      final overlapsCovered = covered.any(
        (r) => match.start < r.end && r.start < match.end,
      );
      if (overlapsCovered) continue;
      final hourRaw = _cnNumToInt(match.group(1)!);
      if (hourRaw == null || hourRaw > 23) continue;
      final minute = _minuteFrom(match.group(2), match.group(3));
      if (minute == null || minute > 59) continue;

      results.add(
        _createEntity(
          text: match.group(0)!,
          index: match.start,
          date: now,
          hour: hourRaw,
          minute: minute,
        ),
      );
    }

    final clockPattern = RegExp(r'(\d{1,2}):(\d{2})');
    for (final match in clockPattern.allMatches(text)) {
      final hour = int.parse(match.group(1)!);
      final minute = int.parse(match.group(2)!);

      if (hour >= 0 && hour <= 23 && minute >= 0 && minute <= 59) {
        results.add(
          _createEntity(
            text: match.group(0)!,
            index: match.start,
            date: now,
            hour: hour,
            minute: minute,
          ),
        );
      }
    }

    return results;
  }

  List<TimeEntity> _parseOffset(String text, DateTime now) {
    final results = <TimeEntity>[];

    final unitMs = {
      '秒': 1,
      '分': 60,
      '分钟': 60,
      '小时': 3600,
      '钟': 3600,
      '天': 86400,
      '日': 86400,
      '周': 604800,
      '星期': 604800,
      '月': 2592000,
      '年': 31536000,
    };

    final pattern = RegExp(r'(\d+)(秒|分|分钟|小时|钟|天|日|周|星期|月|年)(?:后|之?后|以?后)');
    for (final match in pattern.allMatches(text)) {
      final amount = int.parse(match.group(1)!);
      final unit = match.group(2)!;
      final seconds = unitMs[unit];

      if (seconds != null) {
        final date = now.add(Duration(seconds: amount * seconds));
        results.add(
          _createEntity(text: match.group(0)!, index: match.start, date: date),
        );
      }
    }

    return results;
  }

  static int? _minuteFrom(String? raw, String? half) {
    if (half != null) return 30;
    if (raw == null) return 0;
    return _cnNumToInt(raw);
  }

  static int? _cnNumToInt(String raw) {
    if (RegExp(r'^\d+$').hasMatch(raw)) return int.tryParse(raw);
    const digitMap = {
      '零': 0,
      '〇': 0,
      '一': 1,
      '二': 2,
      '两': 2,
      '三': 3,
      '四': 4,
      '五': 5,
      '六': 6,
      '七': 7,
      '八': 8,
      '九': 9,
    };
    if (raw == '十') return 10;
    if (raw.contains('十')) {
      final parts = raw.split('十');
      if (parts.length != 2) return null;
      final tens = parts[0].isEmpty ? 1 : digitMap[parts[0]];
      final ones = parts[1].isEmpty ? 0 : digitMap[parts[1]];
      if (tens == null || ones == null) return null;
      return tens * 10 + ones;
    }
    if (raw.length == 1) return digitMap[raw];
    if (raw.split('').every(digitMap.containsKey)) {
      return int.parse(raw.split('').map((c) => digitMap[c]).join());
    }
    return null;
  }

  DateTime _getNextWeekday(DateTime now, int weekday, {int offsetDays = 0}) {
    final currentDay = now.weekday % 7;
    int diff = weekday - currentDay;

    if (diff < 0) {
      diff += 7;
    }

    if (diff == 0 && offsetDays == 0) {
      diff += 7;
    }

    return now.add(Duration(days: diff + offsetDays));
  }

  TimeEntity _createEntity({
    required String text,
    required int index,
    required DateTime date,
    int? hour,
    int? minute,
  }) {
    final finalDate = DateTime(
      date.year,
      date.month,
      date.day,
      hour ?? date.hour,
      minute ?? date.minute,
    );

    return TimeEntity(
      text: text,
      start: index,
      end: index + text.length,
      typeName: 'datetime',
      value: finalDate.toIso8601String(),
      timezone: 'Asia/Shanghai',
    );
  }

  int? _findFirstMatch(String text, String pattern) {
    final index = text.indexOf(pattern);
    return index >= 0 ? index : null;
  }

  List<TimeEntity> _mergeAdjacentEntities(
    List<TimeEntity> entities,
    String originalText,
  ) {
    if (entities.length < 2) return entities;

    bool isDateOnly(TimeEntity e) {
      final dt = e.dateTime;
      if (dt == null) return false;
      final timeKeywords = ['早上', '上午', '下午', '中午', '晚上', '夜间', '点', ':'];
      return !timeKeywords.any((k) => e.text.contains(k));
    }

    bool isTimeOnly(TimeEntity e) {
      final dateKeywords = [
        '今天',
        '明天',
        '后天',
        '昨天',
        '前天',
        '周',
        '星期',
        '月',
        '日',
        '号',
      ];
      return !dateKeywords.any((k) => e.text.contains(k));
    }

    final usedIndices = <int>{};
    final merged = <TimeEntity>[];

    for (int i = 0; i < entities.length; i++) {
      if (usedIndices.contains(i)) continue;

      final current = entities[i];
      bool didMerge = false;

      if (i + 1 < entities.length && !usedIndices.contains(i + 1)) {
        final next = entities[i + 1];

        final gap = next.start - current.end;
        if (gap >= 0 && gap <= 1) {
          if ((isDateOnly(current) && isTimeOnly(next)) ||
              (isTimeOnly(current) && isDateOnly(next))) {
            final dateEntity = isDateOnly(current) ? current : next;
            final timeEntity = isTimeOnly(current) ? current : next;

            final dateDt = dateEntity.dateTime!;
            final timeDt = timeEntity.dateTime!;

            final mergedStart = current.start < next.start
                ? current.start
                : next.start;
            final mergedEnd = current.end > next.end ? current.end : next.end;
            final mergedText = originalText.substring(mergedStart, mergedEnd);

            final finalDate = DateTime(
              dateDt.year,
              dateDt.month,
              dateDt.day,
              timeDt.hour,
              timeDt.minute,
            );

            merged.add(
              TimeEntity(
                text: mergedText,
                start: mergedStart,
                end: mergedEnd,
                typeName: 'datetime',
                value: finalDate.toIso8601String(),
                timezone: 'Asia/Shanghai',
              ),
            );

            usedIndices.add(i);
            usedIndices.add(i + 1);
            didMerge = true;
          }
        }
      }

      if (!didMerge) {
        merged.add(current);
        usedIndices.add(i);
      }
    }

    merged.sort((a, b) => a.start.compareTo(b.start));
    return merged;
  }
}
