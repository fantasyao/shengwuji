class TimeEntity {
  final String text;

  final int start;

  final int end;

  final String typeName;

  final String value;

  final String? timezone;

  TimeEntity({
    required this.text,
    required this.start,
    required this.end,
    required this.typeName,
    required this.value,
    this.timezone,
  });

  factory TimeEntity.fromMap(Map<String, dynamic> map) {
    return TimeEntity(
      text: map['text'] as String,
      start: map['start'] as int,
      end: map['end'] as int,
      typeName: map['typeName'] as String? ?? 'datetime',
      value: map['value'] as String,
      timezone: map['timezone'] as String?,
    );
  }

  DateTime? get dateTime {
    try {
      return DateTime.parse(value);
    } catch (e) {
      return null;
    }
  }

  bool get isFuture {
    final dt = dateTime;
    return dt != null && dt.isAfter(DateTime.now());
  }

  String get displayText {
    final dt = dateTime;
    if (dt == null) return text;

    final now = DateTime.now();
    final difference = dt.difference(now);

    if (difference.inDays == 0 ||
        (difference.inDays == -1 && dt.day == now.day)) {
      final hour = dt.hour.toString().padLeft(2, '0');
      final minute = dt.minute.toString().padLeft(2, '0');
      return '今天 $hour:$minute';
    } else if (difference.inDays == 1) {
      final hour = dt.hour.toString().padLeft(2, '0');
      final minute = dt.minute.toString().padLeft(2, '0');
      return '明天 $hour:$minute';
    } else if (difference.inDays == -1) {
      final hour = dt.hour.toString().padLeft(2, '0');
      final minute = dt.minute.toString().padLeft(2, '0');
      return '昨天 $hour:$minute';
    } else {
      return '${dt.month}月${dt.day}日 ${dt.hour}:${dt.minute.toString().padLeft(2, '0')}';
    }
  }

  @override
  String toString() {
    return 'TimeEntity(text: $text, start: $start, end: $end, value: $value)';
  }
}
