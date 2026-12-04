import 'dart:convert';

class HomophoneMatch {
  final List<String> candidates;

  final String matchedWord;

  final int start;
  final int end;

  const HomophoneMatch({
    required this.candidates,
    required this.matchedWord,
    required this.start,
    required this.end,
  });

  @override
  String toString() => '$matchedWord@$start';
}

class HomophoneDictionary {
  final List<List<String>> groups;

  final Map<String, List<String>> _wordToGroup;

  final Set<String> _allWords;

  HomophoneDictionary._(this.groups)
    : _wordToGroup = {
        for (final g in groups)
          for (final w in g) w.toLowerCase(): g,
      },
      _allWords = {
        for (final g in groups)
          for (final w in g) w.toLowerCase(),
      };

  factory HomophoneDictionary.fromJsonString(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('homophones.json 顶层必须是对象');
    }
    final rawGroups = decoded['groups'];
    if (rawGroups is! List) {
      throw const FormatException('homophones.json 缺少 groups 数组');
    }
    final groups = <List<String>>[
      for (final g in rawGroups)
        if (g is List)
          [
            for (final w in g)
              if (w is String && w.trim().isNotEmpty) w.trim(),
          ],
    ].where((g) => g.length >= 2).toList();
    return HomophoneDictionary._(groups);
  }

  static String _fold(String w) => w.toLowerCase();

  bool containsWord(String word) => _wordToGroup.containsKey(_fold(word));

  bool isSameGroup(String a, String b) {
    if (_fold(a) == _fold(b)) return false;
    final ga = _wordToGroup[_fold(a)];
    final gb = _wordToGroup[_fold(b)];
    return ga != null && identical(ga, gb);
  }

  List<HomophoneMatch> findMatches(String text) {
    if (text.isEmpty || _allWords.isEmpty) return const [];
    final lower = text.toLowerCase();
    final raw = <HomophoneMatch>[];
    for (final needle in _allWords) {
      int idx = lower.indexOf(needle);
      while (idx >= 0) {
        raw.add(
          HomophoneMatch(
            candidates: _wordToGroup[needle]!,
            matchedWord: text.substring(idx, idx + needle.length),
            start: idx,
            end: idx + needle.length,
          ),
        );
        idx = lower.indexOf(needle, idx + needle.length);
      }
    }
    if (raw.isEmpty) return const [];
    raw.sort((a, b) {
      final byStart = a.start.compareTo(b.start);
      return byStart != 0 ? byStart : b.end.compareTo(a.end);
    });
    final result = <HomophoneMatch>[];
    var lastEnd = 0;
    for (final m in raw) {
      if (m.start < lastEnd) continue;
      result.add(m);
      lastEnd = m.end;
    }
    return result;
  }
}
