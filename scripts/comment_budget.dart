import 'dart:convert';
import 'dart:io';

const String defaultRoot = 'lib';
const String baselinePath = 'scripts/comment_baseline.json';

final RegExp directivePattern = RegExp(
  r'^(ignore:|ignore_for_file:|coverage:ignore|dart\s+format\s+(?:off|on)|#docregion|#enddocregion|#region\s+replica-only|#endregion)',
);

void main(List<String> args) {
  final parsed = _Args.parse(args);
  switch (parsed.command) {
    case 'check':
      exitCode = _runCheck(parsed);
    case 'update':
      exitCode = _runUpdate(parsed);
    case 'export':
      exitCode = _runExport(parsed);
    case 'strip':
      exitCode = _runStrip(parsed);
    case 'lines':
      exitCode = _runLines(parsed);
    case 'help':
    case '--help':
    case '-h':
      _printHelp();
    default:
      stderr.writeln('未知命令: ${parsed.command}');
      _printHelp();
      exitCode = 64;
  }
}

void _printHelp() {
  stdout.writeln('''
用法: dart run scripts/comment_budget.dart <命令> [选项]

命令:
  check    对比 scripts/comment_baseline.json，任何文件注释行数高于基线即失败（默认）
  update   用当前统计重写基线；默认拒绝调高，确需调高加 --allow-increase
  export   导出注释清单 Markdown，配合 --out 指定输出文件
  strip    删除指定范围内的注释（保留工具指令），删除后请格式化并跑测试
  lines    逐条打印注释的起止行，用于排查与清单核对

选项:
  --dir <path>        作用目录，默认 lib
  --out <path>        export 的输出文件，默认 build/comment_inventory.md
  --allow-increase    update 时允许把某个文件的基线调高（原则上禁止）
  <file>...           只处理显式列出的文件''');
}

class _Args {
  _Args({
    required this.command,
    this.dir,
    this.out,
    this.files = const [],
    this.allowIncrease = false,
  });

  final String command;
  final String? dir;
  final String? out;
  final List<String> files;
  final bool allowIncrease;

  static _Args parse(List<String> raw) {
    var command = 'check';
    String? dir;
    String? out;
    final files = <String>[];
    var allowIncrease = false;
    var i = 0;
    while (i < raw.length) {
      final arg = raw[i];
      if (i == 0 && !arg.startsWith('-')) {
        command = arg;
        i++;
        continue;
      }
      switch (arg) {
        case '--dir':
          i++;
          if (i < raw.length) dir = raw[i];
        case '--out':
          i++;
          if (i < raw.length) out = raw[i];
        case '--allow-increase':
          allowIncrease = true;
        default:
          files.add(arg);
      }
      i++;
    }
    return _Args(
      command: command,
      dir: dir,
      out: out,
      files: files,
      allowIncrease: allowIncrease,
    );
  }
}

class _Comment {
  _Comment(this.start, this.end, {required this.isLine});

  final int start;
  final int end;
  final bool isLine;
}

class _ScanResult {
  _ScanResult(this.comments, this.commentLines);

  final List<_Comment> comments;
  final int commentLines;
}

class _FileCount {
  _FileCount(this.path, this.comments, this.commentLines, this.source);

  final String path;
  final List<_Comment> comments;
  final int commentLines;
  final String source;
}

_ScanResult _scan(String source) {
  final comments = <_Comment>[];
  final stack = <_Mode>[_Mode.code(0)];
  final length = source.length;
  var i = 0;
  while (i < length) {
    final mode = stack.last;
    if (mode.kind == _ModeKind.code) {
      if (i + 1 < length && source[i] == '/' && source[i + 1] == '/') {
        final start = i;
        i += 2;
        while (i < length && source[i] != '\n') {
          i++;
        }
        comments.add(_Comment(start, i, isLine: true));
        continue;
      }
      if (i + 1 < length && source[i] == '/' && source[i + 1] == '*') {
        final start = i;
        i += 2;
        var depth = 1;
        while (i < length && depth > 0) {
          if (i + 1 < length && source[i] == '/' && source[i + 1] == '*') {
            depth++;
            i += 2;
          } else if (i + 1 < length &&
              source[i] == '*' &&
              source[i + 1] == '/') {
            depth--;
            i += 2;
          } else {
            i++;
          }
        }
        comments.add(_Comment(start, i, isLine: false));
        continue;
      }
      final char = source[i];
      final rawPrefix =
          (char == 'r' || char == 'R') &&
          i + 1 < length &&
          (source[i + 1] == "'" || source[i + 1] == '"') &&
          !_isIdentifierPart(i == 0 ? null : source[i - 1]);
      if (rawPrefix) {
        final triple = _isTripleAt(source, i + 1);
        stack.add(_Mode.string(source[i + 1], triple, true));
        i += 1 + (triple ? 3 : 1);
        continue;
      }
      if (char == "'" || char == '"') {
        stack.add(_Mode.string(char, _isTripleAt(source, i), false));
        i += _isTripleAt(source, i) ? 3 : 1;
        continue;
      }
      if (mode.braceDepth > 0) {
        if (char == '{') {
          mode.braceDepth++;
        } else if (char == '}') {
          mode.braceDepth--;
          if (mode.braceDepth == 0) {
            stack.removeLast();
          }
        }
      }
      i++;
      continue;
    }

    if (source[i] == '\\' && !mode.raw) {
      i += 2;
      continue;
    }
    if (!mode.raw && source[i] == r'$') {
      if (i + 1 < length && source[i + 1] == '{') {
        stack.add(_Mode.code(1));
        i += 2;
        continue;
      }
      if (i + 1 < length && _isIdentifierStart(source[i + 1])) {
        i += 2;
        while (i < length && _isIdentifierPart(source[i])) {
          i++;
        }
        continue;
      }
      i++;
      continue;
    }
    if (source[i] == mode.quote) {
      if (mode.triple) {
        if (i + 2 < length &&
            source[i + 1] == mode.quote &&
            source[i + 2] == mode.quote) {
          stack.removeLast();
          i += 3;
          continue;
        }
      } else {
        stack.removeLast();
        i++;
        continue;
      }
    }
    i++;
  }

  final starts = _lineStarts(source);
  final countedLines = <int>{};
  for (final comment in comments) {
    if (_isDirective(source, comment)) continue;
    final first = _lineOf(starts, comment.start);
    final last = _lineOf(
      starts,
      comment.end > comment.start ? comment.end - 1 : comment.start,
    );
    for (var line = first; line <= last; line++) {
      countedLines.add(line);
    }
  }
  return _ScanResult(comments, countedLines.length);
}

class _Mode {
  _Mode.code(this.braceDepth)
    : kind = _ModeKind.code,
      quote = '',
      triple = false,
      raw = false;

  _Mode.string(this.quote, this.triple, this.raw)
    : kind = _ModeKind.string,
      braceDepth = 0;

  final _ModeKind kind;
  final String quote;
  final bool triple;
  final bool raw;
  int braceDepth;
}

enum _ModeKind { code, string }

bool _isTripleAt(String source, int index) {
  if (index + 2 >= source.length) return false;
  final quote = source[index];
  return source[index + 1] == quote && source[index + 2] == quote;
}

bool _isIdentifierStart(String char) {
  final unit = char.codeUnitAt(0);
  return (unit >= 65 && unit <= 90) ||
      (unit >= 97 && unit <= 122) ||
      unit == 95 ||
      unit == 36;
}

bool _isIdentifierPart(String? char) {
  if (char == null) return false;
  final unit = char.codeUnitAt(0);
  return _isIdentifierStart(char) || (unit >= 48 && unit <= 57);
}

bool _isDirective(String source, _Comment comment) {
  var text = source.substring(comment.start + 2, comment.end);
  if (!comment.isLine && text.endsWith('*/')) {
    text = text.substring(0, text.length - 2);
  }
  return directivePattern.hasMatch(text.trimLeft());
}

List<int> _lineStarts(String source) {
  final starts = <int>[0];
  for (var i = 0; i < source.length; i++) {
    if (source.codeUnitAt(i) == 10) starts.add(i + 1);
  }
  return starts;
}

int _lineOf(List<int> starts, int offset) {
  var low = 0;
  var high = starts.length - 1;
  while (low < high) {
    final mid = (low + high + 1) >> 1;
    if (starts[mid] <= offset) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }
  return low;
}

String _relativePath(String path) => path.replaceAll('\\', '/');

List<File> _collectFiles(_Args args) {
  if (args.files.isNotEmpty) {
    return args.files.map(File.new).where(_exists).toList();
  }
  final root = Directory(args.dir ?? defaultRoot);
  if (!root.existsSync()) {
    throw StateError('目录不存在: ${root.path}');
  }
  final files = root
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => file.path.endsWith('.dart'))
      .toList();
  files.sort((a, b) => a.path.compareTo(b.path));
  return files;
}

bool _exists(File file) {
  if (!file.existsSync()) {
    stderr.writeln('文件不存在: ${file.path}');
    return false;
  }
  return true;
}

Map<String, _FileCount> _countAll(List<File> files) {
  final counts = <String, _FileCount>{};
  for (final file in files) {
    final source = file.readAsStringSync();
    final result = _scan(source);
    counts[_relativePath(file.path)] = _FileCount(
      _relativePath(file.path),
      result.comments,
      result.commentLines,
      source,
    );
  }
  return counts;
}

Map<String, dynamic> _readBaseline() {
  final file = File(baselinePath);
  if (!file.existsSync()) return <String, dynamic>{};
  final decoded = jsonDecode(file.readAsStringSync());
  if (decoded is! Map<String, dynamic>) return <String, dynamic>{};
  return decoded;
}

Map<String, int> _baselineFiles(Map<String, dynamic> baseline) {
  final raw = baseline['files'];
  if (raw is! Map<String, dynamic>) return <String, int>{};
  return raw.map((key, value) => MapEntry(key, (value as num).toInt()));
}

int _runCheck(_Args args) {
  final counts = _countAll(_collectFiles(args));
  final baseline = _baselineFiles(_readBaseline());
  final violations = <String>[];
  var currentTotal = 0;
  var baselineTotal = 0;
  counts.forEach((path, count) {
    currentTotal += count.commentLines;
    final allowed = baseline[path];
    if (allowed == null) {
      baselineTotal += 0;
      if (count.commentLines > 0) {
        violations.add('$path: 新文件含 ${count.commentLines} 行注释，基线为 0');
      }
      return;
    }
    baselineTotal += allowed;
    if (count.commentLines > allowed) {
      violations.add(
        '$path: ${count.commentLines} 行 > 基线 $allowed 行 '
        '(+${count.commentLines - allowed})',
      );
    }
  });
  baseline.forEach((path, value) {
    if (!counts.containsKey(path)) baselineTotal += value;
  });
  stdout.writeln(
    '注释预算检查: ${counts.length} 个文件, 当前 $currentTotal 行, '
    '基线 $baselineTotal 行',
  );
  if (violations.isEmpty) {
    stdout.writeln('通过：没有文件超过基线');
    return 0;
  }
  stderr.writeln('失败：以下文件新增了注释');
  for (final line in violations) {
    stderr.writeln('  - $line');
  }
  return 1;
}

int _runUpdate(_Args args) {
  final counts = _countAll(_collectFiles(args));
  final previous = _baselineFiles(_readBaseline());
  final increases = <String>[];
  counts.forEach((path, count) {
    final old = previous[path];
    if (old != null && count.commentLines > old) {
      increases.add('$path: $old -> ${count.commentLines}');
    }
  });
  if (increases.isNotEmpty && !args.allowIncrease) {
    stderr.writeln('拒绝更新：以下文件注释行数上升（基线只允许下降）');
    for (final line in increases) {
      stderr.writeln('  - $line');
    }
    stderr.writeln('如确需调高，加 --allow-increase 并说明原因');
    return 1;
  }
  final files = <String, int>{};
  counts.forEach((path, count) {
    files[path] = count.commentLines;
  });
  final sortedKeys = files.keys.toList()..sort();
  final sorted = <String, int>{for (final key in sortedKeys) key: files[key]!};
  final payload = <String, dynamic>{
    'note': '注释预算基线：每个文件的注释行数只允许下降。由 scripts/comment_budget.dart --update 生成。',
    'root': args.dir ?? defaultRoot,
    'files': sorted,
  };
  File(baselinePath)
    ..createSync(recursive: true)
    ..writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(payload)}\n',
    );
  final total = sorted.values.fold<int>(0, (sum, value) => sum + value);
  stdout.writeln('基线已更新: ${sorted.length} 个文件, 合计 $total 行 -> $baselinePath');
  var removedFiles = 0;
  for (final path in previous.keys) {
    if (!sorted.containsKey(path)) removedFiles++;
  }
  if (removedFiles > 0) {
    stdout.writeln('已移除 $removedFiles 个不存在的文件条目');
  }
  return 0;
}

int _runExport(_Args args) {
  final counts = _countAll(_collectFiles(args));
  final out = args.out ?? 'build/comment_inventory.md';
  final buffer = StringBuffer();
  var total = 0;
  counts.forEach((path, count) {
    total += count.commentLines;
  });
  buffer.writeln('# 注释清单');
  buffer.writeln();
  buffer.writeln('共 ${counts.length} 个文件、$total 行注释。');
  buffer.writeln();
  counts.forEach((path, count) {
    if (count.commentLines == 0) return;
    buffer.writeln('## $path (${count.commentLines})');
    buffer.writeln();
    for (final block in _blocks(count)) {
      final startLine = _lineOf(_lineStarts(count.source), block.start) + 1;
      final endLine = _lineOf(_lineStarts(count.source), block.end - 1) + 1;
      buffer.writeln('### L$startLine-L$endLine');
      buffer.writeln('```dart');
      buffer.writeln(
        count.source.substring(block.start, block.end).trimRight(),
      );
      buffer.writeln('```');
      buffer.writeln();
    }
  });
  final file = File(out);
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(buffer.toString());
  stdout.writeln('清单已写入 $out（$total 行注释）');
  return 0;
}

List<_Comment> _blocks(_FileCount count) {
  final blocks = <_Comment>[];
  final lineStarts = _lineStarts(count.source);
  for (final comment in count.comments) {
    if (_isDirective(count.source, comment)) continue;
    if (blocks.isEmpty) {
      blocks.add(comment);
      continue;
    }
    final previous = blocks.last;
    final previousEndLine = _lineOf(lineStarts, previous.end - 1);
    final currentStartLine = _lineOf(lineStarts, comment.start);
    if (currentStartLine <= previousEndLine + 1) {
      blocks[blocks.length - 1] = _Comment(
        previous.start,
        comment.end,
        isLine: previous.isLine && comment.isLine,
      );
    } else {
      blocks.add(comment);
    }
  }
  return blocks;
}

int _runStrip(_Args args) {
  if (args.files.isEmpty && args.dir == null) {
    stderr.writeln('strip 必须显式指定 --dir 或文件列表，避免误删全仓注释');
    return 64;
  }
  final files = _collectFiles(args);
  if (files.isEmpty) {
    stderr.writeln('没有匹配到 .dart 文件');
    return 1;
  }
  var changedFiles = 0;
  var removedLines = 0;
  for (final file in files) {
    final source = file.readAsStringSync();
    final result = _scan(source);
    final selected = result.comments
        .where((comment) => !_isDirective(source, comment))
        .toList();
    if (selected.isEmpty) continue;
    final stripped = _strip(source, selected);
    if (stripped == source) continue;
    final before = '\n'.allMatches(source).length;
    final after = '\n'.allMatches(stripped).length;
    if (before - after > 0) removedLines += before - after;
    file.writeAsStringSync(stripped);
    changedFiles++;
  }
  stdout.writeln(
    '已处理 ${files.length} 个文件: 修改 $changedFiles 个, 删除约 $removedLines 行',
  );
  return 0;
}

int _runLines(_Args args) {
  for (final file in _collectFiles(args)) {
    final source = file.readAsStringSync();
    final result = _scan(source);
    final starts = _lineStarts(source);
    for (final comment in result.comments) {
      final first = _lineOf(starts, comment.start) + 1;
      final last =
          _lineOf(
            starts,
            comment.end > comment.start ? comment.end - 1 : comment.start,
          ) +
          1;
      final suffix = _isDirective(source, comment) ? ' [directive]' : '';
      stdout.writeln('${_relativePath(file.path)}:$first-$last$suffix');
    }
  }
  return 0;
}

String _strip(String source, List<_Comment> comments) {
  final chars = source.split('');
  for (final comment in comments) {
    for (var i = comment.start; i < comment.end && i < chars.length; i++) {
      if (chars[i] != '\n' && chars[i] != '\r') chars[i] = ' ';
    }
  }
  final lineStarts = _lineStarts(source);
  final removedLines = <int>{};
  for (final comment in comments) {
    final first = _lineOf(lineStarts, comment.start);
    final last = _lineOf(
      lineStarts,
      comment.end > comment.start ? comment.end - 1 : comment.start,
    );
    for (var line = first; line <= last; line++) {
      removedLines.add(line);
    }
  }
  final output = <String>[];
  for (var line = 0; line < lineStarts.length; line++) {
    final start = lineStarts[line];
    final end = line + 1 < lineStarts.length
        ? lineStarts[line + 1]
        : source.length;
    final text = chars.sublist(start, end).join();
    if (removedLines.contains(line) && text.trim().isEmpty) continue;
    output.add(text);
  }
  var result = output.join();
  if (result.isNotEmpty && !result.endsWith('\n')) result += '\n';
  return result;
}
