library;

const kVoiceSearchJumpEnabledKey = 'voice_search_jump_enabled';

const kVoiceSearchTriggersKey = 'voice_search_triggers';

const kDefaultVoiceSearchTriggers = ['搜索一下', '搜索', '搜一下'];

class SearchCommandResult {
  final bool isSearchCommand;
  final String keyword;

  const SearchCommandResult({this.isSearchCommand = false, this.keyword = ''});
}

class SearchCommandDetector {
  SearchCommandDetector._();

  static List<String> normalize(String raw) {
    final seen = <String>{};
    final out = <String>[];
    for (final part in raw.split(RegExp(r'[\n\r,，、]'))) {
      final trigger = part.trim();
      if (trigger.isEmpty || !seen.add(trigger)) continue;
      out.add(trigger);
    }
    out.sort((a, b) => b.length.compareTo(a.length));
    return out;
  }

  static List<String> parseTriggers(String? raw) {
    final parsed = normalize(raw ?? '');
    return parsed.isEmpty ? kDefaultVoiceSearchTriggers : parsed;
  }

  static SearchCommandResult detect(String text, {List<String>? triggers}) {
    final t = text.trim();
    if (t.isEmpty) return const SearchCommandResult();

    final list = (triggers == null || triggers.isEmpty)
        ? kDefaultVoiceSearchTriggers
        : ([...triggers]..sort((a, b) => b.length.compareTo(a.length)));

    for (final trigger in list) {
      if (trigger.isEmpty || !t.startsWith(trigger)) continue;
      var keyword = t.substring(trigger.length);
      if (keyword.startsWith('一下')) {
        keyword = keyword.substring(2);
      }
      keyword = keyword.replaceAll(RegExp(r'^[，。！？、,.!?\s]+'), '');
      keyword = keyword.replaceAll(RegExp(r'[，。！？、,.!?\s]+$'), '');
      if (keyword.isEmpty) return const SearchCommandResult();
      return SearchCommandResult(isSearchCommand: true, keyword: keyword);
    }
    return const SearchCommandResult();
  }
}
