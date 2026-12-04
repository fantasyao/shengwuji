class ItemSplitResult {
  final String item;
  final String location;
  ItemSplitResult({required this.item, required this.location});
}

class ItemSplitter {
  ItemSplitter._();

  static const List<String> _strongKeys = ['放在', '放进', '放到', '搁在', '藏在'];

  static const List<String> _weakKeys = ['在', '再'];

  static const Set<String> _itemStopWords = {
    '现',
    '我',
    '你',
    '他',
    '她',
    '它',
    '这',
    '那',
    '咱',
  };

  static const List<String> _itemStopPrefixes = [
    '现在',
    '正在',
    '此时',
    '应该',
    '可能',
    '肯定',
    '大概',
    '估计',
    '似乎',
    '好像',
    '他现在',
    '她现在',
    '它现在',
    '我现在',
    '你现在',
    '咱现在',
    '他们现在',
    '她们现在',
    '它们现在',
    '这个正',
    '那个正',
    '这些正',
    '那些正',
    '他应该',
    '她应该',
    '它应该',
    '我应该',
    '你应该',
    '他可能',
    '她可能',
    '它可能',
    '我可能',
    '你可能',
    '他正',
    '她正',
    '它正',
    '我正',
    '你正',
    '咱正',
    '他现',
    '她现',
    '它现',
    '我现',
    '你现',
    '咱现',
  ];

  static const List<String> _locationDirectionWords = [
    '里',
    '上',
    '下',
    '前',
    '后',
    '旁',
    '中',
    '内',
    '外',
    '边',
    '头',
    '面',
  ];

  static const int _shortLocationMax = 3;
  static const int _minItemLength = 2;
  static const int _minLocationLength = 2;

  static String cleanPunctuation(String text) {
    return text.replaceAll(RegExp(r'[，。！？,.!?\s]'), '').trim();
  }

  static ItemSplitResult? detect(String text, {bool lenient = false}) {
    final sentences = text.split(RegExp(r'[，。！？,.!?]'));

    for (final s in sentences) {
      if (s.trim().isEmpty) continue;
      final cleanText = cleanPunctuation(s);

      for (var key in _strongKeys) {
        final result = _trySplit(cleanText, key, checkLocation: false);
        if (result != null) return result;
      }

      for (var key in _weakKeys) {
        final result = _trySplit(cleanText, key, checkLocation: !lenient);
        if (result != null) return result;
      }
    }
    return null;
  }

  static ItemSplitResult? _trySplit(
    String cleanText,
    String key, {
    required bool checkLocation,
  }) {
    var fromIndex = 0;
    while (true) {
      final idx = cleanText.indexOf(key, fromIndex);
      if (idx < 0) break;

      final item = cleanText.substring(0, idx).trim();
      final location = cleanText.substring(idx + key.length).trim();

      fromIndex = idx + 1;

      if (item.length < _minItemLength) continue;
      if (location.length < _minLocationLength) continue;
      if (_isStopItem(item)) continue;
      if (checkLocation && !_isLikelyLocation(location)) continue;

      return ItemSplitResult(item: item, location: location);
    }
    return null;
  }

  static bool _isStopItem(String item) {
    if (_itemStopWords.contains(item)) return true;
    for (var prefix in _itemStopPrefixes) {
      if (item.startsWith(prefix)) return true;
    }
    return false;
  }

  static bool _isLikelyLocation(String location) {
    if (location.length <= _shortLocationMax) return true;
    for (var word in _locationDirectionWords) {
      if (location.contains(word)) return true;
    }
    return false;
  }
}
