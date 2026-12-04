import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class WebDavRequestCounter extends ChangeNotifier {
  WebDavRequestCounter({
    required this.engine,
    this.limit = freeLimit,
    this.directory,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static const int freeLimit = 600;
  static const int paidLimit = 1500;
  static const Duration windowLength = Duration(minutes: 30);
  static const int _windowMinutes = 30;
  static const String _filePrefix = 'webdav_requests_';

  static const int _compactThreshold = 2000;

  final String engine;

  final int limit;

  final Directory? directory;

  final DateTime Function() _clock;

  final Map<int, int> _buckets = <int, int>{};

  final Map<int, int> _otherBuckets = <int, int>{};

  Future<void> _appendChain = Future<void>.value();
  Timer? _expiryTimer;
  bool _disposed = false;

  int _lineCount = 0;

  static WebDavRequestCounter? _instance;
  static Future<WebDavRequestCounter>? _initializing;

  static WebDavRequestCounter? get instanceOrNull => _instance;

  static Future<WebDavRequestCounter> initialize({required String engine}) {
    final existing = _instance;
    if (existing != null) return Future<WebDavRequestCounter>.value(existing);
    return _initializing ??= _doInitialize(engine);
  }

  static Future<WebDavRequestCounter> _doInitialize(String engine) async {
    Directory? directory;
    try {
      directory = await getApplicationSupportDirectory();
    } catch (error) {
      debugPrint('获取 WebDAV 计数目录失败，本次只在内存计数：$error');
    }
    final counter = WebDavRequestCounter(engine: engine, directory: directory);
    _instance = counter;
    await counter.load();
    return counter;
  }

  File get _ownFile => File(p.join(directory!.path, '$_filePrefix$engine.log'));

  File get _otherFile {
    final other = engine == 'overlay' ? 'main' : 'overlay';
    return File(p.join(directory!.path, '$_filePrefix$other.log'));
  }

  int get ownRecentCount {
    _prune();
    return _total(_buckets);
  }

  int get otherRecentCount {
    _prune();
    return _total(_otherBuckets);
  }

  int get recentCount => ownRecentCount + otherRecentCount;

  int get remaining => math.max(0, limit - recentCount);

  Duration? get untilNextExpiry {
    _prune();
    final oldest = <int>[..._buckets.keys, ..._otherBuckets.keys];
    if (oldest.isEmpty) return null;
    final expireAt = _minuteStart(oldest.reduce(math.min)).add(windowLength);
    final left = expireAt.difference(_clock());
    return left.isNegative ? Duration.zero : left;
  }

  Future<void> load() async {
    if (_disposed || directory == null) return;
    final loaded = <int, int>{};
    final recent = <int>[];
    var lineCount = 0;
    final current = _minuteOf(_clock());
    final cutoff = current - (_windowMinutes - 1);
    try {
      final file = _ownFile;
      if (await file.exists()) {
        for (final line in await file.readAsLines()) {
          lineCount++;
          final ms = int.tryParse(line.trim());
          if (ms == null) continue;
          final minute = ms ~/ 60000;
          if (minute < cutoff || minute > current) continue;
          loaded[minute] = (loaded[minute] ?? 0) + 1;
          recent.add(ms);
        }
      }
    } catch (error) {
      debugPrint('读取 WebDAV 请求计数失败，按空窗口处理：$error');
      loaded.clear();
      recent.clear();
    }
    if (_disposed) return;
    for (final entry in loaded.entries) {
      _buckets[entry.key] = (_buckets[entry.key] ?? 0) + entry.value;
    }
    _prune();
    _lineCount = lineCount;
    if (lineCount > _compactThreshold) {
      await _compact(recent);
      _lineCount = recent.length;
    }
    _scheduleExpiry();
    _notify();
  }

  void record() {
    if (_disposed) return;
    final now = _clock();
    _prune(now);
    final minute = _minuteOf(now);
    _buckets[minute] = (_buckets[minute] ?? 0) + 1;
    _lineCount++;
    _appendTimestamp(now.millisecondsSinceEpoch);
    _maybeCompact();
    _scheduleExpiry();
    _notify();
  }

  Future<void> refreshOtherEngine() async {
    if (_disposed || directory == null) return;
    final loaded = <int, int>{};
    try {
      final file = _otherFile;
      if (await file.exists()) {
        for (final line in await file.readAsLines()) {
          final ms = int.tryParse(line.trim());
          if (ms == null) continue;
          final minute = _minuteOf(DateTime.fromMillisecondsSinceEpoch(ms));
          loaded[minute] = (loaded[minute] ?? 0) + 1;
        }
      }
    } catch (error) {
      debugPrint('读取悬浮窗 WebDAV 请求计数失败，按空窗口处理：$error');
      loaded.clear();
    }
    if (_disposed) return;
    _otherBuckets
      ..clear()
      ..addAll(loaded);
    _prune();
    _scheduleExpiry();
    _notify();
  }

  Future<void> flush() => _appendChain;

  void _appendTimestamp(int millisecondsSinceEpoch) {
    if (directory == null) return;
    final file = _ownFile;
    _appendChain = _appendChain.then((_) async {
      try {
        await file.parent.create(recursive: true);
        await file.writeAsString(
          '$millisecondsSinceEpoch\n',
          mode: FileMode.append,
          flush: false,
        );
      } catch (error) {
        debugPrint('保存 WebDAV 请求计数失败：$error');
      }
    });
  }

  void _maybeCompact() {
    if (directory == null || _lineCount <= _compactThreshold) return;
    final snapshot = _windowTimestamps();
    _lineCount = snapshot.length;
    _appendChain = _appendChain.then((_) => _compact(snapshot));
  }

  List<int> _windowTimestamps() {
    _prune();
    final out = <int>[];
    for (final entry in _buckets.entries) {
      final start = _minuteStart(entry.key).millisecondsSinceEpoch;
      out.addAll(List.filled(entry.value, start));
    }
    return out;
  }

  Future<void> _compact(List<int> timestamps) async {
    final file = _ownFile;
    try {
      await file.parent.create(recursive: true);
      final text = timestamps.map((ms) => '$ms\n').join();
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(text, flush: true);
      try {
        await tmp.rename(file.path);
      } on FileSystemException {
        await file.writeAsString(text, flush: true);
        if (await tmp.exists()) await tmp.delete();
      }
    } catch (error) {
      debugPrint('压缩 WebDAV 请求计数日志失败：$error');
    }
  }

  void _prune([DateTime? now]) {
    if (_buckets.isEmpty && _otherBuckets.isEmpty) return;
    final current = _minuteOf(now ?? _clock());
    final cutoff = current - (_windowMinutes - 1);
    bool stale(int minute) => minute < cutoff || minute > current;
    _buckets.removeWhere((minute, _) => stale(minute));
    _otherBuckets.removeWhere((minute, _) => stale(minute));
  }

  void _scheduleExpiry() {
    _expiryTimer?.cancel();
    _expiryTimer = null;
    if (_disposed) return;
    final now = _clock();
    _prune(now);
    final minutes = <int>[..._buckets.keys, ..._otherBuckets.keys];
    if (minutes.isEmpty) return;
    final expireAt = _minuteStart(minutes.reduce(math.min)).add(windowLength);
    var delay = expireAt.difference(now);
    if (delay < const Duration(milliseconds: 100)) {
      delay = const Duration(milliseconds: 100);
    }
    _expiryTimer = Timer(delay + const Duration(milliseconds: 20), () {
      _expiryTimer = null;
      _prune();
      _notify();
      _scheduleExpiry();
    });
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _expiryTimer?.cancel();
    _expiryTimer = null;
    super.dispose();
  }

  static int _total(Map<int, int> buckets) {
    var total = 0;
    for (final count in buckets.values) {
      total += count;
    }
    return total;
  }

  static int _minuteOf(DateTime time) => time.millisecondsSinceEpoch ~/ 60000;

  static DateTime _minuteStart(int minute) =>
      DateTime.fromMillisecondsSinceEpoch(minute * 60000);
}
