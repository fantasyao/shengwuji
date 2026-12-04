import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

void log(Object? message, [Object? arg, Object? arg2, Object? arg3]) {
  final parts = [
    message,
    arg,
    arg2,
    arg3,
  ].where((e) => e != null).map((e) => e.toString());
  final msg = parts.join(' ');
  // ignore: avoid_print
  print(msg);
  AppLogger.appLog(msg);
}

class AppLogger {
  static final List<String> _logs = [];
  static const int _maxLines = 2000;

  static IOSink? _sink;
  static File? _file;
  static String _engine = 'main';
  static int _lineCount = 0;
  static bool _opening = false;
  static bool _compacting = false;
  static bool _exporting = false;
  static int _generation = 0;
  static final List<String> _pending = [];

  @visibleForTesting
  static int keepLines = 1000;

  @visibleForTesting
  static int compactThreshold = 2000;

  @visibleForTesting
  static Directory Function()? directoryProvider;

  static void setEngine(String engine) {
    final safe = engine.replaceAll(RegExp(r'[^a-z0-9_]'), '_');
    _engine = safe.isEmpty ? 'main' : safe;
  }

  static String get _fileName =>
      _engine == 'main' ? 'runtime_log.txt' : 'runtime_log_$_engine.txt';

  static void appLog(String message) {
    final timestamp = DateTime.now().toString().substring(11, 23);
    final line = '[$timestamp] $message';
    _logs.add(line);
    if (_logs.length > _maxLines) {
      _logs.removeRange(0, _logs.length - _maxLines);
    }
    _writeToFile(line);
  }

  static void _writeToFile(String line) {
    final sink = _sink;
    if (sink != null) {
      _emit(sink, line);
      return;
    }
    _pending.add(line);
    if (_pending.length > 500) {
      _pending.removeRange(0, _pending.length - 500);
    }
    unawaited(_ensureSink());
  }

  static void _emit(IOSink sink, String line) {
    try {
      sink.writeln(line);
      _lineCount++;
      _maybeCompact();
    } catch (_) {}
  }

  static Future<void> _ensureSink({bool writeHeader = true}) async {
    if (_sink != null || _opening || _compacting || _exporting) return;
    _opening = true;
    try {
      final dir = await _resolveDir();
      final file = File('${dir.path}/$_fileName');
      _lineCount = await _compactIfNeeded(file);
      final sink = file.openWrite(mode: FileMode.append);
      if (writeHeader) {
        sink.writeln(
          '=== 会话开始 ${DateTime.now().toIso8601String()} | '
          '${Platform.operatingSystem} ${Platform.operatingSystemVersion} ===',
        );
        _lineCount++;
      }
      _file = file;
      _sink = sink;
      for (final line in _pending) {
        _emit(sink, line);
      }
      _pending.clear();
    } catch (_) {
    } finally {
      _opening = false;
    }
    _maybeCompact();
  }

  static Future<int> _compactIfNeeded(File file) async {
    List<String> lines;
    try {
      if (!await file.exists()) return 0;
      lines = await file.readAsLines();
    } catch (_) {
      return 0;
    }
    if (lines.length <= compactThreshold) return lines.length;
    final written = await _rewriteCompacted(file, lines);
    return written ?? lines.length;
  }

  static void _maybeCompact() {
    if (_lineCount <= compactThreshold) return;
    if (_sink == null || _opening || _compacting || _exporting) return;
    unawaited(_compact());
  }

  static Future<void> _compact() async {
    if (_compacting || _sink == null || _exporting) return;
    _compacting = true;
    final gen = _generation;
    final oldSink = _sink;
    final oldFile = _file;
    _sink = null;
    try {
      if (oldSink != null) {
        try {
          await oldSink.flush();
          await oldSink.close();
        } catch (_) {}
      }
      if (oldFile != null) {
        try {
          final lines = await oldFile.readAsLines();
          final written = await _rewriteCompacted(oldFile, lines);
          if (written != null) _lineCount = written;
        } catch (_) {}
      }
    } finally {
      _compacting = false;
    }
    if (gen == _generation) await _ensureSink(writeHeader: false);
  }

  static Future<int?> _rewriteCompacted(File file, List<String> lines) async {
    final compacted = _buildCompacted(lines);
    final tmp = File('${file.path}.tmp');
    try {
      await tmp.writeAsString('${compacted.join('\n')}\n', flush: true);
      await tmp.rename(file.path);
      return compacted.length;
    } catch (_) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
      return null;
    }
  }

  static List<String> _buildCompacted(List<String> lines) {
    final out = <String>['=== 日志压缩：设备信息固定置顶，保留最近 $keepLines 行 ==='];
    final pinned = <int>{};
    final header = _lastSessionHeaderIndex(lines);
    if (header >= 0) {
      out.add(lines[header]);
      pinned.add(header);
    }
    final diagnostics = _latestDiagnostics(lines);
    out.addAll(diagnostics.lines);
    pinned.addAll(diagnostics.indices);

    final tail = <String>[];
    for (var i = lines.length - 1; i >= 0 && tail.length < keepLines; i--) {
      if (pinned.contains(i)) continue;
      tail.add(lines[i]);
    }
    out.addAll(tail.reversed);
    return out;
  }

  static int _lastSessionHeaderIndex(List<String> lines) {
    for (var i = lines.length - 1; i >= 0; i--) {
      if (lines[i].startsWith('=== 会话开始')) return i;
    }
    return -1;
  }

  static final RegExp _diagnosticsTag = RegExp(r'\[设备诊断/([^\]]+)\]');

  static ({List<String> lines, Set<int> indices}) _latestDiagnostics(
    List<String> lines,
  ) {
    final blocks = <String, ({int start, int end})>{};
    var engine = '';
    var start = -1;

    void flush(int end) {
      if (engine.isNotEmpty && start >= 0) {
        blocks[engine] = (start: start, end: end);
      }
      engine = '';
      start = -1;
    }

    for (var i = 0; i < lines.length; i++) {
      final match = _diagnosticsTag.firstMatch(lines[i]);
      final info = match != null && lines[i].contains('📱')
          ? match.group(1)!
          : null;
      if (info != null && info == engine) continue;
      flush(i);
      if (info != null) {
        engine = info;
        start = i;
      }
    }
    flush(lines.length);

    final out = <String>[];
    final indices = <int>{};
    for (final block in blocks.values) {
      for (var i = block.start; i < block.end; i++) {
        out.add(lines[i]);
        indices.add(i);
      }
    }
    return (lines: out, indices: indices);
  }

  static Future<Directory> _resolveDir() async {
    final provider = directoryProvider;
    if (provider != null) return provider();
    return getTemporaryDirectory();
  }

  static Future<void> exportAndShare() async {
    while (_opening || _compacting) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    await _ensureSink();
    final sink = _sink;
    _exporting = true;
    _sink = null;
    File? merged;
    try {
      if (sink != null) {
        try {
          await sink.flush();
        } catch (_) {}
      }
      merged = await _writeMergedExport();
    } catch (_) {
      merged = null;
    } finally {
      if (sink != null && _sink == null) {
        _sink = sink;
        for (final line in _pending) {
          _emit(sink, line);
        }
        _pending.clear();
      }
      _exporting = false;
      _maybeCompact();
    }

    if (merged != null) {
      await Share.shareXFiles([XFile(merged.path)], text: '应用运行日志');
      return;
    }

    final buffer = StringBuffer();
    buffer.writeln('=== 应用运行日志 ===');
    buffer.writeln('导出时间: ${DateTime.now().toIso8601String()}');
    buffer.writeln(
      '设备: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
    );
    buffer.writeln('日志条数: ${_logs.length}');
    buffer.writeln('');
    for (final line in _logs) {
      buffer.writeln(line);
    }
    final dir = await getTemporaryDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final fallback = File('${dir.path}/app_log_$timestamp.txt');
    await fallback.writeAsString(buffer.toString());
    await Share.shareXFiles([
      XFile(fallback.path),
    ], text: '应用运行日志 (${_logs.length}条)');
  }

  static String _engineLabel(File file) {
    final name = file.uri.pathSegments.last;
    final label = name.substring('runtime_log_'.length, name.length - 4);
    return switch (label) {
      'overlay' => '悬浮窗',
      'voice_provider' => '语音 Provider',
      _ => label,
    };
  }

  static Future<File> _writeMergedExport() async {
    final dir = await _resolveDir();
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}_'
        '${now.millisecond.toString().padLeft(3, '0')}';
    final merged = File('${dir.path}/声物记运行日志_$stamp.txt');
    final sink = merged.openWrite(mode: FileMode.write);
    try {
      sink.writeln('=== 声物记运行日志 ===');
      sink.writeln('导出时间: ${now.toIso8601String()}');
      sink.writeln(
        '设备: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      );

      Future<bool> addSection(String title, File? file) async {
        List<int>? bytes;
        if (file != null) {
          try {
            if (await file.exists()) bytes = await file.readAsBytes();
          } catch (_) {}
        }
        if (bytes == null || bytes.isEmpty) return false;
        sink.writeln();
        sink.writeln('========== $title ==========');
        sink.add(bytes);
        if (bytes.last != 0x0a) sink.writeln();
        return true;
      }

      final mainLog = File('${dir.path}/runtime_log.txt');
      final hasDartOld = await addSection(
        'Dart 运行日志（上一代 .old，旧版本遗留）',
        File('${mainLog.path}.old'),
      );
      final hasDartCurrent = await addSection('Dart 运行日志', mainLog);

      final engineFiles = <File>[];
      try {
        await for (final entity in dir.list()) {
          if (entity is! File) continue;
          final name = entity.uri.pathSegments.last;
          if (!name.startsWith('runtime_log_') || !name.endsWith('.txt')) {
            continue;
          }
          if (name == 'runtime_log_native.txt') continue;
          engineFiles.add(entity);
        }
      } catch (_) {}
      engineFiles.sort((a, b) => a.path.compareTo(b.path));
      for (final file in engineFiles) {
        await addSection('Dart 运行日志（${_engineLabel(file)}）', file);
      }

      if (!hasDartOld && !hasDartCurrent && engineFiles.isEmpty) {
        sink.writeln();
        sink.writeln('========== Dart 运行日志（内存缓冲，文件通道不可用） ==========');
        for (final line in _logs) {
          sink.writeln(line);
        }
      }

      await addSection(
        '原生运行日志（上一代 .old）',
        File('${dir.path}/runtime_log_native.txt.old'),
      );
      await addSection('原生运行日志', File('${dir.path}/runtime_log_native.txt'));

      await addSection(
        '调试模式 logcat 全量日志（上一代 .old）',
        File('${dir.path}/debug_logcat.txt.old'),
      );
      await addSection(
        '调试模式 logcat 全量日志',
        File('${dir.path}/debug_logcat.txt'),
      );
    } finally {
      try {
        await sink.flush();
      } catch (_) {}
      try {
        await sink.close();
      } catch (_) {}
    }
    return merged;
  }

  @visibleForTesting
  static Future<File> debugBuildMergedExport() => _writeMergedExport();

  @visibleForTesting
  static int get memoryCount => _logs.length;

  @visibleForTesting
  static Future<void> debugSettle() async {
    while (_opening || _compacting) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    final sink = _sink;
    if (sink != null) await sink.flush();
  }

  @visibleForTesting
  static Future<void> resetForTest() async {
    _generation++;
    final sink = _sink;
    _sink = null;
    if (sink != null) {
      try {
        await sink.flush();
        await sink.close();
      } catch (_) {}
    }
    _file = null;
    _engine = 'main';
    _lineCount = 0;
    _pending.clear();
    _logs.clear();
    _opening = false;
    _compacting = false;
    _exporting = false;
    keepLines = 1000;
    compactThreshold = 2000;
  }
}
