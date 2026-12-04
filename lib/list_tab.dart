import 'app_logger.dart';
import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:vibration/vibration.dart';
import '../db_helper.dart';
import '../correction/context_corrector.dart';
import '../recognizer_singleton.dart';
import '../text_processor.dart';
import '../theme/app_theme_extension.dart';
import '../utils/query_detector.dart';
import '../utils/recognition_activity.dart';
import '../utils/recording_input.dart';
import 'widgets/neu_widgets.dart';

class ListTab extends StatefulWidget {
  final DbHelper dbHelper;
  final VoidCallback? onStateChanged;
  const ListTab({super.key, required this.dbHelper, this.onStateChanged});

  @override
  State<ListTab> createState() => ListTabState();
}

class ListTabState extends State<ListTab> {
  final TextEditingController _searchController = TextEditingController();
  List<Map<String, dynamic>> _allEntries = [];
  List<Map<String, dynamic>> _displayItems = [];

  final _recognizerManager = RecognizerSingleton.instance;
  final TextProcessor _processor = TextProcessor();

  bool _isVoiceRecording = false;
  bool _isVoiceProcessing = false;
  static const _inputChannel = MethodChannel('com.shengwuji.app/app');
  AudioRecorder? _audioRecorder;
  List<double> _audioBuffer = [];
  DateTime? _recordingStartTime;

  bool get isReady => _recognizerManager.isReady;
  bool get isListening => _isVoiceRecording;
  bool get isProcessing => _isVoiceProcessing;

  @override
  void initState() {
    super.initState();
    _audioRecorder = AudioRecorder();
    _processor.loadConfigs();
    refreshItems();
    _initEngineIfNeeded();
  }

  @override
  void dispose() {
    if (_isVoiceRecording) {
      _audioRecorder?.stop();
    }
    _audioRecorder?.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void refreshItems() async {
    final data = await widget.dbHelper.queryAll();
    if (!mounted) return;
    setState(() {
      _allEntries = data;
      _filterItems(_searchController.text);
    });
  }

  void _filterItems(String query) {
    String q = query.toLowerCase();
    setState(() {
      _displayItems = q.isEmpty
          ? _allEntries
          : _allEntries
                .where(
                  (i) =>
                      i['name'].toString().toLowerCase().contains(q) ||
                      i['location'].toString().toLowerCase().contains(q),
                )
                .toList();
    });
  }

  void setSearchQuery(String query) {
    _searchController.text = query;
    _filterItems(query);
  }

  Future<void> initEngine() async {
    if (isReady) return;

    if (!RecognizerSingleton.hasModel) {
      await RecognizerSingleton.preloadModelPath();
      if (!RecognizerSingleton.hasModel) return;
    }

    final success = await _recognizerManager.initialize();
    log("🔍 [ListTab] initEngine: 初始化结果, success=$success");

    if (mounted) {
      setState(() {});
      widget.onStateChanged?.call();
    }
  }

  Future<void> _initEngineIfNeeded() async {
    await Future.delayed(Duration.zero);
    if (!mounted) return;
    await initEngine();
  }

  Future<void> _haptic({int duration = 50, int amplitude = 50}) async {
    try {
      if (await Vibration.hasVibrator() == true) {
        Vibration.vibrate(duration: duration, amplitude: amplitude);
      }
    } catch (e) {
      log("ListTab 震动失败: $e");
    }
  }

  Future<void> startVoiceSearch() async {
    if (_isVoiceProcessing || _isVoiceRecording) return;

    if (!RecognizerSingleton.hasModel) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text("⚠️ 请先在设置中导入语音识别模型")));
      }
      return;
    }
    if (!_recognizerManager.isReady) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text("识别器加载中，请稍后...")));
      }
      await initEngine();
      if (!isReady) return;
    }

    final micStatus = await Permission.microphone.status;
    if (!micStatus.isGranted) {
      final result = await Permission.microphone.request();
      if (!result.isGranted) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text("需要麦克风权限才能语音查询")));
        }
        return;
      }
    }

    if (_isVoiceProcessing || _isVoiceRecording) return;

    _audioBuffer.clear();
    _recordingStartTime = DateTime.now();

    try {
      final stream = await _audioRecorder!.startStream(
        await buildRecordingConfig(
          recorder: _audioRecorder!,
          channel: _inputChannel,
        ),
      );
      stream.listen((data) {
        final chunk = Uint8List.fromList(data);
        _audioBuffer.addAll(_convertBytesToFloat32(chunk));
      });

      await _haptic(duration: 50, amplitude: 50);

      if (mounted) {
        widget.onStateChanged?.call();
        setState(() {
          _isVoiceRecording = true;
        });
      }
      log("🔍 [ListTab] 语音查询录音开始");
    } catch (e) {
      log("🔍 [ListTab] 启动录音失败: $e");
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("录音启动失败: $e")));
      }
    }
  }

  Future<void> stopVoiceSearch() async {
    if (!_isVoiceRecording) return;

    await _haptic(duration: 30, amplitude: 40);

    final recordingDuration = _recordingStartTime != null
        ? DateTime.now().difference(_recordingStartTime!)
        : Duration.zero;

    if (mounted) {
      widget.onStateChanged?.call();
      setState(() {
        _isVoiceRecording = false;
        _isVoiceProcessing = true;
      });
    }

    try {
      await _audioRecorder!.stop();
      await Future.delayed(const Duration(milliseconds: 50));
    } catch (e) {
      log("🔍 [ListTab] 停止录音失败: $e");
    }

    log("🔍 [ListTab] 语音查询录音时长: ${recordingDuration.inMilliseconds}ms");

    if (recordingDuration.inMilliseconds < 500) {
      if (mounted) {
        widget.onStateChanged?.call();
        setState(() {
          _isVoiceProcessing = false;
        });
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text("录音过短，请重试")));
      }
      _audioBuffer.clear();
      return;
    }

    await _processVoiceSearch();

    if (mounted) {
      widget.onStateChanged?.call();
      setState(() {
        _isVoiceProcessing = false;
      });
    }
  }

  Future<void> _processVoiceSearch() async {
    try {
      if (!_recognizerManager.isReady) {
        log("🔍 [ListTab] 识别器为 null，无法识别");
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text("识别器加载中，请稍后")));
        }
        return;
      }

      if (_audioBuffer.isEmpty) {
        log("🔍 [ListTab] 录音缓冲为空");
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text("没听清，请重试")));
        }
        return;
      }

      RecognitionActivity.begin();
      final String rawText;
      try {
        rawText = await _recognizerManager.transcribe(
          Float32List.fromList(_audioBuffer),
        );
      } finally {
        RecognitionActivity.end();
      }
      log("🔍 [ListTab] 原始识别: $rawText");

      if (rawText.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text("没听清，请重试")));
        }
        return;
      }

      final hotwordFixed = _processor.process(rawText, removeSpaces: true);
      final ctxResult = await ContextCorrector.instance.correct(hotwordFixed);
      final corrected = ctxResult.text;
      log("🔍 [ListTab] 纠错后: $corrected");

      final queryResult = QueryDetector.detect(corrected);

      if (!queryResult.isQuery) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('没听懂，请说"XX在哪里"或"XX里有什么"')),
          );
        }
        return;
      }

      switch (queryResult.type) {
        case QueryType.itemQuery:
          log("🔍 [ListTab] 正向查询: ${queryResult.itemName}");
          setSearchQuery(queryResult.itemName);
          break;
        case QueryType.locationQuery:
          log("🔍 [ListTab] 反向查询: ${queryResult.locationName}");
          setSearchQuery(queryResult.locationName);
          break;
      }
    } catch (e) {
      log("🔍 [ListTab] 识别/查询出错: $e");
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("识别出错: $e")));
      }
    } finally {
      _audioBuffer.clear();
    }
  }

  Float32List _convertBytesToFloat32(Uint8List bytes) {
    final int16Data = bytes.buffer.asInt16List();
    final float32Data = Float32List(int16Data.length);
    for (int i = 0; i < int16Data.length; i++) {
      float32Data[i] = int16Data[i] / 32768.0;
    }
    return float32Data;
  }

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    return Scaffold(
      backgroundColor: ext.scaffoldBackground,
      appBar: AppBar(
        title: Text(
          "物品列表",
          style: TextStyle(color: ext.textPrimary, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        systemOverlayStyle: ext.isDarkOverlay
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
            child: ext.isNeumorphic
                ? NeuInset(radius: 24, child: _buildSearchField())
                : Container(
                    decoration: BoxDecoration(
                      color: ext.cardBackground,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: ext.textPrimary.withValues(alpha: 0.03),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: _buildSearchField(),
                  ),
          ),
          Expanded(
            child: _displayItems.isEmpty
                ? Center(
                    child: Text("暂无记录", style: TextStyle(color: ext.textHint)),
                  )
                : ListView.builder(
                    itemCount: _displayItems.length,
                    itemBuilder: (context, index) {
                      final item = _displayItems[index];
                      final listTile = ListTile(
                        title: Text(
                          item['name'],
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text("📍 ${item['location']}"),
                        trailing: IconButton(
                          icon: Icon(
                            Icons.delete_outline,
                            color: ext.dangerAccent,
                          ),
                          onPressed: () async {
                            await _haptic(duration: 20, amplitude: 50);
                            final dbClient = await widget.dbHelper.db;
                            await dbClient.delete(
                              'items',
                              where: 'id = ?',
                              whereArgs: [item['id']],
                            );
                            refreshItems();
                          },
                        ),
                      );
                      return ext.isNeumorphic
                          ? Container(
                              margin: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 6,
                              ),
                              decoration: neuRaisedDecoration(
                                context,
                                radius: 18,
                              ),
                              child: listTile,
                            )
                          : Card(
                              color: ext.cardBackground,
                              margin: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 6,
                              ),
                              child: listTile,
                            );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField() {
    final ext = AppThemeExtension.of(context);
    return TextField(
      controller: _searchController,
      onChanged: (value) {
        _filterItems(value);
        setState(() {});
      },
      decoration: InputDecoration(
        hintText: "搜索物品或位置...",
        hintStyle: TextStyle(color: ext.textHint, fontSize: 14),
        prefixIcon: Icon(Icons.search, color: ext.primary),
        suffixIcon: _searchController.text.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.close, size: 20),
                color: ext.textHint,
                onPressed: () {
                  _searchController.clear();
                  _filterItems('');
                  setState(() {});
                },
                tooltip: '清空',
              )
            : null,
        border: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(vertical: 15),
      ),
    );
  }
}
