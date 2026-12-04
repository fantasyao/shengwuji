import 'package:path/path.dart' as p;

import 'diary_tag.dart';

String generateItemsCsv(List<Map<String, dynamic>> items) {
  final rows = [
    ['物品', '位置'],
  ];
  for (var item in items) {
    rows.add([
      escapeCsvField(item['name']?.toString() ?? ''),
      escapeCsvField(item['location']?.toString() ?? ''),
    ]);
  }
  return rows.map((row) => row.join(',')).join('\n');
}

String generateDiaryCsv(List<Map<String, dynamic>> diaries) {
  final rows = [
    ['ID', '内容', '创建时间', '音频文件', '时长(秒)', '标注', '归档', '排序', '置顶'],
  ];
  for (var diary in diaries) {
    rows.add([
      diary['id']?.toString() ?? '',
      escapeCsvField(diary['content']?.toString() ?? ''),
      diary['created_at']?.toString() ?? '',
      diary['audio_path'] != null
          ? p.basename(diary['audio_path'].toString())
          : '',
      diary['duration']?.toString() ?? '',
      diary['tag']?.toString() ?? '',
      diary['is_archived']?.toString() ?? '0',
      diary['sort_order']?.toString() ?? '',
      diary['is_pinned']?.toString() ?? '0',
    ]);
  }
  return rows.map((row) => row.join(',')).join('\n');
}

String escapeCsvField(String value) {
  if (value.contains(',') ||
      value.contains('"') ||
      value.contains('\n') ||
      value.contains('\r')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}

List<Map<String, String>> parseItemsCsv(String csvContent) {
  final records = splitCsvRecords(csvContent);
  final items = <Map<String, String>>[];

  for (var i = 1; i < records.length; i++) {
    final line = records[i].trim();
    if (line.isEmpty) continue;

    final parts = parseCsvLine(line);
    if (parts.length >= 2) {
      items.add({'name': parts[0], 'location': parts[1]});
    }
  }
  return items;
}

List<Map<String, dynamic>> parseDiaryCsv(String csvContent) {
  final records = splitCsvRecords(csvContent);
  final diaries = <Map<String, dynamic>>[];

  for (var i = 1; i < records.length; i++) {
    final line = records[i].trim();
    if (line.isEmpty) continue;

    final parts = parseCsvLine(line);
    if (parts.length >= 5) {
      final audioPath = parts[3].isNotEmpty ? parts[3] : null;
      diaries.add({
        'id': int.tryParse(parts[0]),
        'content': parts[1],
        'created_at': normalizeCreatedAt(parts[2]),
        'audio_path': audioPath,
        'duration': parts[4].isNotEmpty ? int.tryParse(parts[4]) : null,
        'tag': parts.length > 5 && DiaryTag.isValid(parts[5]) ? parts[5] : null,
        'is_archived': parts.length > 6 && parts[6].trim() == '1' ? 1 : 0,
        'sort_order': parts.length > 7 ? int.tryParse(parts[7].trim()) : null,
        'is_pinned':
            parts.length > 8 && parts[8].trim() == '1' && parts[6].trim() != '1'
            ? 1
            : 0,
      });
    }
  }
  return diaries;
}

List<String> parseCsvLine(String line) {
  final result = <String>[];
  String current = '';
  bool inQuotes = false;

  for (int i = 0; i < line.length; i++) {
    final char = line[i];

    if (char == '"') {
      if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
        current += '"';
        i++;
      } else {
        inQuotes = !inQuotes;
      }
    } else if (char == ',' && !inQuotes) {
      result.add(current);
      current = '';
    } else {
      current += char;
    }
  }
  result.add(current);
  return result;
}

List<String> splitCsvRecords(String csvContent) {
  final records = <String>[];
  final current = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < csvContent.length; i++) {
    final char = csvContent[i];
    if (char == '"') {
      inQuotes = !inQuotes;
      current.write(char);
    } else if (char == '\n' && !inQuotes) {
      records.add(current.toString());
      current.clear();
    } else {
      current.write(char);
    }
  }
  if (current.isNotEmpty) records.add(current.toString());
  return records;
}

String normalizeCreatedAt(String raw) {
  final dt = DateTime.tryParse(raw);
  return dt?.toIso8601String() ?? raw;
}

String diaryDedupeKey(String content, String createdAt) {
  final dt = DateTime.tryParse(createdAt);
  final ts = dt == null
      ? createdAt
      : (dt.millisecondsSinceEpoch ~/ 1000).toString();
  return '$content|$ts';
}
