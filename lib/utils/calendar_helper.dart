import '../models/time_entity.dart';
import 'dart_chrono_parser.dart';

class CalendarHelper {
  CalendarHelper._();

  static String stripTimePhrase(String content, TimeEntity entity) {
    if (content.isEmpty) return content;
    if (entity.start < 0 ||
        entity.end > content.length ||
        entity.start >= entity.end) {
      return content;
    }
    final before = content.substring(0, entity.start);
    final after = content.substring(entity.end);
    String remaining = before + after;
    remaining = remaining.replaceAll(RegExp(r'^[\s，,。.、；;：:！!？?]+'), '');
    remaining = remaining.replaceAll(RegExp(r'[\s，,。.、；;：:！!？?]+$'), '');
    remaining = remaining.replaceAll(RegExp(r'\s+'), ' ').trim();
    return remaining.isEmpty ? content : remaining;
  }

  static String buildEventTitle(String content, TimeEntity? entity) {
    if (entity == null) {
      return content.isEmpty ? '日历提醒' : content;
    }
    final stripped = stripTimePhrase(content, entity);
    return stripped.isEmpty ? '日历提醒' : stripped;
  }

  static Future<({TimeEntity entity, DateTime time})?> extractBestTime(
    String content, {
    DateTime? now,
  }) async {
    final ref = now ?? DateTime.now();
    if (content.trim().isEmpty) return null;

    final processedText = content.replaceAll('：', '.');
    final entities = await DartChronoParser().parseDateTimeEntities(
      processedText,
      refDate: ref.toIso8601String(),
    );
    if (entities.isEmpty) return null;

    final entity = entities.first;
    final base = entity.dateTime;
    if (base == null) return null;

    var dt = base;
    if (!dt.isAfter(ref)) {
      if (entity.text.contains('月')) {
        dt = DateTime(dt.year + 1, dt.month, dt.day, dt.hour, dt.minute);
      } else {
        do {
          dt = dt.add(const Duration(days: 1));
        } while (!dt.isAfter(ref));
      }
    }
    return (entity: entity, time: dt);
  }

  static DateTime defaultPrefillTime([DateTime? now]) {
    final plus = (now ?? DateTime.now()).add(const Duration(hours: 1));
    final onTheHour =
        plus.minute == 0 && plus.second == 0 && plus.millisecond == 0;
    return DateTime(
      plus.year,
      plus.month,
      plus.day,
      plus.hour + (onTheHour ? 0 : 1),
    );
  }
}
