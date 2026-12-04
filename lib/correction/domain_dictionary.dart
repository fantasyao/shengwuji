import 'dart:convert';

class DomainEntry {
  final String word;
  final String type;
  final List<String> related;
  final List<String> conflict;

  final Set<String> _relatedFolded;
  final Set<String> _conflictFolded;

  DomainEntry({
    required this.word,
    required this.type,
    required this.related,
    required this.conflict,
  }) : _relatedFolded = {for (final w in related) w.toLowerCase()},
       _conflictFolded = {for (final w in conflict) w.toLowerCase()};

  bool isRelated(String foldedContextWord) =>
      _relatedFolded.contains(foldedContextWord);

  bool isConflict(String foldedContextWord) =>
      _conflictFolded.contains(foldedContextWord);
}

class DomainDictionary {
  final Map<String, DomainEntry> _entries;

  late final Set<String> vocabulary = {
    for (final e in _entries.values) ...e._relatedFolded,
    for (final e in _entries.values) ...e._conflictFolded,
  };

  DomainDictionary._(this._entries);

  factory DomainDictionary.fromJsonString(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('domain_words.json 顶层必须是对象');
    }
    final entries = <String, DomainEntry>{};
    decoded.forEach((word, raw) {
      if (word.trim().isEmpty || raw is! Map<String, dynamic>) return;
      List<String> readList(String key) => [
        for (final w in (raw[key] as List? ?? const []))
          if (w is String && w.trim().isNotEmpty) w.trim(),
      ];
      final entry = DomainEntry(
        word: word.trim(),
        type: (raw['type'] as String?) ?? '',
        related: readList('related'),
        conflict: readList('conflict'),
      );
      entries[word.trim().toLowerCase()] = entry;
    });
    return DomainDictionary._(entries);
  }

  static String _fold(String w) => w.toLowerCase();

  DomainEntry? lookup(String word) => _entries[_fold(word)];
}
