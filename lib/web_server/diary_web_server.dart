import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../app_logger.dart';
import '../db_helper.dart';
import '../utils/diary_sync_bridge.dart';
import '../utils/diary_tag.dart';
import '../utils/note_lock_settings.dart';
import '../utils/note_unlock_session.dart' show kLockedMaskText;
import 'diary_web_page.dart';

const int kDiaryServerPort = 9527;

const String kDiaryServerIdentity = 'shengwuji-diary-web';

abstract class DiaryNoteRepository {
  Future<List<Map<String, dynamic>>> getAllNotes();

  Future<Map<String, dynamic>?> getNoteById(int id);

  Future<int> updateContent(int id, String content);

  Future<int> deleteById(int id);

  Future<String> changeSignature();
}

class DbDiaryNoteRepository implements DiaryNoteRepository {
  DbDiaryNoteRepository(this._dbHelper);

  final DbHelper _dbHelper;

  @override
  Future<List<Map<String, dynamic>>> getAllNotes() => _dbHelper.getDiaries();

  @override
  Future<Map<String, dynamic>?> getNoteById(int id) =>
      _dbHelper.getDiaryById(id);

  @override
  Future<int> updateContent(int id, String content) =>
      _dbHelper.updateDiary(id, content);

  @override
  Future<int> deleteById(int id) => _dbHelper.deleteDiary(id);

  @override
  Future<String> changeSignature() async {
    final dbClient = await _dbHelper.db;
    final rows = await dbClient.rawQuery(
      'SELECT COUNT(*) AS c, COALESCE(MAX(id), 0) AS m, '
      'COALESCE(SUM(LENGTH(content)), 0) AS s, '
      'COALESCE(SUM(is_archived), 0) AS a, '
      'COALESCE(SUM(sort_order * id), 0) AS o FROM diary',
    );
    final r = rows.first;
    return 'c=${r['c']},m=${r['m']},s=${r['s']},a=${r['a']},o=${r['o']}';
  }
}

enum DiaryServerStartStatus {
  started,

  portBusyByOther,

  ownInstanceStuck,

  failed,
}

class DiaryServerStartResult {
  const DiaryServerStartResult(this.status, {this.errorDetail});

  final DiaryServerStartStatus status;
  final String? errorDetail;

  bool get isSuccess => status == DiaryServerStartStatus.started;

  String get userMessage {
    switch (status) {
      case DiaryServerStartStatus.started:
        return '服务已启动';
      case DiaryServerStartStatus.portBusyByOther:
        return '端口 $kDiaryServerPort 被其他应用占用，无法启动电脑访问服务';
      case DiaryServerStartStatus.ownInstanceStuck:
        return '端口 $kDiaryServerPort 被旧服务实例占用且暂时无法释放，请稍后重试';
      case DiaryServerStartStatus.failed:
        return '启动失败${errorDetail == null ? '' : '：$errorDetail'}';
    }
  }
}

Map<String, Object?> diaryNoteToJson(
  Map<String, dynamic> row, {
  bool lockEnabled = true,
}) {
  final audioPath = row['audio_path'] as String?;
  final hasAudio = audioPath != null && audioPath.isNotEmpty;
  final archived = row['is_archived'];
  final locked = lockEnabled && row['is_locked'] == 1;
  return {
    'id': row['id'],
    'content': locked ? kLockedMaskText : ((row['content'] as String?) ?? ''),
    'createdAt': row['created_at'],
    'duration': row['duration'],
    'isArchived': archived == 1 || archived == true,
    'isLocked': locked,
    'tag': row['tag'],
    'hasAudio': hasAudio,
    'audioUrl': hasAudio && !locked ? '/audio/${row['id']}' : null,
  };
}

Map<String, Object?> tagStyleToWebJson(DiaryTagStyle style) {
  final argb = style.color.toARGB32();
  final r = (argb >> 16) & 0xFF;
  final g = (argb >> 8) & 0xFF;
  final b = argb & 0xFF;
  int tint(int c) => (c * 0.14 + 255 * 0.86).round().clamp(0, 255);
  String hex(int c) => c.toRadixString(16).padLeft(2, '0');
  return {
    'tag': style.tag,
    'codePoint': style.icon.codePoint,
    'fontFamily': style.icon.fontFamily ?? 'MaterialIcons',
    'bg': '#${hex(tint(r))}${hex(tint(g))}${hex(tint(b))}',
    'fg': '#${hex(r)}${hex(g)}${hex(b)}',
  };
}

({int start, int end})? parseRangeHeader(String? header, int totalSize) {
  if (header == null || totalSize <= 0) return null;
  final m = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header.trim());
  if (m == null) return null;
  final startStr = m.group(1)!;
  final endStr = m.group(2)!;
  if (startStr.isEmpty && endStr.isEmpty) return null;
  if (startStr.isEmpty) {
    final n = int.tryParse(endStr);
    if (n == null || n <= 0) return null;
    final start = totalSize - n < 0 ? 0 : totalSize - n;
    return (start: start, end: totalSize - 1);
  }
  final start = int.tryParse(startStr);
  if (start == null || start >= totalSize) return null;
  final end = endStr.isEmpty ? totalSize - 1 : (int.tryParse(endStr) ?? 0);
  if (end < start) return null;
  return (start: start, end: end >= totalSize ? totalSize - 1 : end);
}

String audioMimeFor(String path) {
  final ext = p.extension(path).toLowerCase();
  switch (ext) {
    case '.wav':
      return 'audio/wav';
    case '.mp3':
      return 'audio/mpeg';
    case '.m4a':
      return 'audio/mp4';
    case '.aac':
      return 'audio/aac';
    case '.ogg':
      return 'audio/ogg';
    default:
      return 'application/octet-stream';
  }
}

class DiaryWebServer {
  DiaryWebServer({DiaryNoteRepository? repository})
    : _injectedRepository = repository;

  static final DiaryWebServer instance = DiaryWebServer();

  final DiaryNoteRepository? _injectedRepository;

  HttpServer? _server;
  Timer? _pollTimer;
  Timer? _heartbeatTimer;
  bool _polling = false;
  String _lastSignature = '';

  final Set<HttpResponse> _sseClients = {};

  final ValueNotifier<int> remoteMutationTick = ValueNotifier<int>(0);

  Directory? _audioDirOverride;

  DiaryNoteRepository? _repo;

  bool get isRunning => _server != null;

  int get boundPort => _server?.port ?? kDiaryServerPort;

  Future<DiaryServerStartResult> start({
    int port = kDiaryServerPort,
    InternetAddress? address,
    DiaryNoteRepository? repository,
    Directory? audioDir,
    Duration changePollInterval = const Duration(seconds: 1),
    Duration identityProbeTimeout = const Duration(milliseconds: 800),
  }) async {
    final bindAddress = address ?? InternetAddress.anyIPv4;
    log(
      '💻 [WebServer] start()：port=$port, '
      'address=${bindAddress.address}, '
      'poll=${changePollInterval.inMilliseconds}ms',
    );
    if (isRunning) {
      log('💻 [WebServer] 服务已在运行，先停止旧实例再重启');
      await stop();
    }

    _repo =
        repository ?? _injectedRepository ?? DbDiaryNoteRepository(DbHelper());
    _audioDirOverride = audioDir;

    final wasOurs = await _shutdownOwnStaleInstance(port, identityProbeTimeout);
    log('💻 [WebServer] 端口探测完成：wasOurs=$wasOurs，开始绑定');

    HttpServer server;
    try {
      server = await HttpServer.bind(bindAddress, port);
    } on SocketException catch (e) {
      log('💻 [WebServer] 绑定端口 $port 失败: $e（此前探测到自家服务=$wasOurs）');
      _repo = null;
      if (wasOurs) {
        return DiaryServerStartResult(
          DiaryServerStartStatus.ownInstanceStuck,
          errorDetail: e.message,
        );
      }
      return DiaryServerStartResult(
        DiaryServerStartStatus.portBusyByOther,
        errorDetail: e.message,
      );
    } catch (e, st) {
      log('💻 [WebServer] 启动失败: $e\n$st');
      _repo = null;
      return DiaryServerStartResult(
        DiaryServerStartStatus.failed,
        errorDetail: e.toString(),
      );
    }

    _server = server;
    log('💻 [WebServer] 服务已启动: http://${bindAddress.address}:$port');

    server.listen(
      (req) => unawaited(_handleRequest(req)),
      onError: (Object e) => log('💻 [WebServer] 监听错误: $e'),
      cancelOnError: false,
    );

    try {
      _lastSignature = await _repo!.changeSignature();
    } catch (e) {
      _lastSignature = '';
      log('💻 [WebServer] 初始签名获取失败（首轮轮询会重试）: $e');
    }
    _pollTimer = Timer.periodic(changePollInterval, (_) => _pollOnce());

    _heartbeatTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      _writeToAllSseClients(': ping\n\n');
    });

    return const DiaryServerStartResult(DiaryServerStartStatus.started);
  }

  Future<void> stop() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _sseClients.clear();
    final server = _server;
    _server = null;
    _repo = null;
    if (server != null) {
      await server.close(force: true);
      log('💻 [WebServer] 服务已停止');
    }
  }

  Future<bool> _shutdownOwnStaleInstance(int port, Duration timeout) async {
    final probeHit = await _probeIdentity(port, timeout);
    if (!probeHit) {
      log('💻 [WebServer] 端口 $port 探测：无自家服务实例');
      return false;
    }
    log('💻 [WebServer] 端口 $port 被自家服务实例占用，发送关停指令');
    try {
      final client = HttpClient()..connectionTimeout = timeout;
      final request = await client
          .postUrl(Uri.parse('http://127.0.0.1:$port/__shutdown'))
          .timeout(timeout);
      await request.close().timeout(timeout);
      client.close(force: true);
    } catch (e) {
      log('💻 [WebServer] 关停指令发送失败（继续尝试绑定）: $e');
    }
    for (var i = 0; i < 12; i++) {
      if (!await _probeIdentity(port, const Duration(milliseconds: 200))) {
        log('💻 [WebServer] 旧实例已退出，端口 $port 已释放');
        return true;
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    log('💻 [WebServer] 旧实例关停指令已发但端口仍未释放，尝试直接绑定');
    return true;
  }

  Future<bool> _probeIdentity(int port, Duration timeout) async {
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = timeout;
      final request = await client
          .getUrl(Uri.parse('http://127.0.0.1:$port/__identity'))
          .timeout(timeout);
      final response = await request.close().timeout(timeout);
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);
      return body.contains(kDiaryServerIdentity);
    } catch (_) {
      return false;
    } finally {
      client?.close(force: true);
    }
  }

  Future<void> _handleRequest(HttpRequest req) async {
    final method = req.method;
    final path = req.uri.path;
    log(
      '💻 [WebServer] → $method $path '
      '(from ${req.connectionInfo?.remoteAddress.address ?? '?'})',
    );
    try {
      if (method == 'GET' && path == '/__identity') {
        return await _replyJson(req, {'service': kDiaryServerIdentity});
      }
      if (method == 'POST' && path == '/__shutdown') {
        return await _handleShutdown(req);
      }

      if (method == 'GET' && path == '/') {
        return await _replyHtml(req);
      }
      if (method == 'GET' && path == '/tag-icons.otf') {
        return await _replyTagIconFont(req);
      }

      if (method == 'GET' && path == '/api/notes') {
        return await _replyNotes(req);
      }
      if (method == 'GET' && path == '/api/events') {
        return await _openSse(req);
      }
      if (path.startsWith('/api/notes/')) {
        final id = int.tryParse(path.substring('/api/notes/'.length));
        if (id == null) {
          return await _replyJson(req, {'error': 'bad id'}, status: 400);
        }
        if (method == 'PUT') return await _handleUpdateNote(req, id);
        if (method == 'DELETE') return await _handleDeleteNote(req, id);
      }
      if (method == 'GET' && path.startsWith('/audio/')) {
        final id = int.tryParse(path.substring('/audio/'.length));
        if (id == null) {
          return await _replyJson(req, {'error': 'bad id'}, status: 400);
        }
        return await _replyAudio(req, id);
      }

      await _replyJson(req, {'error': 'not found'}, status: 404);
    } catch (e, st) {
      log('💻 [WebServer] 处理请求异常: $method $path: $e\n$st');
      try {
        await _replyJson(req, {'error': 'internal error'}, status: 500);
      } catch (_) {}
    }
  }

  Future<void> _handleShutdown(HttpRequest req) async {
    final remote = req.connectionInfo?.remoteAddress;
    if (remote == null || !remote.isLoopback) {
      await _replyJson(req, {'error': 'loopback only'}, status: 403);
      return;
    }
    await _replyJson(req, {'ok': true, 'bye': true});
    Future<void>.delayed(const Duration(milliseconds: 50), () {
      unawaited(stop());
    });
  }

  Future<void> _replyHtml(HttpRequest req) async {
    req.response.headers.set('Content-Type', 'text/html; charset=utf-8');
    req.response.headers.set('Cache-Control', 'no-store');
    req.response.write(diaryWebPageHtml);
    await req.response.close();
  }

  Future<void> _replyTagIconFont(HttpRequest req) async {
    try {
      final data = await rootBundle.load('fonts/MaterialIcons-Regular.otf');
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      req.response.headers.set('Content-Type', 'font/otf');
      req.response.headers.set('Cache-Control', 'public, max-age=86400');
      req.response.add(bytes);
      await req.response.close();
    } catch (e) {
      log('💻 [WebServer] MaterialIcons 字体不可用: $e');
      await _replyJson(req, {'error': 'font unavailable'}, status: 404);
    }
  }

  Future<void> _replyJson(
    HttpRequest req,
    Object? data, {
    int status = 200,
  }) async {
    req.response.statusCode = status;
    req.response.headers.contentType = ContentType(
      'application',
      'json',
      charset: 'utf-8',
    );
    req.response.write(jsonEncode(data));
    await req.response.close();
  }

  Future<void> _replyNotes(HttpRequest req) async {
    final lockEnabled = await NoteLockSettings.isEnabled();
    final rows = await _repo!.getAllNotes();
    await _replyJson(req, {
      'notes': [
        for (final r in rows) diaryNoteToJson(r, lockEnabled: lockEnabled),
      ],
      'tagConfig': [
        for (final style in DiaryTagStyles.config.styles)
          tagStyleToWebJson(style),
      ],
    });
  }

  Future<void> _handleUpdateNote(HttpRequest req, int id) async {
    final row = await _repo!.getNoteById(id);
    if (row == null) {
      return await _replyJson(req, {'error': 'not found'}, status: 404);
    }
    if (row['is_locked'] == 1 && await NoteLockSettings.isEnabled()) {
      return await _replyJson(req, {
        'error': 'note is locked, unlock it on the phone first',
      }, status: 403);
    }
    final raw = await utf8.decoder.bind(req).join();
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return await _replyJson(req, {'error': 'bad json'}, status: 400);
    }
    if (decoded is! Map<String, dynamic> || decoded['content'] is! String) {
      return await _replyJson(req, {
        'error': 'content (string) required',
      }, status: 400);
    }
    final content = decoded['content'] as String;
    final count = await _repo!.updateContent(id, content);
    if (count == 0) {
      return await _replyJson(req, {'error': 'not found'}, status: 404);
    }
    log('💻 [WebServer] 电脑端编辑日记 id=$id（${content.length} 字）');
    await _afterMutation();
    await _replyJson(req, {'ok': true});
  }

  Future<void> _handleDeleteNote(HttpRequest req, int id) async {
    final row = await _repo!.getNoteById(id);
    if (row == null) {
      return await _replyJson(req, {'error': 'not found'}, status: 404);
    }
    if (row['is_locked'] == 1 && await NoteLockSettings.isEnabled()) {
      return await _replyJson(req, {
        'error': 'note is locked, unlock it on the phone first',
      }, status: 403);
    }
    await _repo!.deleteById(id);
    await _deleteAudioFileSafely(row['audio_path'] as String?);
    await _deleteImageFileSafely(row['image_path'] as String?);
    log('💻 [WebServer] 电脑端删除日记 id=$id');
    await _afterMutation();
    await _replyJson(req, {'ok': true});
  }

  Future<void> _replyAudio(HttpRequest req, int id) async {
    final row = await _repo!.getNoteById(id);
    final audioPath = row?['audio_path'] as String?;
    if (row?['is_locked'] == 1 && await NoteLockSettings.isEnabled()) {
      return await _replyJson(req, {'error': 'note is locked'}, status: 403);
    }
    if (audioPath == null || audioPath.isEmpty) {
      return await _replyJson(req, {'error': 'no audio'}, status: 404);
    }
    if (!await _isInsideAudioDir(audioPath)) {
      log('💻 [WebServer] ⚠️ 拒绝目录外音频请求: id=$id, $audioPath');
      return await _replyJson(req, {'error': 'forbidden'}, status: 403);
    }
    final file = File(audioPath);
    if (!await file.exists()) {
      return await _replyJson(req, {'error': 'no audio'}, status: 404);
    }
    final size = await file.length();
    final mime = audioMimeFor(audioPath);
    final range = parseRangeHeader(
      req.headers.value(HttpHeaders.rangeHeader),
      size,
    );
    final res = req.response;
    res.headers.set('Accept-Ranges', 'bytes');
    res.headers.contentType = ContentType.parse(mime);
    if (range == null) {
      res.contentLength = size;
      await res.addStream(file.openRead());
    } else {
      res.statusCode = HttpStatus.partialContent;
      res.headers.set(
        'Content-Range',
        'bytes ${range.start}-${range.end}/$size',
      );
      res.contentLength = range.end - range.start + 1;
      await res.addStream(file.openRead(range.start, range.end + 1));
    }
    await res.close();
  }

  Future<void> _openSse(HttpRequest req) async {
    final res = req.response;
    res.statusCode = 200;
    res.headers.set('Content-Type', 'text/event-stream; charset=utf-8');
    res.headers.set('Cache-Control', 'no-cache');
    res.bufferOutput = false;
    res.write(': connected\n\n');
    await res.flush();
    _sseClients.add(res);
    unawaited(res.done.then((_) => _sseClients.remove(res)));
    log('💻 [WebServer] 浏览器已连接 SSE（当前 ${_sseClients.length} 个客户端）');
  }

  Future<void> _pollOnce() async {
    if (_polling || _server == null || _repo == null) return;
    _polling = true;
    try {
      final sig = await _repo!.changeSignature();
      if (sig != _lastSignature) {
        _lastSignature = sig;
        log('💻 [WebServer] 检测到手机端日记变化，推送浏览器刷新');
        await _broadcastChange();
      }
    } catch (e) {
      log('💻 [WebServer] 轮询签名失败（下轮重试）: $e');
    } finally {
      _polling = false;
    }
  }

  Future<void> _afterMutation() async {
    unawaited(DiarySyncBridge.bump());
    try {
      _lastSignature = await _repo!.changeSignature();
    } catch (_) {}
    await _broadcastChange();
    remoteMutationTick.value++;
  }

  Future<void> _broadcastChange() async {
    _writeToAllSseClients('data: changed\n\n');
  }

  void _writeToAllSseClients(String payload) {
    for (final res in List<HttpResponse>.of(_sseClients)) {
      try {
        res.write(payload);
        unawaited(
          res.flush().catchError((_) {
            _sseClients.remove(res);
          }),
        );
      } catch (_) {
        _sseClients.remove(res);
      }
    }
  }

  Future<Directory?> _resolveAudioDir() async {
    if (_audioDirOverride != null) return _audioDirOverride;
    try {
      final docs = await getApplicationDocumentsDirectory();
      return Directory(p.join(docs.path, 'diary_audio'));
    } catch (e) {
      log('💻 [WebServer] 解析录音目录失败: $e');
      return null;
    }
  }

  Future<bool> _isInsideAudioDir(String filePath) async {
    final dir = await _resolveAudioDir();
    if (dir == null) return false;
    return p.isWithin(p.canonicalize(dir.path), p.canonicalize(filePath));
  }

  Future<void> _deleteAudioFileSafely(String? audioPath) async {
    if (audioPath == null || audioPath.isEmpty) return;
    if (!await _isInsideAudioDir(audioPath)) return;
    try {
      final file = File(audioPath);
      if (await file.exists()) {
        await file.delete();
        log('💻 [WebServer] 已删除录音文件: $audioPath');
      }
    } catch (e) {
      log('💻 [WebServer] ⚠️ 删除录音文件失败（不影响数据删除）: $e');
    }
  }

  Future<Directory?> _resolveImageDir() async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      return Directory(p.join(docs.path, 'diary_images'));
    } catch (e) {
      log('💻 [WebServer] 解析截图附件目录失败: $e');
      return null;
    }
  }

  Future<bool> _isInsideImageDir(String filePath) async {
    final dir = await _resolveImageDir();
    if (dir == null) return false;
    return p.isWithin(p.canonicalize(dir.path), p.canonicalize(filePath));
  }

  Future<void> _deleteImageFileSafely(String? imagePath) async {
    if (imagePath == null || imagePath.isEmpty) return;
    if (!await _isInsideImageDir(imagePath)) return;
    try {
      final file = File(imagePath);
      if (await file.exists()) {
        await file.delete();
        log('💻 [WebServer] 已删除截图附件: $imagePath');
      }
    } catch (e) {
      log('💻 [WebServer] ⚠️ 删除截图附件失败（不影响数据删除）: $e');
    }
  }
}
