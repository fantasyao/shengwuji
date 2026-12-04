import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:archive/archive.dart';
import '../text_processor.dart';
import '../db_helper.dart';
import '../ai_app_model.dart';
import '../online_asr/online_asr_config.dart';
import 'package:permission_handler/permission_handler.dart';
import '../recognizer_singleton.dart';
import '../startup_logger.dart';
import '../app_logger.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../widgets/pro_unlock_dialog.dart';
import '../theme/app_theme_extension.dart';
import '../theme/app_font.dart';
import '../theme/app_theme.dart';
import '../main.dart';
import '../utils/pro_gate.dart';
import '../utils/note_lock_settings.dart';
import '../utils/recording_input.dart';
import '../utils/tab_visibility.dart';
import '../overlay/overlay_constants.dart';
import '../utils/backup_csv.dart';
import '../utils/diary_tag.dart';
import '../utils/correction_learner.dart';
import '../utils/search_command_detector.dart';
import '../web_server/diary_server_controller.dart';
import '../web_server/web_server_settings_card.dart';
import 'settings/about_page.dart';
import 'settings/accessibility_check.dart';
import 'settings/ai_app_page.dart';
import 'settings/appearance_settings_page.dart';
import 'settings/cloud_sync_page.dart';
import 'settings/diary_interaction_settings_page.dart';
import 'settings/feature_guide_page.dart';
import 'settings/online_asr_settings_page.dart';
import 'settings/overlay_settings_page.dart';
import 'settings/recognition_correction_page.dart';
import 'settings/recording_input_settings_page.dart';
import 'settings/search_settings_page.dart';
import 'settings/visibility_settings_page.dart';
import 'utils/big_bang_search.dart';
import 'settings/settings_widgets.dart';
import 'widgets/neu_widgets.dart';
import 'settings/volume_key_settings_page.dart';
import 'sync/cloud_sync_service.dart';
import 'utils/cloud_sync_data_version.dart';

class SettingsTab extends StatefulWidget {
  final TextProcessor processor;
  final DbHelper dbHelper;
  const SettingsTab({
    super.key,
    required this.processor,
    required this.dbHelper,
  });

  @override
  State<SettingsTab> createState() => SettingsTabState();
}

class SettingsTabState extends State<SettingsTab> with WidgetsBindingObserver {
  String _modelPathInfo = "内置模型就绪";
  AIApp _selectedAIApp = AIApp.defaultApp;
  String _searchSummary = '百度 · 系统默认';
  bool? _isAccessibilityEnabled = false;
  int _hotwordCount = 0;
  int _correctionPairCount = 0;
  String? _cloudSyncSubtitle;
  String _appVersion = '';
  bool _isExportingStartupLog = false;
  bool _isProActive = false;
  String _appearanceSummary = '默认青 · 跟随系统 · 中字号';
  String _visibilitySummary = '存物品页显示中 · 查物品页显示中 · 后台隐藏关';
  String _diaryInteractionSummary = '锁定开 · 识别开 · 查询开';
  int _overlayAutoHideSeconds = OverlayConstants.autoHideDefaultSeconds;
  bool _overlaySideLeft = false;

  bool _onlineAsrEnabledUsable = false;
  String _onlineAsrModel = '';

  String _recordingInputSummary = '自动 · 遮挡时耳机麦，否则手机麦';

  static const bool _kShowStartupDiagnostics = false;

  @override
  void initState() {
    super.initState();
    _loadHotwordCount();
    _loadModelStatus();
    _loadAIAppPreference();
    _loadSearchSummary();
    _loadAppVersion();
    _loadProUnlockStatus();
    _loadAppearanceSummary();
    _loadVisibilitySummary();
    _loadDiaryInteractionSummary();
    _loadOverlaySummary();
    _loadCorrectionPairCount();
    _loadCloudSyncSummary();
    _loadOnlineAsrSummary();
    _loadRecordingInputSummary();
    WidgetsBinding.instance.addObserver(this);
    _checkAccessibilityStatus();
  }

  Future<void> _loadOnlineAsrSummary() async {
    final cfg = await OnlineAsrConfig.load();
    if (mounted) {
      setState(() {
        _onlineAsrEnabledUsable = cfg.isUsable;
        _onlineAsrModel = cfg.model;
      });
    }
  }

  Future<void> _loadRecordingInputSummary() async {
    final prefs = await SharedPreferences.getInstance();
    final mode = RecordingInputMode.normalize(
      prefs.getString(RecordingInputMode.prefKey),
    );
    if (!mounted) return;
    setState(() {
      _recordingInputSummary = switch (mode) {
        RecordingInputMode.auto => '自动 · 遮挡时耳机麦，否则手机麦',
        RecordingInputMode.builtin => '始终使用手机麦克风',
        RecordingInputMode.headset => '始终使用耳机麦克风',
      };
    });
  }

  Future<void> _loadCorrectionPairCount() async {
    final pairs = await widget.dbHelper.getAllCorrectionPairs();
    if (mounted) {
      setState(() => _correctionPairCount = pairs.length);
    }
  }

  Future<void> _loadHotwordCount() async {
    final text = await widget.processor.getLocalContent();
    if (mounted) {
      setState(() => _hotwordCount = countHotwordLines(text));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkAccessibilityStatus();
      _loadCloudSyncSummary();
      _loadOnlineAsrSummary();
    }
  }

  void _loadModelStatus() async {
    final prefs = await SharedPreferences.getInstance();
    String? path = prefs.getString('custom_model_path');
    if (path != null && Directory(path).existsSync()) {
      setState(() => _modelPathInfo = "当前模型（自定义）：${p.basename(path)}");
    } else {
      setState(() => _modelPathInfo = "当前模型：内置模型（推荐）");
    }
  }

  void _loadProUnlockStatus() async {
    final active = await ProGate.isProActive();
    if (mounted) {
      setState(() => _isProActive = active);
    }
  }

  void _loadAppearanceSummary() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final themeName = AppRoot.themeNotifier.value.name;
    final darkLabel = switch (parseThemeMode(
      prefs.getString(kThemeModePrefKey),
    )) {
      ThemeMode.light => '浅色',
      ThemeMode.dark => '深色',
      ThemeMode.system => '跟随系统',
    };
    final scale = prefs.getDouble('font_size_scale') ?? 1.0;
    final scaleLabel = switch (scale) {
      0.85 => '小',
      1.15 => '大',
      1.3 => '特大',
      _ => '中',
    };
    final fontLabel =
        parseAppFontChoice(prefs.getString(kAppFontPrefKey)) ==
            AppFontChoice.system
        ? ' · 系统字体'
        : '';
    setState(
      () => _appearanceSummary =
          '$themeName · $darkLabel · $scaleLabel字号$fontLabel',
    );
  }

  void _loadVisibilitySummary() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final recordHidden = prefs.getBool(prefKeyRecordTabHidden) ?? false;
    final listHidden = prefs.getBool(prefKeyListTabHidden) ?? false;
    final recentsHidden = prefs.getBool('exclude_from_recents') ?? false;
    setState(
      () => _visibilitySummary =
          '存物品页${recordHidden ? '已隐藏' : '显示中'} · '
          '查物品页${listHidden ? '已隐藏' : '显示中'} · '
          '后台隐藏${recentsHidden ? '开' : '关'}',
    );
  }

  void _loadDiaryInteractionSummary() async {
    final prefs = await SharedPreferences.getInstance();
    final noteLock = await NoteLockSettings.isEnabled();
    if (!mounted) return;
    final itemTransfer = prefs.getBool('diary_item_transfer_enabled') ?? true;
    final queryAnswer = prefs.getBool('diary_query_answer_enabled') ?? true;
    final swapTap = prefs.getBool('diary_card_swap_tap_longpress') ?? false;
    setState(
      () => _diaryInteractionSummary =
          '锁定${noteLock ? '开' : '关'} · 识别${itemTransfer ? '开' : '关'} · '
          '查询${queryAnswer ? '开' : '关'}${swapTap ? ' · 点击已交换' : ''}',
    );
  }

  void _loadOverlaySummary() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _overlayAutoHideSeconds =
            prefs.getInt('overlay_auto_hide_seconds') ??
            OverlayConstants.autoHideDefaultSeconds;
        _overlaySideLeft =
            prefs.getBool(OverlayConstants.overlaySideLeftPrefKey) ?? false;
      });
    }
  }

  void _showProUnlockDialog() async {
    await ProUnlockDialog.show(context);
    if (mounted) {
      _loadProUnlockStatus();
    }
  }

  void _loadAIAppPreference() async {
    final prefs = await SharedPreferences.getInstance();
    final appId = prefs.getString('selected_ai_app') ?? 'chatgpt';
    final app = await AIApp.resolveAppById(appId);
    if (mounted) {
      setState(() => _selectedAIApp = app ?? AIApp.defaultApp);
    }
  }

  void _checkAccessibilityStatus() async {
    final enabled = await checkAccessibilityServiceEnabled();
    if (mounted) {
      setState(() => _isAccessibilityEnabled = enabled);
    }
  }

  Future<void> _openRecognitionCorrection() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RecognitionCorrectionPage(
          processor: widget.processor,
          dbHelper: widget.dbHelper,
        ),
      ),
    );
    _loadHotwordCount();
    _loadCorrectionPairCount();
  }

  Future<void> _openCloudSyncPage() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CloudSyncPage(
          processor: widget.processor,
          dbHelper: widget.dbHelper,
        ),
      ),
    );
    _loadCloudSyncSummary();
  }

  void refreshCloudSyncSummary() => _loadCloudSyncSummary();

  Future<void> _loadCloudSyncSummary() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final configured =
        (prefs.getString(CloudSyncConfig.kServerUrl) ?? '').isNotEmpty;
    final info = await CloudSyncConfig.lastSyncInfo();
    final hasPending = CloudSyncDataVersion.hasPending(
      hasLastSync: info != null,
      syncedVersion: prefs.getInt(CloudSyncDataVersion.syncedVersionKey),
      currentVersion: CloudSyncDataVersion.current(prefs),
    );
    if (!mounted) return;
    setState(() {
      _cloudSyncSubtitle = CloudSyncConfig.buildEntrySubtitle(
        configured: configured,
        hasPending: hasPending,
        lastSync: info,
      );
    });
  }

  Future<void> _openAIAppPage() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const AIAppPage()),
    );
    _loadAIAppPreference();
  }

  Future<void> _loadSearchSummary() async {
    final prefs = await SharedPreferences.getInstance();
    final engineName =
        searchEngines[parseSearchEngine(prefs.getString(kSearchEngineKey))]!
            .label;
    final browserPackage = prefs.getString(kSearchBrowserPackageKey) ?? '';
    final browserName = prefs.getString(kSearchBrowserNameKey) ?? '';
    final browserLabel = (browserPackage.isEmpty || browserName.isEmpty)
        ? '系统默认'
        : browserName;
    if (!mounted) return;
    setState(() => _searchSummary = '$engineName · $browserLabel');
  }

  Future<void> _openSearchSettingsPage() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SearchSettingsPage()),
    );
    _loadSearchSummary();
  }

  Future<void> _openVolumeKeyPage() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const VolumeKeySettingsPage()),
    );
    _checkAccessibilityStatus();
  }

  Future<void> _openRecordingInputPage() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const RecordingInputSettingsPage()),
    );
    _loadRecordingInputSummary();
  }

  Future<void> _openOverlayPage() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const OverlaySettingsPage()),
    );
    _loadOverlaySummary();
  }

  Future<void> _openVisibilityPage() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const VisibilitySettingsPage()),
    );
    _loadVisibilitySummary();
  }

  Future<void> _openDiaryInteractionPage() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const DiaryInteractionSettingsPage()),
    );
    _loadDiaryInteractionSummary();
  }

  Future<void> _openAppearancePage() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const AppearanceSettingsPage()),
    );
    _loadAppearanceSummary();
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(() {
          _appVersion = info.version;
        });
      }
    } catch (e) {
      log('读取版本号失败: $e');
      if (mounted) {
        setState(() {
          _appVersion = '1.7.0';
        });
      }
    }
  }

  Future<void> _importModelFiles() async {
    try {
      setState(() => _modelPathInfo = "正在准备选择文件...");

      FilePickerResult? result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
      );

      if (result != null && result.files.length >= 2) {
        PlatformFile? modelFile;
        PlatformFile? tokensFile;

        for (var file in result.files) {
          if (file.name == 'model.int8.onnx') modelFile = file;
          if (file.name == 'tokens.txt') tokensFile = file;
        }

        if (modelFile != null && tokensFile != null) {
          setState(() => _modelPathInfo = "正在拷贝模型文件 (请稍候)...");

          final appDocDir = await getApplicationDocumentsDirectory();
          final targetDir = Directory(p.join(appDocDir.path, 'external_model'));
          if (!targetDir.existsSync()) await targetDir.create(recursive: true);

          final targetModelPath = p.join(targetDir.path, 'model.int8.onnx');
          final targetTokensPath = p.join(targetDir.path, 'tokens.txt');

          await File(modelFile.path!).copy(targetModelPath);
          await File(tokensFile.path!).copy(targetTokensPath);

          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('custom_model_path', targetDir.path);

          await RecognizerSingleton.preloadModelPath();

          final micStatus = await Permission.microphone.status;
          if (!micStatus.isGranted) {
            log("🔍 [Settings] 模型导入成功，主动请求麦克风权限...");
            await Permission.microphone.request();
            log(
              "🔍 [Settings] 麦克风权限请求完成: ${await Permission.microphone.status}",
            );
          }

          final bool hasImportedBefore =
              prefs.getBool('model_first_imported') ?? false;
          if (!hasImportedBefore) {
            await prefs.setBool('model_first_imported', true);
            log("🎯 首次导入模型，准备清理缓存...");

            Future.delayed(const Duration(milliseconds: 500), () async {
              await _clearAppCache();

              if (mounted) {
                final ext = AppThemeExtension.of(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Row(
                      children: [
                        Icon(Icons.cleaning_services, color: ext.textOnPrimary),
                        SizedBox(width: 10),
                        Text("✅ 模型导入成功！已自动清理缓存"),
                      ],
                    ),
                    backgroundColor: ext.primary,
                    duration: Duration(seconds: 3),
                  ),
                );
              }
            });
          } else {
            if (mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text("✅ 导入成功！录音功能已激活")));
            }
          }

          setState(() {
            _modelPathInfo = "✅ 模型导入成功";
          });
        } else {
          _showErrorDialog("文件不全", "请同时选中 model.int8.onnx 和 tokens.txt 这两个文件。");
        }
      }
    } catch (e) {
      setState(() => _modelPathInfo = "❌ 导入失败: $e");
    }
  }

  void _showErrorDialog(String title, String content) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("确定"),
          ),
        ],
      ),
    );
  }

  Future<void> _exportFullBackup() async {
    try {
      if (mounted) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => const AlertDialog(
            content: Row(
              children: [
                CircularProgressIndicator(),
                SizedBox(width: 20),
                Text("正在准备导出..."),
              ],
            ),
          ),
        );
      }

      final items = await widget.dbHelper.queryAll();
      final diaries = await widget.dbHelper.queryAllDiaries();

      final validAudioPaths = <String>{};
      for (var diary in diaries) {
        final audioPath = diary['audio_path'] as String?;
        if (audioPath != null && audioPath.isNotEmpty) {
          final fileName = p.basename(audioPath);
          validAudioPaths.add(fileName);
        }
      }

      final itemsCsv = generateItemsCsv(items);
      final diaryCsv = generateDiaryCsv(diaries);
      final readme = _generateReadme();
      final hotwordsContent = await widget.processor.getLocalContent();
      final correctionsContent = CorrectionLearner.encodeCorrections(
        await widget.dbHelper.getAllCorrectionPairs(),
      );
      final prefs = await SharedPreferences.getInstance();
      final voiceSearchTriggersContent = SearchCommandDetector.parseTriggers(
        prefs.getString(kVoiceSearchTriggersKey),
      ).join('\n');
      final tagConfigContent = DiaryTagStyles.config.encode();

      final appDocDir = await getApplicationDocumentsDirectory();
      final audioDirPath = p.join(appDocDir.path, 'diary_audio');

      log('[备份导出][诊断] 步骤3: 即将进入 Isolate.run 压缩');
      final (zipBytes, orphanCount) = await _runBuildBackupZip(
        itemsCsv: itemsCsv,
        diaryCsv: diaryCsv,
        readme: readme,
        hotwordsContent: hotwordsContent,
        correctionsContent: correctionsContent,
        voiceSearchTriggersContent: voiceSearchTriggersContent,
        tagConfigContent: tagConfigContent,
        audioDirPath: audioDirPath,
        validAudioNames: validAudioPaths,
      );
      log('[备份导出][诊断] 步骤3完成 压缩: 孤儿音频=$orphanCount');

      if (mounted) Navigator.pop(context);

      final timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      final fileName = 'voice_diary_backup_$timestamp.zip';

      final result = await FilePicker.platform.saveFile(
        fileName: fileName,
        bytes: zipBytes,
      );

      if (result != null) {
        final audioDir = Directory(audioDirPath);
        int deletedCount = 0;
        if (orphanCount > 0 && audioDir.existsSync()) {
          final audioFiles = audioDir.listSync().whereType<File>().toList();

          for (var audioFile in audioFiles) {
            final fileName = p.basename(audioFile.path);
            if (!validAudioPaths.contains(fileName)) {
              try {
                await audioFile.delete();
                deletedCount++;
              } catch (e) {
                log('删除孤儿录音失败: $fileName, 错误: $e');
              }
            }
          }
        }

        if (mounted) {
          if (deletedCount > 0) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  "✅ 已导出 ${diaries.length} 条日记，清理了 $deletedCount 个孤儿录音文件",
                ),
              ),
            );
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  "✅ 全量备份已导出：${items.length}个物品，${diaries.length}条日记",
                ),
              ),
            );
          }
        }
      }
    } catch (e, st) {
      log('[备份导出] ❌ 异常: $e\n$st');
      if (mounted) {
        Navigator.pop(context);
        _showErrorDialog("导出失败", "错误详情：$e");
      }
    }
  }

  String _generateReadme() {
    final timestamp = DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now());
    return '''语音日记应用数据备份
导出时间: $timestamp

文件说明:
- items.csv: 物品位置数据
- diary.csv: 日记记录数据
- audio/: 日记音频文件
- user_hotwords.txt: 动态热词替换配置
- correction_pairs.txt: 错误-修正学习表（识别纠错提示用）
- voice_search_triggers.txt: 悬浮窗语音搜索触发词（每行一个）
- tag_config.json: 4 个标注槽位的图标与颜色配置

导入说明:
请通过设置页的"导入全量备份"功能恢复此数据。
''';
  }

  Future<void> _importFullBackup() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['zip'],
      );

      if (result == null) return;

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text("确认导入"),
          content: const Text("导入将合并现有数据，重复的记录将被跳过。是否继续？"),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text("取消"),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text("确认导入"),
            ),
          ],
        ),
      );

      if (confirmed != true) return;

      if (mounted) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => const AlertDialog(
            content: Row(
              children: [
                CircularProgressIndicator(),
                SizedBox(width: 20),
                Text("正在导入数据..."),
              ],
            ),
          ),
        );
      }

      final zipPath = result.files.single.path!;
      final appDocDir = await getApplicationDocumentsDirectory();
      final audioDirPath = p.join(appDocDir.path, 'diary_audio');

      log('[备份导入][诊断] 步骤1: 即将进入 Isolate.run 解压');
      final extracted = await _runExtractBackupZip(zipPath, audioDirPath);
      log(
        '[备份导入][诊断] 步骤1完成 解压: '
        '有热词=${extracted.hotwords != null}, '
        '音频落盘=${extracted.restoredAudioCount}个',
      );

      final items = parseItemsCsv(extracted.itemsCsv);

      final diaries = parseDiaryCsv(extracted.diaryCsv);
      log(
        '[备份导入][诊断] 步骤2-3完成 解析CSV: items=${items.length}, diaries=${diaries.length}',
      );

      final existingItems = await widget.dbHelper.queryAll();
      final existingDiaries = await widget.dbHelper.queryAllDiaries();
      log(
        '[备份导入][诊断] 步骤5完成 查库: 现有items=${existingItems.length}, 现有diaries=${existingDiaries.length}',
      );

      final itemIndex = <String>{};
      for (var item in existingItems) {
        final key = '${item['name']}|${item['location']}';
        itemIndex.add(key);
      }

      final diaryIndex = <String>{};
      for (var diary in existingDiaries) {
        diaryIndex.add(
          diaryDedupeKey(
            diary['content']?.toString() ?? '',
            diary['created_at']?.toString() ?? '',
          ),
        );
      }

      final newItems = <Map<String, String>>[];
      int skippedItems = 0;

      for (var item in items) {
        final key = '${item['name']}|${item['location']}';
        if (itemIndex.contains(key)) {
          skippedItems++;
        } else {
          newItems.add(item);
          itemIndex.add(key);
        }
      }

      if (newItems.isNotEmpty) {
        log('[备份导入][诊断] 步骤6: 写入新物品 ${newItems.length} 条');
        await widget.dbHelper.batchInsertItems(newItems);
      }

      final newDiaries = <Map<String, dynamic>>[];
      int skippedDiaries = 0;

      for (var diary in diaries) {
        final key = diaryDedupeKey(
          diary['content']?.toString() ?? '',
          diary['created_at']?.toString() ?? '',
        );
        if (diaryIndex.contains(key)) {
          skippedDiaries++;
        } else {
          final audioPath = diary['audio_path'];
          if (audioPath != null && !audioPath.toString().startsWith('/')) {
            diary['audio_path'] = p.join(
              appDocDir.path,
              'diary_audio',
              audioPath.toString(),
            );
          }
          newDiaries.add(diary);
          diaryIndex.add(key);
        }
      }

      if (newDiaries.isNotEmpty) {
        log('[备份导入][诊断] 步骤7: 写入新日记 ${newDiaries.length} 条');
        await widget.dbHelper.batchInsertDiaries(newDiaries);
      }

      bool hotwordsRestored = false;
      final hotwordsContent = extracted.hotwords;
      if (hotwordsContent != null) {
        final ruleCount = hotwordsContent
            .split('\n')
            .where((l) => l.contains('=') && !l.trim().startsWith('#'))
            .length;
        log('[备份导入] 恢复热词: ${hotwordsContent.length} 字符, $ruleCount 条规则');
        log('[备份导入][诊断] 步骤8: 写入热词文件');
        await widget.processor.saveContent(hotwordsContent);
        log('[备份导入] 热词已写入并生效');
        if (mounted) {
          setState(() => _hotwordCount = countHotwordLines(hotwordsContent));
        }
        hotwordsRestored = true;
      } else {
        log('[备份导入] 备份中无 user_hotwords.txt，跳过热词恢复');
      }

      int correctionsRestored = 0;
      final correctionsContent = extracted.corrections;
      if (correctionsContent != null) {
        final importedPairs = CorrectionLearner.parseCorrections(
          correctionsContent,
        );
        if (importedPairs.isNotEmpty) {
          await widget.dbHelper.learnCorrectionPairs(importedPairs);
          correctionsRestored = importedPairs.length;
        }
        log('[备份导入] 恢复错误-修正对: $correctionsRestored 条');
      } else {
        log('[备份导入] 备份中无 correction_pairs.txt，跳过修正对恢复（老版本备份）');
      }

      bool voiceSearchTriggersRestored = false;
      final triggersContent = extracted.voiceSearchTriggers;
      if (triggersContent != null) {
        final triggers = SearchCommandDetector.normalize(triggersContent);
        if (triggers.isNotEmpty) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(kVoiceSearchTriggersKey, triggers.join('\n'));
          voiceSearchTriggersRestored = true;
          log('[备份导入] 恢复语音搜索触发词: ${triggers.join('/')}');
        } else {
          log('[备份导入] voice_search_triggers.txt 内容为空，跳过（保留本机配置）');
        }
      } else {
        log('[备份导入] 备份中无 voice_search_triggers.txt，跳过（老版本备份）');
      }

      bool tagStylesRestored = false;
      final tagConfigRaw = extracted.tagConfig;
      if (tagConfigRaw != null) {
        final config = DiaryTagStyleConfig.tryParse(tagConfigRaw);
        if (config != null) {
          await DiaryTagStyles.save(config);
          tagStylesRestored = true;
          log('[备份导入] 恢复标签外观配置: ${config.encode()}');
        } else {
          log('[备份导入] tag_config.json 内容非法，跳过（保留本机配置）');
        }
      } else {
        log('[备份导入] 备份中无 tag_config.json，跳过（老版本备份）');
      }

      if (newItems.isEmpty && newDiaries.isEmpty) {
        log('[备份导入] 无新数据 early return (hotwordsRestored=$hotwordsRestored)');
        if (mounted) {
          Navigator.pop(context);
          final extras = <String>[
            if (hotwordsRestored) '热词配置已恢复',
            if (correctionsRestored > 0) '修正对已合并 $correctionsRestored 条',
            if (voiceSearchTriggersRestored) '语音搜索触发词已恢复',
            if (tagStylesRestored) '标签外观已恢复',
          ];
          final msg = extras.isNotEmpty
              ? "✅ ${extras.join('，')}（无其他新数据）"
              : "⚠️ 备份文件中没有新数据";
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(msg)));
        }
        return;
      }

      final restoredAudioCount = extracted.restoredAudioCount;

      if (mounted) Navigator.pop(context);

      if (mounted) {
        String message =
            "✅ 增量导入成功：${newItems.length}个新物品，${newDiaries.length}条新日记";
        if (restoredAudioCount > 0) {
          message += "，$restoredAudioCount个新音频";
        }
        if (hotwordsRestored) {
          message += "，热词配置已恢复";
        }
        if (correctionsRestored > 0) {
          message += "，修正对合并 $correctionsRestored 条";
        }
        if (voiceSearchTriggersRestored) {
          message += "，语音搜索触发词已恢复";
        }
        if (tagStylesRestored) {
          message += "，标签外观已恢复";
        }
        log(
          '[备份导入] 完成: 新物品=${newItems.length}, 新日记=${newDiaries.length}, '
          '新音频=$restoredAudioCount, 热词恢复=$hotwordsRestored, '
          '修正对合并=$correctionsRestored, '
          '触发词恢复=$voiceSearchTriggersRestored, '
          '标签外观恢复=$tagStylesRestored',
        );
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (e, st) {
      log('[备份导入] ❌ 异常: $e\n$st');
      if (mounted) {
        Navigator.pop(context);
        _showErrorDialog("导入失败", "错误详情：$e");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    final aiApp = _selectedAIApp;
    return Scaffold(
      backgroundColor: ext.scaffoldBackground,
      appBar: AppBar(
        title: Text(
          "设置中心",
          style: TextStyle(color: ext.textPrimary, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        systemOverlayStyle: ext.isDarkOverlay
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _buildCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.backup_rounded,
                      color: ext.warningText,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      "数据备份",
                      style: TextStyle(
                        color: ext.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  "包含物品、日记和所有音频文件",
                  style: TextStyle(color: ext.textSecondary, fontSize: 12),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _buildSecondaryBtn(
                        "导入备份",
                        Icons.restore,
                        _importFullBackup,
                        color: ext.warningText,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildSecondaryBtn(
                        "导出备份",
                        Icons.backup,
                        _exportFullBackup,
                        color: ext.warningText,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          SettingsCard(
            padding: EdgeInsets.zero,
            child: SettingsEntryRow(
              icon: Icons.cloud_sync_outlined,
              title: '云端同步',
              subtitle: _cloudSyncSubtitle ?? '未配置 · 支持 WebDAV 网盘（坚果云等）',
              onTap: _openCloudSyncPage,
            ),
          ),
          const SizedBox(height: 12),

          SettingsCard(
            padding: EdgeInsets.zero,
            child: SettingsEntryRow(
              icon: Icons.auto_fix_high_outlined,
              title: '识别与修正',
              subtitle: '热词 $_hotwordCount 条 · 修正对 $_correctionPairCount 条',
              onTap: _openRecognitionCorrection,
            ),
          ),
          const SizedBox(height: 12),

          SettingsCard(
            padding: EdgeInsets.zero,
            child: SettingsEntryRow(
              icon: Icons.cloud_upload_outlined,
              title: '在线识别',
              subtitle: _onlineAsrEnabledUsable
                  ? '已开启 · 本地结果自动升级为在线精度（$_onlineAsrModel）'
                  : '未开启 · 纯本地识别，开启后录音自动升级在线精度',
              onTap: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const OnlineAsrSettingsPage(),
                  ),
                );
                _loadOnlineAsrSummary();
              },
            ),
          ),
          const SizedBox(height: 12),

          SettingsCard(
            padding: EdgeInsets.zero,
            child: SettingsEntryRow(
              icon: Icons.mic_none,
              title: '录音输入',
              subtitle: _recordingInputSummary,
              onTap: _openRecordingInputPage,
            ),
          ),
          const SizedBox(height: 12),

          SettingsCard(
            padding: EdgeInsets.zero,
            child: SettingsEntryRow(
              icon: Icons.smart_toy_outlined,
              title: 'AI 应用分享',
              subtitle: '分享跳转：${aiApp.icon} ${aiApp.name}',
              onTap: _openAIAppPage,
            ),
          ),
          const SizedBox(height: 12),

          SettingsCard(
            padding: EdgeInsets.zero,
            child: SettingsEntryRow(
              icon: Icons.travel_explore,
              title: '大爆炸搜索',
              subtitle: _searchSummary,
              onTap: _openSearchSettingsPage,
            ),
          ),
          const SizedBox(height: 12),

          SettingsCard(
            padding: EdgeInsets.zero,
            child: SettingsEntryRow(
              icon: Icons.volume_up,
              title: '音量键快捷操作',
              titleSuffix: _buildA11yStatusDot(),
              subtitle: _isAccessibilityEnabled == true
                  ? '已开启 · 长按/双击音量键快速唤起录音、笔记或悬浮窗'
                  : _isAccessibilityEnabled == null
                  ? '检测失败 · 点击进入查看，回到本页自动重试'
                  : '未开启 · 开启后长按或双击音量键即可快速唤起对应功能',
              onTap: _openVolumeKeyPage,
            ),
          ),
          const SizedBox(height: 12),

          SettingsCard(
            padding: EdgeInsets.zero,
            child: SettingsEntryRow(
              icon: Icons.picture_in_picture_alt_outlined,
              title: '悬浮窗',
              titleSuffix: _isProActive ? null : const SettingsProBadge(),
              subtitle:
                  '${_overlaySideLeft ? "左缘" : "右缘"}停靠 · '
                  '${_overlayAutoHideSeconds == OverlayConstants.autoHideNeverSeconds ? "常驻不隐藏" : "$_overlayAutoHideSeconds 秒后自动隐藏"}',
              onTap: _openOverlayPage,
            ),
          ),
          const SizedBox(height: 12),

          _buildCard(
            child: WebServerSettingsCard(
              controller: DiaryServerController.instance,
            ),
          ),
          const SizedBox(height: 12),

          _buildCard(
            padding: EdgeInsets.zero,
            child: SettingsEntryRow(
              icon: Icons.visibility_off_outlined,
              title: '眼不见为净',
              subtitle: _visibilitySummary,
              onTap: _openVisibilityPage,
            ),
          ),
          const SizedBox(height: 12),

          _buildCard(
            padding: EdgeInsets.zero,
            child: SettingsEntryRow(
              icon: Icons.auto_awesome_outlined,
              title: '日记智能与交互',
              subtitle: _diaryInteractionSummary,
              onTap: _openDiaryInteractionPage,
            ),
          ),
          const SizedBox(height: 12),

          _buildCard(
            padding: EdgeInsets.zero,
            child: SettingsEntryRow(
              icon: Icons.palette_outlined,
              title: '外观',
              subtitle: _appearanceSummary,
              onTap: _openAppearancePage,
            ),
          ),
          const SizedBox(height: 24),

          if (_kShowStartupDiagnostics) ...[
            _buildSectionTitle("诊断"),
            _buildCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.bug_report_outlined,
                        color: ext.warningText,
                        size: 18,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        "启动耗时诊断",
                        style: TextStyle(
                          color: ext.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: _buildSecondaryBtn(
                      "导出启动日志",
                      Icons.upload_file,
                      _exportStartupLog,
                      busy: _isExportingStartupLog,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],

          _buildSectionTitle("支持作者"),
          _buildCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.workspace_premium,
                      color: ext.goldAccent,
                      size: 18,
                    ),
                    SizedBox(width: 6),
                    Text(
                      "付费解锁 Pro 功能",
                      style: TextStyle(color: ext.textSecondary, fontSize: 13),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: _buildSecondaryBtn(
                    _isProActive ? "Pro 已解锁 ✓" : "付费解锁 Pro 功能",
                    _isProActive
                        ? Icons.lock_open_outlined
                        : Icons.lock_outline,
                    _showProUnlockDialog,
                    color: ext.goldAccent,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          _buildSectionTitle("使用帮助"),
          _buildCard(
            padding: EdgeInsets.zero,
            child: SettingsEntryRow(
              icon: Icons.menu_book_outlined,
              title: '功能说明',
              subtitle: '全功能操作指南：语音说法、手势、悬浮窗与快捷方式',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const FeatureGuidePage()),
              ),
            ),
          ),
          const SizedBox(height: 24),

          const Divider(thickness: 1, height: 32),
          const SizedBox(height: 8),
          const SettingsSectionTitle("关于"),
          SettingsCard(
            padding: EdgeInsets.zero,
            child: SettingsEntryRow(
              icon: Icons.info_outline,
              title: '声物记',
              subtitle: _appVersion.isNotEmpty
                  ? 'v$_appVersion · 完全离线 · 无需联网'
                  : '完全离线 · 无需联网',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AboutPage()),
              ),
            ),
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget _buildA11yStatusDot() {
    final ext = AppThemeExtension.of(context);
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        color: _isAccessibilityEnabled == true
            ? ext.positiveText
            : ext.textHint,
        shape: BoxShape.circle,
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return SettingsSectionTitle(title);
  }

  Widget _buildCard({required Widget child, EdgeInsetsGeometry? padding}) {
    return SettingsCard(child: child, padding: padding);
  }

  Widget _buildSecondaryBtn(
    String label,
    IconData icon,
    VoidCallback? onPressed, {
    Color? color,
    bool busy = false,
  }) {
    final ext = AppThemeExtension.of(context);
    if (ext.isNeumorphic) {
      final fg = color ?? ext.primary;
      return NeuPressable(
        onTap: busy ? null : onPressed,
        radius: 12,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Icon(icon, size: 18, color: fg),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ],
        ),
      );
    }
    return OutlinedButton.icon(
      onPressed: busy ? null : onPressed,
      icon: busy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(icon, size: 18),
      label: Text(
        label,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      style: OutlinedButton.styleFrom(
        foregroundColor: color ?? ext.primary,
        side: BorderSide(color: color ?? ext.primary, width: 1),
        padding: const EdgeInsets.symmetric(vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  Future<void> _exportStartupLog() async {
    if (_isExportingStartupLog) return;
    setState(() => _isExportingStartupLog = true);
    try {
      await StartupLogger.exportAndShare();
    } catch (e) {
      log('❌ 导出启动日志失败: $e');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('导出启动日志失败: $e')));
      }
    } finally {
      if (mounted) setState(() => _isExportingStartupLog = false);
    }
  }

  int _getDirectorySize(Directory dir) {
    int size = 0;
    try {
      if (dir.existsSync()) {
        dir.listSync(recursive: true).forEach((entity) {
          if (entity is File) {
            size += entity.lengthSync();
          }
        });
      }
    } catch (e) {
      log("⚠️ 计算目录大小失败: $e");
    }
    return size;
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024)
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  Future<void> _clearAppCache() async {
    try {
      int cacheSize = 0;

      final tempDir = await getTemporaryDirectory();
      if (tempDir.existsSync()) {
        cacheSize += _getDirectorySize(tempDir);

        await tempDir.delete(recursive: true);
        await tempDir.create(recursive: true);
        log("✅ 已清理临时目录缓存: ${tempDir.path}");
      }

      log("🗑️ 缓存清理完成，释放空间: ${_formatBytes(cacheSize)}");
    } catch (e) {
      log("❌ 缓存清理失败: $e");
    }
  }
}

Future<(Uint8List, int)> _runBuildBackupZip({
  required String itemsCsv,
  required String diaryCsv,
  required String readme,
  required String hotwordsContent,
  required String correctionsContent,
  required String voiceSearchTriggersContent,
  required String tagConfigContent,
  required String audioDirPath,
  required Set<String> validAudioNames,
}) {
  return Isolate.run(
    () => _buildBackupZip(
      itemsCsv: itemsCsv,
      diaryCsv: diaryCsv,
      readme: readme,
      hotwordsContent: hotwordsContent,
      correctionsContent: correctionsContent,
      voiceSearchTriggersContent: voiceSearchTriggersContent,
      tagConfigContent: tagConfigContent,
      audioDirPath: audioDirPath,
      validAudioNames: validAudioNames,
    ),
  );
}

Future<
  ({
    String itemsCsv,
    String diaryCsv,
    String? hotwords,
    String? corrections,
    String? voiceSearchTriggers,
    String? tagConfig,
    int restoredAudioCount,
  })
>
_runExtractBackupZip(String zipPath, String audioDirPath) {
  return Isolate.run(
    () => _extractBackupZip(zipPath: zipPath, audioDirPath: audioDirPath),
  );
}

(Uint8List, int) _buildBackupZip({
  required String itemsCsv,
  required String diaryCsv,
  required String readme,
  required String hotwordsContent,
  required String correctionsContent,
  required String voiceSearchTriggersContent,
  required String tagConfigContent,
  required String audioDirPath,
  required Set<String> validAudioNames,
}) {
  final archive = Archive();

  archive.addFile(
    ArchiveFile('items.csv', itemsCsv.length, utf8.encode(itemsCsv)),
  );
  archive.addFile(
    ArchiveFile('diary.csv', diaryCsv.length, utf8.encode(diaryCsv)),
  );
  archive.addFile(
    ArchiveFile('README.txt', readme.length, utf8.encode(readme)),
  );
  archive.addFile(
    ArchiveFile(
      'user_hotwords.txt',
      hotwordsContent.length,
      utf8.encode(hotwordsContent),
    ),
  );
  archive.addFile(
    ArchiveFile(
      'correction_pairs.txt',
      correctionsContent.length,
      utf8.encode(correctionsContent),
    ),
  );
  archive.addFile(
    ArchiveFile(
      'voice_search_triggers.txt',
      voiceSearchTriggersContent.length,
      utf8.encode(voiceSearchTriggersContent),
    ),
  );
  archive.addFile(
    ArchiveFile(
      'tag_config.json',
      tagConfigContent.length,
      utf8.encode(tagConfigContent),
    ),
  );

  int orphanCount = 0;
  final audioDir = Directory(audioDirPath);
  if (audioDir.existsSync()) {
    for (final audioFile in audioDir.listSync().whereType<File>()) {
      final fileName = p.basename(audioFile.path);
      if (validAudioNames.contains(fileName)) {
        final bytes = audioFile.readAsBytesSync();
        archive.addFile(ArchiveFile('audio/$fileName', bytes.length, bytes));
      } else {
        orphanCount++;
      }
    }
  }

  final zipBytes = ZipEncoder().encode(archive);
  if (zipBytes == null) {
    throw Exception('ZIP 编码失败');
  }
  return (
    zipBytes is Uint8List ? zipBytes : Uint8List.fromList(zipBytes),
    orphanCount,
  );
}

({
  String itemsCsv,
  String diaryCsv,
  String? hotwords,
  String? corrections,
  String? voiceSearchTriggers,
  String? tagConfig,
  int restoredAudioCount,
})
_extractBackupZip({required String zipPath, required String audioDirPath}) {
  final zipBytes = File(zipPath).readAsBytesSync();
  final archive = ZipDecoder().decodeBytes(zipBytes);

  String? itemsCsv;
  String? diaryCsv;
  String? hotwords;
  String? corrections;
  String? voiceSearchTriggers;
  String? tagConfig;
  int restoredAudioCount = 0;

  final audioDir = Directory(audioDirPath);

  for (final file in archive) {
    if (file.name == 'items.csv') {
      itemsCsv = utf8.decode(file.content as List<int>);
    } else if (file.name == 'diary.csv') {
      diaryCsv = utf8.decode(file.content as List<int>);
    } else if (file.name == 'user_hotwords.txt') {
      hotwords = utf8.decode(file.content as List<int>);
    } else if (file.name == 'correction_pairs.txt') {
      corrections = utf8.decode(file.content as List<int>);
    } else if (file.name == 'voice_search_triggers.txt') {
      voiceSearchTriggers = utf8.decode(file.content as List<int>);
    } else if (file.name == 'tag_config.json') {
      tagConfig = utf8.decode(file.content as List<int>);
    } else if (file.name.startsWith('audio/')) {
      final fileName = p.basename(file.name);
      final target = File(p.join(audioDirPath, fileName));
      if (!target.existsSync()) {
        if (!audioDir.existsSync()) {
          audioDir.createSync(recursive: true);
        }
        target.writeAsBytesSync(file.content as List<int>);
        restoredAudioCount++;
      }
    }
  }

  if (itemsCsv == null || diaryCsv == null) {
    throw Exception("备份文件格式错误：缺少必要的CSV文件");
  }

  return (
    itemsCsv: itemsCsv,
    diaryCsv: diaryCsv,
    hotwords: hotwords,
    corrections: corrections,
    voiceSearchTriggers: voiceSearchTriggers,
    tagConfig: tagConfig,
    restoredAudioCount: restoredAudioCount,
  );
}
