library;

import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

// ignore_for_file: avoid_print

abstract class _WorkerRequest {
  const _WorkerRequest(this.id);

  final int id;
}

class _ReqInit extends _WorkerRequest {
  const _ReqInit(super.id, this.modelDir);

  final String modelDir;
}

class _ReqTranscribe extends _WorkerRequest {
  const _ReqTranscribe(super.id, this.samples);

  final Float32List samples;
}

class _ReqWarmup extends _WorkerRequest {
  const _ReqWarmup(super.id);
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

class _EvResult extends _WorkerEvent {
  const _EvResult(super.id, this.text);

  final String text;
}

class _EvError extends _WorkerEvent {
  const _EvError(super.id, this.error);

  final String error;
}

void _recognitionWorkerEntry(SendPort mainSendPort) {
  final port = ReceivePort();
  mainSendPort.send(port.sendPort);

  sherpa_onnx.initBindings();

  final core = _WorkerCore(mainSendPort);

  port.listen((message) {
    int? id;
    if (message is _WorkerRequest) id = message.id;
    try {
      core.handle(message);
    } catch (e, st) {
      print('🧵 [RecognitionService] ❌ worker 处理消息异常: $e\n$st');
      mainSendPort.send(_EvError(id ?? -1, e.toString()));
    }
  });
}

class _WorkerCore {
  _WorkerCore(this._main);

  final SendPort _main;

  sherpa_onnx.OfflineRecognizer? _recognizer;

  String? _loadedModelDir;

  void handle(Object? message) {
    if (message is _ReqInit) {
      _handleInit(message);
    } else if (message is _ReqTranscribe) {
      if (_recognizer == null) {
        _main.send(_EvError(message.id, 'worker not ready'));
        return;
      }
      final text = _transcribe(message.samples);
      _main.send(_EvResult(message.id, text));
    } else if (message is _ReqWarmup) {
      _warmupInternal();
      _main.send(_EvResult(message.id, ''));
    } else if (message is _ReqDispose) {
      _recognizer?.free();
      _recognizer = null;
      _loadedModelDir = null;
      Isolate.exit(_main, _EvResult(message.id, ''));
    }
  }

  void _handleInit(_ReqInit msg) {
    if (_recognizer != null && _loadedModelDir == msg.modelDir) {
      _main.send(_EvReady(msg.id, true));
      return;
    }

    final modelPath = p.join(msg.modelDir, 'model.int8.onnx');
    final tokensPath = p.join(msg.modelDir, 'tokens.txt');

    final sw = Stopwatch()..start();
    try {
      final config = sherpa_onnx.OfflineRecognizerConfig(
        model: sherpa_onnx.OfflineModelConfig(
          senseVoice: sherpa_onnx.OfflineSenseVoiceModelConfig(
            model: modelPath,
            language: 'zh',
            useInverseTextNormalization: true,
          ),
          tokens: tokensPath,
          numThreads: 1,
        ),
      );

      final old = _recognizer;
      final next = sherpa_onnx.OfflineRecognizer(config);
      _recognizer = next;
      _loadedModelDir = msg.modelDir;
      old?.free();

      try {
        _warmupInternal();
      } catch (e) {
        print('🧵 [RecognitionService] ⚠️ worker 预热失败(忽略): $e');
      }

      sw.stop();
      print(
        '🧵 [RecognitionService] worker 模型加载+预热完成: ${sw.elapsedMilliseconds}ms, dir=${msg.modelDir}',
      );
      _main.send(_EvReady(msg.id, true));
    } catch (e, st) {
      sw.stop();
      print(
        '🧵 [RecognitionService] ❌ worker 模型加载失败(${sw.elapsedMilliseconds}ms): $e\n$st',
      );
      _main.send(_EvReady(msg.id, false, e.toString()));
    }
  }

  String _transcribe(Float32List samples) {
    final recognizer = _recognizer!;
    final stream = recognizer.createStream();
    try {
      stream.acceptWaveform(samples: samples, sampleRate: 16000);
      recognizer.decode(stream);
      return recognizer.getResult(stream).text;
    } finally {
      stream.free();
    }
  }

  void _warmupInternal() {
    final recognizer = _recognizer;
    if (recognizer == null) return;

    final sampleRate = 16000;
    final silentSamples = List.filled(sampleRate ~/ 10, 0.0);

    final stream = recognizer.createStream();
    try {
      stream.acceptWaveform(
        samples: Float32List.fromList(silentSamples),
        sampleRate: sampleRate,
      );
      recognizer.decode(stream);
      recognizer.getResult(stream);
    } finally {
      stream.free();
    }
  }
}

class RecognitionService {
  RecognitionService() {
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
  String? _loadedModelDir;

  static const _crashWindow = Duration(seconds: 60);
  static const _maxCrashesInWindow = 3;
  int _crashesInWindow = 0;
  DateTime? _windowStart;

  bool _shuttingDown = false;

  String? _lastModelDir;

  bool _deathHandled = false;

  bool get isReady => _ready;

  String? get loadedModelDir => _loadedModelDir;

  Future<bool> initialize(String modelDir) async {
    _lastModelDir = modelDir;

    if (_shuttingDown) {
      print('🧵 [RecognitionService] initialize 拒绝：服务已 dispose');
      return false;
    }
    if (_ready && _loadedModelDir == modelDir && _workerPort != null) {
      return true;
    }

    final spawned = await _ensureSpawned();
    if (!spawned) return false;

    try {
      final ev = await _request<_EvReady>(
        _ReqInit(_nextId++, modelDir),
        const Duration(seconds: 120),
      );
      if (ev.ok) {
        _ready = true;
        _loadedModelDir = modelDir;
      } else {
        _ready = false;
        print('🧵 [RecognitionService] ❌ 模型加载失败: ${ev.error}');
      }
      return ev.ok;
    } catch (e) {
      _ready = false;
      print('🧵 [RecognitionService] ❌ initialize 异常: $e');
      return false;
    }
  }

  Future<String> transcribe(Float32List samples) async {
    if (!_ready) throw StateError('recognition worker not ready');
    final port = _workerPort;
    if (port == null) throw StateError('recognition worker not ready');

    final id = _nextId++;
    final sw = Stopwatch()..start();
    final sampleSec = samples.length / 16000;
    final ev = await _request<_EvResult>(
      _ReqTranscribe(id, samples),
      const Duration(seconds: 120),
    );
    sw.stop();
    print(
      '🧵 [RecognitionService] transcribe id=$id 音频 ${sampleSec.toStringAsFixed(2)}s 耗时 ${sw.elapsedMilliseconds}ms 字数 ${ev.text.length}',
    );
    return ev.text;
  }

  Future<void> warmup() async {
    if (!_ready || _workerPort == null) return;
    try {
      await _request<_EvResult>(
        _ReqWarmup(_nextId++),
        const Duration(seconds: 30),
      );
    } catch (e) {
      print('🧵 [RecognitionService] ⚠️ warmup 失败(忽略): $e');
    }
  }

  Future<void> dispose() async {
    if (_shuttingDown) return;
    _shuttingDown = true;
    print('🧵 [RecognitionService] dispose：通知 worker 退出');

    try {
      _workerPort?.send(_ReqDispose(_nextId++));
    } catch (e) {
      print('🧵 [RecognitionService] ⚠️ dispose 发送失败(忽略): $e');
    }

    await Future<void>.delayed(const Duration(milliseconds: 500));
    _isolate?.kill(priority: Isolate.immediate);

    _failAllPending(StateError('recognition worker disposed'));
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

    print('🧵 [RecognitionService] 正在 spawn worker isolate...');
    unawaited(
      Isolate.spawn(
            _recognitionWorkerEntry,
            mainPort.sendPort,
            onError: _errorPort.sendPort,
            onExit: _exitPort.sendPort,
            debugName: 'recognitionWorker',
          )
          .then((isolate) {
            _isolate = isolate;
            print('🧵 [RecognitionService] isolate 已 spawn，等待 Dart 握手...');
          })
          .catchError((Object e, StackTrace st) {
            completer.completeError(e, st);
          }),
    );

    return completer.future
        .then((_) => true)
        .catchError((Object e) {
          print('🧵 [RecognitionService] ❌ spawn/握手失败: $e');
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
      print('🧵 [RecognitionService] ✅ worker 握手完成，SendPort 已就绪');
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
    print('🧵 [RecognitionService] ⚠️ 收到未知消息类型: ${msg.runtimeType}');
  }

  void _onWorkerDied(Object? error) {
    if (_shuttingDown) {
      if (_deathHandled) return;
      _deathHandled = true;
      _failAllPending(StateError('recognition worker disposed'));
      _cleanupAfterDeath();
      print('🧵 [RecognitionService] worker 已退出（dispose 流程），端口已清理');
      return;
    }
    if (_deathHandled) return;
    _deathHandled = true;

    print('🧵 [RecognitionService] ❌ worker 异常死亡: $error');

    _failAllPending(StateError('recognition worker died'));
    _ready = false;
    _workerPort = null;
    _isolate = null;
    _loadedModelDir = null;

    final now = DateTime.now();
    if (_windowStart == null || now.difference(_windowStart!) > _crashWindow) {
      _windowStart = now;
      _crashesInWindow = 1;
    } else {
      _crashesInWindow++;
    }
    if (_crashesInWindow >= _maxCrashesInWindow) {
      print(
        '🧵 [RecognitionService] ❌ 60s 内已死亡 $_crashesInWindow 次，放弃自动重启（等待下一次显式 initialize）',
      );
      return;
    }

    final modelDir = _lastModelDir;
    if (modelDir == null) {
      print('🧵 [RecognitionService] ⚠️ 无历史模型目录，跳过自动重启');
      return;
    }

    print(
      '🧵 [RecognitionService] 🔁 自动重启 worker（窗口内第 $_crashesInWindow 次）并恢复模型...',
    );
    unawaited(() async {
      try {
        final ok = await initialize(modelDir);
        print(
          ok
              ? '🧵 [RecognitionService] ✅ 自动重启成功，模型已恢复'
              : '🧵 [RecognitionService] ❌ 自动重启后模型加载失败',
        );
      } catch (e) {
        print('🧵 [RecognitionService] ❌ 自动重启异常: $e');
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
    _loadedModelDir = null;
  }
}
