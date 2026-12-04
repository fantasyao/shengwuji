enum QueryType { itemQuery, locationQuery }

class QueryResult {
  final bool isQuery;
  final String itemName;
  final String locationName;
  final QueryType type;

  const QueryResult({
    this.isQuery = false,
    this.itemName = '',
    this.locationName = '',
    this.type = QueryType.itemQuery,
  });
}

class QueryDetector {
  QueryDetector._();

  static final List<RegExp> _patterns = [
    RegExp(r'(.+?)(?:在哪儿|在哪|在哪里|在什么地方|在啥地方)'),
    RegExp(r'(.+?)(?:什么地方|什么位置)'),
    RegExp(r'(.+?)(?:哪儿了|哪去了|放哪了|放在哪|放到哪了|放哪儿了)'),
  ];

  static final List<RegExp> _reversePatterns = [
    RegExp(r'(.+?)(?:里面有什么|中有什么|里有什么)'),
    RegExp(r'(.+?)(?:都有什么|有些什么)'),
    RegExp(r'(.+?)(?:有什么)'),
  ];

  static const _fillerPrefixes = [
    '帮我说',
    '告诉我',
    '请问一下',
    '请问',
    '我想知道',
    '我想问一下',
    '我想问',
    '那个啥',
    '那个东西',
    '那个',
    '我的',
    '一下',
  ];

  static const _reverseFillerPrefixes = ['我家', '屋里', '房间', '那个', '这', '那'];

  static QueryResult detect(String text) {
    if (text.isEmpty) return const QueryResult();

    final sentences = text.split(RegExp(r'[，。！？,.!?]'));
    for (final s in sentences) {
      if (s.trim().isEmpty) continue;
      final result = _detectSingle(s);
      if (result.isQuery) return result;
    }
    return const QueryResult();
  }

  static QueryResult _detectSingle(String text) {
    final forwardResult = _detectForward(text);
    if (forwardResult.isQuery) return forwardResult;

    return _detectReverse(text);
  }

  static QueryResult _detectForward(String text) {
    for (final pattern in _patterns) {
      final match = pattern.firstMatch(text);
      if (match != null && match.groupCount >= 1) {
        String itemName = match.group(1)!.trim();

        bool changed = true;
        while (changed) {
          changed = false;
          for (final prefix in _fillerPrefixes) {
            if (itemName.startsWith(prefix) &&
                itemName.length > prefix.length) {
              itemName = itemName.substring(prefix.length).trim();
              changed = true;
              break;
            }
          }
        }

        itemName = itemName.replaceAll(RegExp(r'[，。？！、\s]+$'), '');
        itemName = itemName.replaceAll(RegExp(r'^[，。？！、\s]+'), '');

        if (itemName.isEmpty) {
          continue;
        }

        return QueryResult(
          isQuery: true,
          itemName: itemName,
          type: QueryType.itemQuery,
        );
      }
    }

    return const QueryResult();
  }

  static QueryResult _detectReverse(String text) {
    for (final pattern in _reversePatterns) {
      final match = pattern.firstMatch(text);
      if (match != null && match.groupCount >= 1) {
        String locationName = match.group(1)!.trim();

        bool changed = true;
        while (changed) {
          changed = false;
          for (final prefix in _reverseFillerPrefixes) {
            if (locationName.startsWith(prefix) &&
                locationName.length > prefix.length) {
              locationName = locationName.substring(prefix.length).trim();
              changed = true;
              break;
            }
          }
        }

        locationName = locationName.replaceAll(RegExp(r'[，。？！、\s]+$'), '');
        locationName = locationName.replaceAll(RegExp(r'^[，。？！、\s]+'), '');

        if (locationName.isEmpty) {
          continue;
        }

        return QueryResult(
          isQuery: true,
          locationName: locationName,
          type: QueryType.locationQuery,
        );
      }
    }

    return const QueryResult();
  }
}
