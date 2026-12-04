library;

class ShareImageData {
  const ShareImageData({
    required this.content,
    required this.date,
    required this.nickname,
    required this.totalCount,
    required this.totalDays,
    required this.chapter,
    required this.recentDayCounts,
    this.imagePaths = const [],
  });

  final String content;
  final DateTime date;

  final String nickname;

  final int totalCount;
  final int totalDays;

  final int chapter;

  final List<int> recentDayCounts;

  final List<String> imagePaths;

  static ShareImageData? build({
    required Map<String, dynamic> diaryRow,
    required List<Map<String, dynamic>> allRows,
    required String nicknameRaw,
    List<String> imagePaths = const [],
  }) {
    final content = (diaryRow['content'] as String?) ?? '';
    final createdAt = DateTime.tryParse(
      (diaryRow['created_at'] as String?) ?? '',
    );
    if (content.isEmpty || createdAt == null) return null;

    final sorted = List<Map<String, dynamic>>.of(allRows);
    DateTime rowTime(Map<String, dynamic> r) =>
        DateTime.tryParse((r['created_at'] as String?) ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0);
    sorted.sort((a, b) => rowTime(a).compareTo(rowTime(b)));
    final targetId = diaryRow['id'];
    var chapter = sorted.length;
    for (var i = 0; i < sorted.length; i++) {
      if (sorted[i]['id'] == targetId) {
        chapter = i + 1;
        break;
      }
    }

    final days = <String>{};
    for (final r in sorted) {
      final s = (r['created_at'] as String?) ?? '';
      if (s.length >= 10) days.add(s.substring(0, 10));
    }

    final today = DateTime.now();
    final todayDay = DateTime(today.year, today.month, today.day);
    final perDay = <String, int>{};
    for (final r in sorted) {
      final t = rowTime(r);
      if (t.millisecondsSinceEpoch == 0) continue;
      final key = DateTime(t.year, t.month, t.day).toIso8601String();
      perDay[key] = (perDay[key] ?? 0) + 1;
    }
    final recent = List<int>.generate(40, (i) {
      final day = todayDay.subtract(Duration(days: 39 - i));
      return perDay[day.toIso8601String()] ?? 0;
    });

    final nick = nicknameRaw.trim();
    return ShareImageData(
      content: content,
      date: createdAt,
      nickname: nick.isEmpty ? '我' : nick,
      totalCount: sorted.length,
      totalDays: days.length,
      chapter: chapter,
      recentDayCounts: recent,
      imagePaths: imagePaths,
    );
  }

  String get statsLabel => '$totalCount MEMOS · $totalDays DAYS';

  String get statsLabelCn => '$totalCount 条 · $totalDays 天';

  String get chapterLabel => '第 $chapter 条';

  String get clockLabel {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(date.hour)}:${two(date.minute)}';
  }
}
