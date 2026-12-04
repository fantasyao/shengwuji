library;

import 'dart:async';
import 'dart:isolate';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

// ignore_for_file: avoid_print

abstract class _WorkerRequest {
  const _WorkerRequest(this.id);

  final int id;
}

class _ReqInit extends _WorkerRequest {
  const _ReqInit(super.id, this.modelPath, this.tokensPath, this.dataDirPath);

  final String modelPath;
  final String tokensPath;

  final String dataDirPath;
}

class _ReqGenerate extends _WorkerRequest {
  const _ReqGenerate(super.id, this.text, this.wavPath);

  final String text;

  final String wavPath;
}

class _ReqDispose extends _WorkerRequest {
  const _ReqDispose(super.id);
}

abstract class _WorkerEvent {
  const _WorkerEvent(this.id);

  final int id;
}

class _EvReady extends _WorkerEvent {
  const _EvReady(super.id, this.ok, [this.error]);

  final bool ok;

  final String? error;
}

class _EvGenerated extends _WorkerEvent {
  const _EvGenerated(super.id, {required this.ok, this.empty = false});

  final bool ok;
  final bool empty;
}

class _EvError extends _WorkerEvent {
  const _EvError(super.id, this.error);

  final String error;
}

void _ttsWorkerEntry(SendPort mainSendPort) {
  final port = ReceivePort();
  mainSendPort.send(port.sendPort);

  sherpa_onnx.initBindings();

  final core = _TtsWorkerCore(mainSendPort);

  port.listen((message) {
    int? id;
    if (message is _WorkerRequest) id = message.id;
    try {
      core.handle(message);
    } catch (e, st) {
      print('🧵 [TtsService] ❌ worker 处理消息异常: $e\n$st');
      mainSendPort.send(_EvError(id ?? -1, e.toString()));
    }
  });
}

class _TtsWorkerCore {
  _TtsWorkerCore(this._main);

  final SendPort _main;

  sherpa_onnx.OfflineTts? _tts;

  String? _loadedSignature;

  void handle(Object? message) {
    if (message is _ReqInit) {
      _handleInit(message);
    } else if (message is _ReqGenerate) {
      if (_tts == null) {
        _main.send(_EvError(message.id, 'worker not ready'));
        return;
      }
      _handleGenerate(message);
    } else if (message is _ReqDispose) {
      _tts?.free();
      _tts = null;
      _loadedSignature = null;
      Isolate.exit(_main, _EvGenerated(message.id, ok: true));
    }
  }

  void _handleInit(_ReqInit msg) {
    final signature = '${msg.modelPath}|${msg.tokensPath}|${msg.dataDirPath}';
    if (_tts != null && _loadedSignature == signature) {
      _main.send(_EvReady(msg.id, true));
      return;
    }

    final sw = Stopwatch()..start();
    try {
      final vitsConfig = sherpa_onnx.OfflineTtsVitsModelConfig(
        model: msg.modelPath,
        lexicon: '',
        tokens: msg.tokensPath,
        dataDir: msg.dataDirPath,
      );
      final modelConfig = sherpa_onnx.OfflineTtsModelConfig(
        vits: vitsConfig,
        numThreads: 2,
        debug: false,
        provider: 'cpu',
      );
      final config = sherpa_onnx.OfflineTtsConfig(
        model: modelConfig,
        ruleFsts: '',
        maxNumSenetences: 2,
      );

      final old = _tts;
      final next = sherpa_onnx.OfflineTts(config);
      _tts = next;
      _loadedSignature = signature;
      old?.free();

      sw.stop();
      print(
        '🧵 [TtsService] worker 模型加载完成: ${sw.elapsedMilliseconds}ms, model=${msg.modelPath}',
      );
      _main.send(_EvReady(msg.id, true));
    } catch (e, st) {
      sw.stop();
      print(
        '🧵 [TtsService] ❌ worker 模型加载失败(${sw.elapsedMilliseconds}ms): $e\n$st',
      );
      _main.send(_EvReady(msg.id, false, e.toString()));
    }
  }

  void _handleGenerate(_ReqGenerate msg) {
    final audio = _tts!.generate(text: msg.text, sid: 0, speed: 1.0);
    if (audio.samples.isEmpty) {
      _main.send(_EvGenerated(msg.id, ok: false, empty: true));
      return;
    }
    final ok = sherpa_onnx.writeWave(
      filename: msg.wavPath,
      samples: audio.samples,
      sampleRate: audio.sampleRate,
    );
    if (!ok) {
      throw Exception('writeWave 返回 false: ${msg.wavPath}');
    }
    _main.send(_EvGenerated(msg.id, ok: true));
  }
}

class TtsService {
  TtsService() {
    _errorPort.listen(_onWorkerDied);
    _exitPort.listen((_) => _onWorkerDied(null));
  }

  Isolate? _isolate;
  SendPort? _workerPort;

  final _pending = <int, Completer<dynamic>>{};
  final _errorPort = ReceivePort();
  final _exitPort = ReceivePort();
  ReceivePort? _mainPort;

  Completer<void>? _spawnCompleter;
  bool _spawning = false;

  int _nextId = 0;
  bool _ready = false;

  String? _lastModelPath;
  String? _lastTokensPath;
  String? _lastDataDirPath;

  static const _crashWindow = Duration(seconds: 60);
  static const _maxCrashesInWindow = 3;
  int _crashesInWindow = 0;
  DateTime? _windowStart;

  bool _shuttingDown = false;

  bool _deathHandled = false;

  bool get isReady => _ready;

  Future<bool> initialize({
    required String modelPath,
    required String tokensPath,
    required String dataDirPath,
  }) async {
    _lastModelPath = modelPath;
    _lastTokensPath = tokensPath;
    _lastDataDirPath = dataDirPath;

    if (_shuttingDown) {
      print('🧵 [TtsService] initialize 拒绝：服务已 dispose');
      return false;
    }
    if (_ready && _workerPort != null) {
      return true;
    }

    final spawned = await _ensureSpawned();
    if (!spawned) return false;

    try {
      final ev = await _request<_EvReady>(
        _ReqInit(_nextId++, modelPath, tokensPath, dataDirPath),
        const Duration(seconds: 60),
      );
      _ready = ev.ok;
      if (!ev.ok) {
        print('🧵 [TtsService] ❌ 模型加载失败: ${ev.error}');
      }
      return ev.ok;
    } catch (e) {
      _ready = false;
      print('🧵 [TtsService] ❌ initialize 异常: $e');
      return false;
    }
  }

  Future<bool> generateToWav(String text, String wavPath) async {
    if (!_ready || _workerPort == null) {
      throw StateError('tts worker not ready');
    }
    final ev = await _request<_EvGenerated>(
      _ReqGenerate(_nextId++, text, wavPath),
      const Duration(seconds: 60),
    );
    if (ev.empty) return false;
    return ev.ok;
  }

  Future<void> dispose() async {
    if (_shuttingDown) return;
    _shuttingDown = true;
    print('🧵 [TtsService] dispose：通知 worker 退出');

    try {
      _workerPort?.send(_ReqDispose(_nextId++));
    } catch (e) {
      print('🧵 [TtsService] ⚠️ dispose 发送失败(忽略): $e');
    }

    await Future<void>.delayed(const Duration(milliseconds: 500));
    _isolate?.kill(priority: Isolate.immediate);

    _failAllPending(StateError('tts worker disposed'));
    _cleanupAfterDeath();
  }

  Future<T> _request<T extends _WorkerEvent>(
    _WorkerRequest req,
    Duration timeout,
  ) {
    final completer = Completer<dynamic>();
    completer.future.ignore();
    _pending[req.id] = completer;
    _workerPort!.send(req);
    return completer.future
        .timeout(
          timeout,
          onTimeout: () {
            _pending.remove(req.id);
            throw TimeoutException(
              '请求超时(id=${req.id}, ${req.runtimeType})',
              timeout,
            );
          },
        )
        .then((msg) => msg as T);
  }

  Future<bool> _ensureSpawned() async {
    if (_workerPort != null) return true;
    if (_spawning && _spawnCompleter != null) {
      try {
        await _spawnCompleter!.future;
      } catch (_) {}
      return _workerPort != null;
    }
    return _spawn();
  }

  Future<bool> _spawn() {
    final inflight = _spawnCompleter;
    if (inflight != null) {
      return inflight.future.then((_) => true).catchError((Object _) => false);
    }

    final completer = Completer<void>();
    _spawnCompleter = completer;
    _spawning = true;

    final mainPort = ReceivePort();
    _mainPort = mainPort;
    mainPort.listen(_onWorkerMessage);

    final handshakeTimer = Timer(const Duration(seconds: 15), () {
      if (!completer.isCompleted) {
        completer.completeError(TimeoutException('worker 握手超时(15s)'));
      }
    });

    print('🧵 [TtsService] 正在 spawn worker isolate...');
    unawaited(
      Isolate.spawn(
            _ttsWorkerEntry,
            mainPort.sendPort,
            onError: _errorPort.sendPort,
            onExit: _exitPort.sendPort,
            debugName: 'ttsWorker',
          )
          .then((isolate) {
            _isolate = isolate;
            print('🧵 [TtsService] isolate 已 spawn，等待 Dart 握手...');
          })
          .catchError((Object e, StackTrace st) {
            completer.completeError(e, st);
          }),
    );

    return completer.future
        .then((_) => true)
        .catchError((Object e) {
          print('🧵 [TtsService] ❌ spawn/握手失败: $e');
          return false;
        })
        .whenComplete(() {
          handshakeTimer.cancel();
          if (identical(_spawnCompleter, completer)) {
            _spawnCompleter = null;
            _spawning = false;
          }
        });
  }

  void _onWorkerMessage(Object? msg) {
    if (msg is SendPort) {
      _workerPort = msg;
      _deathHandled = false;
      final c = _spawnCompleter;
      if (c != null && !c.isCompleted) c.complete();
      print('🧵 [TtsService] ✅ worker 握手完成，SendPort 已就绪');
      return;
    }
    if (msg is _EvError) {
      final completer = _pending.remove(msg.id);
      if (completer == null) return;
      if (!completer.isCompleted) {
        completer.completeError(Exception('worker error: ${msg.error}'));
      }
      return;
    }
    if (msg is _WorkerEvent) {
      final completer = _pending.remove(msg.id);
      if (completer == null) return;
      if (!completer.isCompleted) completer.complete(msg);
      return;
    }
    print('🧵 [TtsService] ⚠️ 收到未知消息类型: ${msg.runtimeType}');
  }

  void _onWorkerDied(Object? error) {
    if (_shuttingDown) {
      if (_deathHandled) return;
      _deathHandled = true;
      _failAllPending(StateError('tts worker disposed'));
      _cleanupAfterDeath();
      print('🧵 [TtsService] worker 已退出（dispose 流程），端口已清理');
      return;
    }
    if (_deathHandled) return;
    _deathHandled = true;

    print('🧵 [TtsService] ❌ worker 异常死亡: $error');

    _failAllPending(StateError('tts worker died'));
    _ready = false;
    _workerPort = null;
    _isolate = null;

    final now = DateTime.now();
    if (_windowStart == null || now.difference(_windowStart!) > _crashWindow) {
      _windowStart = now;
      _crashesInWindow = 1;
    } else {
      _crashesInWindow++;
    }
    if (_crashesInWindow >= _maxCrashesInWindow) {
      print(
        '🧵 [TtsService] ❌ 60s 内已死亡 $_crashesInWindow 次，放弃自动重启（等待下一次显式 initialize）',
      );
      return;
    }

    final modelPath = _lastModelPath;
    final tokensPath = _lastTokensPath;
    final dataDirPath = _lastDataDirPath;
    if (modelPath == null || tokensPath == null || dataDirPath == null) {
      print('🧵 [TtsService] ⚠️ 无历史模型路径，跳过自动重启');
      return;
    }

    print('🧵 [TtsService] 🔁 自动重启 worker（窗口内第 $_crashesInWindow 次）并恢复模型...');
    unawaited(() async {
      try {
        final ok = await initialize(
          modelPath: modelPath,
          tokensPath: tokensPath,
          dataDirPath: dataDirPath,
        );
        print(
          ok
              ? '🧵 [TtsService] ✅ 自动重启成功，模型已恢复'
              : '🧵 [TtsService] ❌ 自动重启后模型加载失败',
        );
      } catch (e) {
        print('🧵 [TtsService] ❌ 自动重启异常: $e');
      }
    }());
  }

  void _failAllPending(Object error) {
    if (_pending.isEmpty) return;
    for (final completer in _pending.values) {
      if (!completer.isCompleted) completer.completeError(error);
    }
    _pending.clear();
  }

  void _cleanupAfterDeath() {
    _mainPort?.close();
    _mainPort = null;
    _errorPort.close();
    _exitPort.close();
    _workerPort = null;
    _isolate = null;
    _ready = false;
  }
}
