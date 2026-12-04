import 'app_logger.dart';

class TodoItem {
  final String content;
  final int? quantity;
  final String? unit;
  final String category;
  final String? time;
  final String? rawSegment;

  const TodoItem({
    required this.content,
    this.quantity,
    this.unit,
    this.category = '未分类',
    this.time,
    this.rawSegment,
  });

  @override
  String toString() {
    final parts = <String>['"$content"'];
    if (quantity != null) parts.add('qty=$quantity');
    if (unit != null) parts.add('unit="$unit"');
    if (category != '未分类') parts.add('cat=$category');
    if (time != null) parts.add('time="$time"');
    return 'TodoItem(${parts.join(', ')})';
  }

  Map<String, dynamic> toMap() {
    return {
      'content': content,
      'quantity': quantity,
      'unit': unit,
      'category': category,
      'time': time,
    };
  }
}

class ExtractionResult {
  final bool isList;
  final List<TodoItem> items;
  final String normalizedText;
  final String? detectedIntent;

  const ExtractionResult({
    required this.isList,
    this.items = const [],
    this.normalizedText = '',
    this.detectedIntent,
  });

  @override
  String toString() {
    return 'ExtractionResult(isList=$isList, count=${items.length}, '
        'intent=$detectedIntent)\n  ${items.join('\n  ')}';
  }

  String toMarkdown() {
    if (!isList || items.isEmpty) return '';

    final lines = items.map((item) {
      final displayText = (item.rawSegment ?? item.content)
          .replaceAll(RegExp(r'^[，、,。.、\s]+'), '')
          .replaceAll(RegExp(r'[，、,。.、\s]+$'), '');
      return '- [ ] $displayText';
    });
    return lines.join('\n');
  }
}

class _IntentResult {
  final bool isList;
  final String? type;
  final int score;

  const _IntentResult({required this.isList, this.type, this.score = 0});
}

class ListExtractor {
  static const _fillerWords = [
    '老实说',
    '说实话',
    '怎么说呢',
    '就是说',
    '然后呢',
    '那个',
    '就是',
    '嗯',
    '呃',
    '对吧',
    '嘛',
    '哈',
    '啊',
    '哦',
  ];

  static const _enumConnectors = [
    '然后',
    '接着',
    '再',
    '还有',
    '还',
    '并且',
    '而且',
    '同时',
    '另外',
    '之后',
    '随后',
  ];

  static const _shoppingVerbs = ['买', '购', '拿', '带', '取', '领', '抢', '补'];

  static const _taskVerbs = [
    '打扫',
    '清理',
    '洗',
    '拖',
    '擦',
    '整理',
    '收拾',
    '完成',
    '写',
    '做',
    '安排',
    '处理',
    '发',
    '送',
  ];

  static const _leadVerbPrefixes = [
    '然后去买点',
    '然后去买些',
    '然后要买点',
    '然后要买些',
    '然后去买',
    '然后要买',
    '然后买点',
    '然后买些',
    '再买点',
    '再买些',
    '接着去买',
    '接着买',
    '回来',
    '然后买',
    '再买',
    '我要买点',
    '我要买些',
    '我要买',
    '要先',
    '要去',
    '先去买',
    '先要买',
    '先买',
    '去买点',
    '去买些',
    '要买点',
    '要买些',
    '去买',
    '去拿',
    '去带',
    '要买',
    '买点',
    '买些',
    '带点',
    '带些',
    '拿点',
    '拿些',
    '买',
    '带',
    '拿',
    '去',
    '先',
    '要',
    '我',
  ];

  static const _quantityModifiers = ['一点儿', '一点', '点儿', '一些', '些', '点'];

  static const _measureWordPattern =
      '(个|只|箱|瓶|斤|袋|盒|把|条|本|张|份|双|块|片|杯|桶|套|包|对'
      '|副|串|排|捆|碗|壶|锅|盆|罐|管|支|根|朵|页|册|部|篇|首|幅|座'
      '|栋|间|层|户|门|款|项|堆|组|打|批|节|道|服|滴|粒|颗|株|枚|辆'
      '|架|台|匹|头|口|名|位|群|队|剂|克|千克|公斤|吨|升|毫升|米|厘米'
      '|毫米|公里|寸|尺|丈)';

  static const _chineseNumberMap = {'两': '2', '十': '10', '百': '100'};

  static const _categoryKeywords = <String, List<String>>{
    '购物': ['买', '购', '拿', '带', '超市', '商店', '市场', '网购', '下单', '补货'],
    '家务': ['打扫', '清理', '洗', '拖', '擦', '整理', '收拾', '晾', '叠', '倒垃圾', '保洁'],
    '工作': ['开会', '报告', '提交', '审核', '审批', '方案', '文档', '会议', '邮件', '联系', '汇报'],
    '生活': ['预约', '缴费', '取快递', '送修', '叫外卖', '打车', '叫保洁', '理发', '体检'],
  };

  static final _timePattern = RegExp(
    r'(今天|明天|后天|大后天|早上|上午|中午|下午|晚上|今晚|明早|明晚'
    r'|周[一二三四五六日末]|下周[一二三四五六日末]|这周|本周)'
    r'([上下]午)?\s*(\d{1,2})?[点时]?',
  );

  ExtractionResult extract(String rawText) {
    if (rawText.trim().isEmpty) {
      return const ExtractionResult(isList: false, normalizedText: '');
    }

    final cleaned = _preprocess(rawText);
    log('[ListExtractor] 预处理后: "$cleaned"');

    String? triggerWord;
    if (cleaned.startsWith('代办')) {
      triggerWord = '代办';
    } else if (cleaned.startsWith('待办')) {
      triggerWord = '待办';
    }

    if (triggerWord == null) {
      log('[ListExtractor] 未命中触发词"代办/待办"，跳过清单提取');
      return ExtractionResult(isList: false, normalizedText: cleaned);
    }

    final payload = cleaned
        .substring(triggerWord.length)
        .trim()
        .replaceAll(RegExp(r'^[，、,]\s*'), '')
        .replaceAll(RegExp(r'\s*[，、,]\s*$'), '');
    log('[ListExtractor] 命中触发词"$triggerWord"，剥离后内容: "$payload"');

    if (payload.isEmpty) {
      log('[ListExtractor] 触发词后无内容，跳过清单提取');
      return ExtractionResult(isList: false, normalizedText: cleaned);
    }

    final intent = _detectIntent(payload);
    log(
      '[ListExtractor] 意图检测(仅用于分类): type=${intent.type}, '
      'score=${intent.score}',
    );

    final segments = _splitEntries(payload);
    log('[ListExtractor] 拆分结果: $segments');

    if (segments.length < 2) {
      return ExtractionResult(isList: false, normalizedText: cleaned);
    }

    final items = segments
        .map((s) => _extractStructure(s, intent.type ?? '清单'))
        .toList();

    final classified = _classify(items, intent.type ?? '清单');

    return ExtractionResult(
      isList: true,
      items: classified,
      normalizedText: cleaned,
      detectedIntent: intent.type,
    );
  }

  String _preprocess(String text) {
    var result = text;

    result = result.replaceAll(',', '，');

    for (final word in _fillerWords) {
      result = result.replaceAll(word, '');
    }

    result = result.trim();

    return result;
  }

  _IntentResult _detectIntent(String text) {
    int score = 0;
    String? intentType;

    final dunCount = '、'.allMatches(text).length;
    if (dunCount >= 1) score += 3;

    final commaParts = text.split('，').where((s) => s.trim().isNotEmpty).length;
    if (commaParts >= 5) {
      score += 3;
    } else if (commaParts >= 3 && dunCount >= 1) {
      score += 3;
    } else if (commaParts >= 3) {
      score += 1;
    }

    int enumCount = 0;
    for (final conn in _enumConnectors) {
      enumCount += conn.allMatches(text).length;
    }
    if (enumCount >= 2) score += 2;
    if (enumCount >= 1) score += 1;

    final quantPattern = RegExp(r'\d+\s*' + _measureWordPattern);
    final quantCount = quantPattern.allMatches(text).length;
    if (quantCount >= 2) score += 2;
    if (quantCount >= 1) score += 1;

    bool hasShoppingVerb = false;
    for (final verb in _shoppingVerbs) {
      if (text.contains(verb)) {
        hasShoppingVerb = true;
        break;
      }
    }
    if (hasShoppingVerb) {
      score += 1;
      intentType = '购物';
    }

    bool hasTaskVerb = false;
    for (final verb in _taskVerbs) {
      if (text.contains(verb)) {
        hasTaskVerb = true;
        break;
      }
    }
    if (hasTaskVerb) {
      score += 1;
      intentType ??= '任务';
    }

    intentType ??= (score >= 2) ? '清单' : null;

    final dunParts = text.split('、').where((s) => s.trim().isNotEmpty).length;

    if (commaParts < 2 && dunParts < 2 && enumCount < 1 && quantCount < 2) {
      score -= 5;
    }

    final hasLocationKeyword = text.contains('放在') || text.contains('在');
    if (hasLocationKeyword &&
        !hasShoppingVerb &&
        !hasTaskVerb &&
        dunCount == 0) {
      score -= 3;
    }

    final commaSegments = text
        .split('，')
        .where((s) => s.trim().isNotEmpty)
        .toList();
    if (commaSegments.length >= 3) {
      final lengths = commaSegments.map((s) => s.trim().length).toList();
      final maxLen = lengths.reduce((a, b) => a > b ? a : b);
      final minLen = lengths.reduce((a, b) => a < b ? a : b);
      if (minLen > 0 && maxLen > minLen * 5) {
        score -= 4;
      }
    }

    final narrativePatterns = [
      RegExp(r'当.*就'),
      RegExp(r'如果.*就'),
      RegExp(r'只要.*就'),
    ];
    final narrativeStarts = ['新增了', '更新了', '添加了', '修复了'];
    final narrativeKeywords = ['全程', '之后就会', '就可以', '就能', '弹出提醒'];

    bool isNarrative = false;
    for (final p in narrativePatterns) {
      if (p.hasMatch(text)) {
        isNarrative = true;
        break;
      }
    }
    if (!isNarrative) {
      for (final s in narrativeStarts) {
        if (text.startsWith(s)) {
          isNarrative = true;
          break;
        }
      }
    }
    if (!isNarrative) {
      for (final k in narrativeKeywords) {
        if (text.contains(k)) {
          isNarrative = true;
          break;
        }
      }
    }
    if (isNarrative) score -= 3;

    if (commaSegments.length >= 3) {
      final sentencePattern = RegExp(r'[会能否可以了着过]');
      final sentenceCount = commaSegments
          .where((s) => sentencePattern.hasMatch(s))
          .length;
      if (sentenceCount > commaSegments.length / 2) {
        score -= 3;
      }
    }

    if (text.startsWith('记录一下') || text.startsWith('记一下')) {
      return _IntentResult(isList: false, score: score);
    }

    final isList = score >= 2;
    return _IntentResult(isList: isList, type: intentType, score: score);
  }

  List<String> _splitEntries(String text) {
    List<String> parts;

    parts = text.split('、');
    if (parts.where((s) => s.trim().isNotEmpty).length >= 2) {
      return _cleanParts(parts);
    }

    parts = text.split('，');
    if (parts.where((s) => s.trim().isNotEmpty).length >= 2) {
      return _cleanParts(parts);
    }

    final enumPattern = RegExp(r'(?:然后|接着|再|还有|还|并且|而且|同时|另外|之后|随后)');
    parts = text.split(enumPattern);
    if (parts.where((s) => s.trim().isNotEmpty).length >= 2) {
      return _cleanParts(parts);
    }

    return [text.trim()].where((s) => s.isNotEmpty).toList();
  }

  List<String> _cleanParts(List<String> parts) {
    return parts.map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  }

  TodoItem _extractStructure(String segment, String intentType) {
    var remaining = segment.trim();
    int? quantity;
    String? unit;
    String? time;

    final timeMatch = _timePattern.firstMatch(remaining);
    if (timeMatch != null) {
      time = timeMatch.group(0);
      remaining = remaining.replaceFirst(timeMatch.group(0)!, '').trim();
    }

    for (final entry in _chineseNumberMap.entries) {
      remaining = remaining.replaceAll(entry.key, entry.value);
    }

    final quantPattern = RegExp(r'(\d+)\s*' + _measureWordPattern);
    final quantMatch = quantPattern.firstMatch(remaining);
    if (quantMatch != null) {
      quantity = int.tryParse(quantMatch.group(1)!);
      unit = quantMatch.group(2);
      remaining = remaining.replaceFirst(quantMatch.group(0)!, '').trim();
    }

    for (final prefix in _leadVerbPrefixes) {
      if (remaining.startsWith(prefix)) {
        remaining = remaining.substring(prefix.length).trim();
        break;
      }
    }

    for (final mod in _quantityModifiers) {
      if (remaining.endsWith(mod)) {
        remaining = remaining
            .substring(0, remaining.length - mod.length)
            .trim();
        break;
      }
      if (remaining.startsWith(mod)) {
        remaining = remaining.substring(mod.length).trim();
        break;
      }
    }

    remaining = remaining.replaceAll(RegExp(r'^[，、,。.]\s*'), '');
    remaining = remaining.replaceAll(RegExp(r'\s*[，、,。.]\s*$'), '');
    remaining = remaining.trim();

    return TodoItem(
      content: remaining.isNotEmpty ? remaining : segment.trim(),
      quantity: quantity,
      unit: unit,
      category: '未分类',
      time: time,
      rawSegment: segment.trim(),
    );
  }

  List<TodoItem> _classify(List<TodoItem> items, String fallback) {
    return items.map((item) {
      final text = '${item.content} ${item.rawSegment ?? ''}';

      for (final entry in _categoryKeywords.entries) {
        for (final keyword in entry.value) {
          if (text.contains(keyword)) {
            return TodoItem(
              content: item.content,
              quantity: item.quantity,
              unit: item.unit,
              category: entry.key,
              time: item.time,
              rawSegment: item.rawSegment,
            );
          }
        }
      }

      return TodoItem(
        content: item.content,
        quantity: item.quantity,
        unit: item.unit,
        category: fallback,
        time: item.time,
        rawSegment: item.rawSegment,
      );
    }).toList();
  }
}
