import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;
import 'app_logger.dart';
import 'db_helper.dart';
import 'online_asr/online_asr_upgrade.dart';
import 'text_processor.dart';
import 'record_tab.dart';
import 'list_tab.dart';
import 'settings_tab.dart';
import 'diary_tab.dart';
import 'widgets/blur_loading_overlay.dart';
import 'widgets/diary_floating_button.dart';
import 'widgets/neu_widgets.dart';
import 'shortcut_manager.dart' as sm;
import 'sync/webdav_request_counter.dart';
import 'recognizer_singleton.dart';
import 'splash_screen.dart';
import 'theme/app_font.dart';
import 'theme/app_theme.dart';
import 'theme/app_theme_extension.dart';
import 'theme/custom_theme.dart';
import 'overlay/overlay_constants.dart';
import 'utils/alarm_ringing_notifier.dart';
import 'utils/device_diagnostics.dart';
import 'utils/diary_markdown_export.dart';
import 'utils/recognition_activity.dart';
import 'utils/pro_gate.dart';
import 'utils/tab_visibility.dart';
import 'web_server/diary_server_controller.dart';
import 'web_server/diary_web_server.dart';
import 'overlay/overlay_main.dart' as overlay_entry;
import 'voice_provider/voice_provider_entry.dart' as voice_provider_entry;

@pragma('vm:entry-point')
void overlayMain() => overlay_entry.overlayMain();

@pragma('vm:entry-point')
void voiceProviderMain() => voice_provider_entry.voiceProviderMain();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  LicenseRegistry.addLicense(() async* {
    final ofl = await rootBundle.loadString(
      'assets/licenses/OFL-LXGWWenKai.txt',
    );
    yield LicenseEntryWithLineBreaks(<String>[
      '霞鹜文楷 (LXGW WenKai Mono GB Screen)',
    ], ofl);
  });

  sherpa_onnx.initBindings();

  await WebDavRequestCounter.initialize(engine: 'main');

  unawaited(
    DeviceDiagnosticsLogger.logOnce(
      engine: 'main',
      fetch: () async {
        try {
          final raw = await const MethodChannel(
            'com.shengwuji.app/app',
          ).invokeMethod('getDeviceDiagnostics');
          return raw is Map ? raw : null;
        } catch (_) {
          return null;
        }
      },
    ),
  );

  await RecognizerSingleton.preloadModelPath();

  final prefs = await SharedPreferences.getInstance();
  final themeId = prefs.getString('selected_theme');
  var initialTheme = await loadThemeById(themeId) ?? AppThemes.defaultTheme;
  if (initialTheme.isPro && !ProGate.isProActiveWithPrefs(prefs)) {
    log('Pro 主题「${initialTheme.name}」已失效（试用过期/未解锁），启动回退默认青');
    await prefs.setString('selected_theme', AppThemes.defaultTheme.id);
    initialTheme = AppThemes.defaultTheme;
    MainScaffold.showProExpireNotice = true;
  }
  AppRoot.themeNotifier.value = initialTheme;

  AppRoot.themeModeNotifier.value = parseThemeMode(
    prefs.getString(kThemeModePrefKey),
  );

  AppRoot.fontScaleNotifier.value = prefs.getDouble('font_size_scale') ?? 1.0;

  AppRoot.fontChoiceNotifier.value = parseAppFontChoice(
    prefs.getString(kAppFontPrefKey),
  );

  AppRoot.recordTabHidden = prefs.getBool(prefKeyRecordTabHidden) ?? false;
  AppRoot.listTabHidden = prefs.getBool(prefKeyListTabHidden) ?? false;

  runZonedGuarded(
    () {
      runApp(AppRoot());
    },
    (error, stack) {
      AppLogger.appLog('未捕获异常: $error\n$stack');
    },
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) {
        parent.print(zone, line);
        AppLogger.appLog(line);
      },
    ),
  );
}

class AppRoot extends StatelessWidget {
  static final ValueNotifier<AppThemeDefinition> themeNotifier =
      ValueNotifier<AppThemeDefinition>(AppThemes.defaultTheme);

  static final ValueNotifier<ThemeMode> themeModeNotifier =
      ValueNotifier<ThemeMode>(ThemeMode.system);

  static final ValueNotifier<double> fontScaleNotifier = ValueNotifier<double>(
    1.0,
  );

  static final ValueNotifier<AppFontChoice> fontChoiceNotifier =
      ValueNotifier<AppFontChoice>(kDefaultAppFontChoice);

  static bool recordTabHidden = false;
  static bool listTabHidden = false;

  const AppRoot({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeModeNotifier,
      builder: (context, themeMode, _) {
        return ValueListenableBuilder<AppThemeDefinition>(
          valueListenable: themeNotifier,
          builder: (context, themeDef, _) {
            return ValueListenableBuilder<double>(
              valueListenable: fontScaleNotifier,
              builder: (context, fontScale, _) {
                return ValueListenableBuilder<AppFontChoice>(
                  valueListenable: fontChoiceNotifier,
                  builder: (context, fontChoice, _) {
                    return MaterialApp(
                      title: '声物记',
                      theme: themeDef.toThemeData(font: fontChoice),
                      darkTheme: AppThemes.dark.toThemeData(font: fontChoice),
                      themeMode: themeMode,
                      locale: const Locale('zh', 'CN'),
                      supportedLocales: const [Locale('zh', 'CN')],
                      localizationsDelegates: const [
                        GlobalMaterialLocalizations.delegate,
                        GlobalWidgetsLocalizations.delegate,
                        GlobalCupertinoLocalizations.delegate,
                      ],
                      builder: (context, child) {
                        return MediaQuery(
                          data: MediaQuery.of(
                            context,
                          ).copyWith(textScaler: TextScaler.linear(fontScale)),
                          child: child!,
                        );
                      },
                      home: SplashScreen(
                        child: MainScaffold(
                          recordTabHidden: recordTabHidden,
                          listTabHidden: listTabHidden,
                        ),
                      ),
                      debugShowCheckedModeBanner: false,
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

class MainScaffold extends StatefulWidget {
  static bool showProExpireNotice = false;

  final bool recordTabHidden;

  final bool listTabHidden;

  final List<int> _tabStack;

  MainScaffold({
    super.key,
    this.recordTabHidden = false,
    this.listTabHidden = false,
  }) : _tabStack = visibleTabStack(
         recordTabHidden: recordTabHidden,
         listTabHidden: listTabHidden,
       );

  @override
  State<MainScaffold> createState() => _MainScaffoldState();
}

class _MainScaffoldState extends State<MainScaffold>
    with WidgetsBindingObserver {
  int _currentIndex = tabIndexRecord;
  final TextProcessor _processor = TextProcessor();
  final DbHelper _dbHelper = DbHelper();

  bool _showGlobalLoading = false;
  String? _loadingMessage;

  DateTime? _firstBackPressedTime;
  int _backButtonCount = 0;
  static const Duration _exitPromptTimeout = Duration(seconds: 2);

  static const _platform = MethodChannel('com.shengwuji.app/app');

  bool _hasHandledShortcutLaunch = false;

  bool _isAppBackgrounded = false;

  Timer? _backgroundReleaseTimer;

  Timer? _supplementExportTimer;

  int _backgroundReleasePostpones = 0;
  static const int _backgroundReleaseDelaySeconds = 8;
  static const int _backgroundReleaseMaxPostpones = 3;

  final AlarmRingingNotifier _alarmRinging = AlarmRingingNotifier();

  final GlobalKey<ListTabState> _listTabKey = GlobalKey<ListTabState>();
  final GlobalKey<RecordTabState> _recordTabKey = GlobalKey<RecordTabState>();
  final GlobalKey<DiaryTabState> _diaryTabKey = GlobalKey<DiaryTabState>();

  final GlobalKey<SettingsTabState> _settingsTabKey =
      GlobalKey<SettingsTabState>();

  final ValueNotifier<int> _recordBarTick = ValueNotifier<int>(0);
  final ValueNotifier<int> _listButtonTick = ValueNotifier<int>(0);
  final ValueNotifier<int> _diaryButtonTick = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _currentIndex = widget._tabStack.first;
    _processor.loadConfigs();

    if (MainScaffold.showProExpireNotice) {
      MainScaffold.showProExpireNotice = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Pro 试用已结束，已切回默认主题'),
            duration: Duration(seconds: 3),
          ),
        );
      });
    }

    WidgetsBinding.instance.addObserver(this);

    sm.ShortcutManager().initialize(_handleQuickRecord);

    unawaited(_alarmRinging.restoreOnce());

    DbHelper.onDiaryContentChanged = () {
      unawaited(DiaryMarkdownExporter.exportPending(silent: true));
    };
    unawaited(DiaryMarkdownExporter.exportPending(silent: true));

    DbHelper.onDiaryDeleted = (row, {required deleteLinkedCalendarEvent}) {
      unawaited(
        DiaryMarkdownExporter.onDiaryDeleted(
          row,
          deleteLinkedCalendarEvent: deleteLinkedCalendarEvent,
        ),
      );
    };
    DbHelper.onDiaryArchived = (id) {
      unawaited(DiaryMarkdownExporter.onDiaryArchived(id));
    };
    DbHelper.onDiaryUnarchived = (id) {
      unawaited(DiaryMarkdownExporter.onDiaryUnarchived(id));
    };
    unawaited(DiaryMarkdownExporter.processPending());

    unawaited(DiaryServerController.instance.autoStartIfEnabled());
    DiaryWebServer.instance.remoteMutationTick.addListener(
      _onRemoteDiaryMutation,
    );

    _platform.setMethodCallHandler((call) async {
      if (call.method == 'onShortcutLaunch') {
        final shortcutType = call.arguments as String;
        if (shortcutType == 'quick_record') {
          _handleQuickRecord();
        } else if (shortcutType == 'quick_text_note') {
          _handleQuickTextNote();
        } else if (shortcutType == 'grant_calendar') {
          _handleGrantCalendarPermission();
        } else if (shortcutType == 'open_diary') {
          _handleOpenDiaryPage();
        }
      } else if (call.method == 'onReceiveSharedText') {
        final args = call.arguments as Map<dynamic, dynamic>;
        final text = args['text'] as String;
        final source = args['source'] as String?;
        await _handleReceiveSharedText(text, source: source);
      } else if (call.method == 'showOverlay') {
        await _showFloatingOverlay(moveToBack: true);
      } else if (call.method == 'noteUnlockResult') {
        final args = call.arguments;
        final success = args is Map && args['success'] == true;
        final reason = args is Map ? (args['reason'] as String? ?? '') : '';
        await _diaryTabKey.currentState?.onNoteUnlockResult(success, reason);
      } else if (call.method == 'onAlarmRinging' ||
          call.method == 'onAlarmStopped') {
        _alarmRinging.handleNativeEvent(call.method);
      }
    });
  }

  @override
  void dispose() {
    DiaryWebServer.instance.remoteMutationTick.removeListener(
      _onRemoteDiaryMutation,
    );
    _backgroundReleaseTimer?.cancel();
    _supplementExportTimer?.cancel();
    _alarmRinging.dispose();
    _recordBarTick.dispose();
    _listButtonTick.dispose();
    _diaryButtonTick.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.inactive) {
      if (_hasHandledShortcutLaunch) {
        log('App进入后台，重置快捷方式防重复标志');
        _hasHandledShortcutLaunch = false;
      }
    }

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _isAppBackgrounded = true;
      _scheduleBackgroundRelease();
      final requestCounter = WebDavRequestCounter.instanceOrNull;
      if (requestCounter != null) unawaited(requestCounter.flush());
    } else if (state == AppLifecycleState.resumed) {
      _isAppBackgrounded = false;
      _backgroundReleaseTimer?.cancel();
      _backgroundReleaseTimer = null;
      _backgroundReleasePostpones = 0;
      unawaited(OnlineAsrUpgrade.instance.processPendingQueue());
      _supplementMarkdownExport();
    }
  }

  void _scheduleBackgroundRelease() {
    _backgroundReleaseTimer?.cancel();
    _backgroundReleaseTimer = Timer(
      const Duration(seconds: _backgroundReleaseDelaySeconds),
      _backgroundReleaseGuard,
    );
  }

  void _backgroundReleaseGuard() {
    _backgroundReleaseTimer = null;
    if (!_isAppBackgrounded) return;
    if (RecognitionActivity.inFlight) {
      if (_backgroundReleasePostpones < _backgroundReleaseMaxPostpones) {
        _backgroundReleasePostpones++;
        log(
          '[BackgroundRelease] 在途识别未完成，顺延第 $_backgroundReleasePostpones 轮（10s 后复查）',
        );
        _backgroundReleaseTimer = Timer(
          const Duration(seconds: 10),
          _backgroundReleaseGuard,
        );
      } else {
        log('[BackgroundRelease] 顺延达上限，本轮放弃释放（待下次退后台）');
      }
      return;
    }
    if (!RecognizerSingleton.instance.isReady) return;
    log(
      '[BackgroundRelease] App 退后台 ${_backgroundReleaseDelaySeconds}s，释放识别引擎内存',
    );
    RecognizerSingleton.instance.dispose();
  }

  void _popOverlaysToRoot() {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _handleQuickRecord() async {
    if (_hasHandledShortcutLaunch) {
      log('🔑 [QuickRecord] 防重复标志未重置，忽略重复调用');
      return;
    }
    _hasHandledShortcutLaunch = true;

    final diaryState = _diaryTabKey.currentState;
    log(
      '🔑 [QuickRecord] 触发: 当前tab=$_currentIndex, diaryState=${diaryState != null}, isListening=${diaryState?.isListening}',
    );

    if (diaryState != null && diaryState.isListening) {
      log('🔑 快捷录音：检测到正在录音，执行停止');
      diaryState.stopListening();
      return;
    }

    _currentIndex = tabIndexDiary;
    _popOverlaysToRoot();

    setState(() {});

    WidgetsBinding.instance.addPostFrameCallback((_) {
      log(
        '🔑 [QuickRecord] 切页后首帧: 显示下标=${widget._tabStack.indexOf(_currentIndex)}, 可见栈=${widget._tabStack}',
      );
    });

    if (diaryState != null) {
      await diaryState.refreshEngine();
      await diaryState.startListening(lockedMode: true);
    } else {
      log('🔑 [QuickRecord] ⚠️ diaryState 为 null：只切页未开录音');
    }
  }

  Future<void> _handleQuickTextNote() async {
    if (_hasHandledShortcutLaunch) {
      log('快捷方式已处理，忽略重复调用');
      return;
    }
    _hasHandledShortcutLaunch = true;

    _currentIndex = tabIndexDiary;
    _popOverlaysToRoot();
    setState(() {});

    final diaryState = _diaryTabKey.currentState;
    if (diaryState != null) {
      await diaryState.startNewTextNote();
    }
  }

  void _handleOpenDiaryPage() {
    log('📖 [Shortcut] 悬浮窗跳转随手记（日记页）');
    _popOverlaysToRoot();
    setState(() => _currentIndex = tabIndexDiary);
    Future.microtask(() {
      _diaryTabKey.currentState?.refreshEngine();
      _diaryTabKey.currentState?.refreshList();
      _supplementMarkdownExport();
    });
  }

  void _supplementMarkdownExport() {
    _supplementExportTimer?.cancel();
    _supplementExportTimer = Timer(const Duration(milliseconds: 500), () {
      _supplementExportTimer = null;
      unawaited(DiaryMarkdownExporter.exportPending(silent: true));
    });
  }

  void _onRemoteDiaryMutation() {
    log('💻 [WebServer] 电脑端修改了日记，刷新日记页列表');
    _diaryTabKey.currentState?.refreshList();
  }

  Future<void> _handleGrantCalendarPermission() async {
    log('🔑 [Permission] 主 App 被悬浮窗拉起：请求日历权限');
    final calendarStatus = await Permission.calendarFullAccess.request();
    await Permission.notification.request();
    if (!mounted) return;
    final granted = calendarStatus.isGranted;
    log('🔑 [Permission] 日历权限请求结果: $calendarStatus');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          granted ? '日历权限已授予，可在悬浮窗中添加日历提醒了' : '日历权限被拒绝，悬浮窗闹钟将无法添加日程',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _handleReceiveSharedText(String text, {String? source}) async {
    log(
      '📝 [Share] MainScaffold 收到分享, source="$source", source类型=${source.runtimeType}, text长度=${text.length}',
    );
    _currentIndex = tabIndexDiary;
    _popOverlaysToRoot();
    setState(() {});

    final diaryState = _diaryTabKey.currentState;
    if (diaryState == null) {
      log('📝 [Share] ⚠️ diaryState 为 null，分享文本无法保存');
      return;
    }
    await diaryState.saveSharedTextNote(text, source: source);
  }

  Future<void> _showFloatingOverlay({bool moveToBack = false}) async {
    try {
      if (!await FlutterOverlayWindow.isPermissionGranted()) {
        print('🔒 [Overlay] 悬浮窗权限未授予，请求权限');
        final granted = await FlutterOverlayWindow.requestPermission();
        if (granted != true) {
          print('❌ [Overlay] 用户拒绝悬浮窗权限');
          return;
        }
      }

      if (await FlutterOverlayWindow.isActive()) {
        print('🔄 [Overlay] 悬浮窗已存在，先关闭');
        await FlutterOverlayWindow.closeOverlay();
      }

      print('🪟 [Overlay] 显示悬浮窗把手');
      await FlutterOverlayWindow.showOverlay(
        alignment: OverlayAlignment.centerRight,
        positionGravity: PositionGravity.right,
        height: OverlayConstants.handleHeight,
        width: OverlayConstants.handleWidth,
        flag: OverlayFlag.defaultFlag,
        overlayTitle: '声物记悬浮窗',
        overlayContent: '点击边缘把手展开随手记',
        enableDrag: false,
      );

      if (moveToBack) {
        print('🔙 [Overlay] 调试模式：跳过 moveTaskToBack，主 App 留在前台');
      }
    } catch (e, stack) {
      print('❌ [Overlay] 显示悬浮窗失败: $e');
      log('❌ [Overlay] 显示悬浮窗失败:', e, stack);
    }
  }

  void showGlobalLoading({String? message}) {
    setState(() {
      _showGlobalLoading = true;
      _loadingMessage = message;
    });
  }

  void hideGlobalLoading() {
    setState(() {
      _showGlobalLoading = false;
      _loadingMessage = null;
    });
  }

  Future<void> _checkColdStartShortcut() async {
    final launched = await sm.ShortcutManager().checkAndClearShortcutLaunch();
    if (launched) {
      await Future.delayed(const Duration(milliseconds: 300));
      await _handleQuickRecord();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final shouldPop = await _handleBackButtonPressed();
        if (shouldPop) {
          try {
            await _platform.invokeMethod('moveTaskToBack');
          } catch (e) {
            SystemNavigator.pop();
          }
        }
      },
      child: Stack(
        children: [
          Scaffold(
            resizeToAvoidBottomInset: true,
            body: IndexedStack(
              index: widget._tabStack.indexOf(_currentIndex),
              children: [
                for (final semantic in widget._tabStack)
                  _buildTabPage(semantic),
              ],
            ),
            bottomNavigationBar: AppThemeExtension.of(context).isNeumorphic
                ? _buildNeuBottomNav()
                : Theme(
                    data: Theme.of(context).copyWith(
                      splashColor: Colors.transparent,
                      highlightColor: Colors.transparent,
                    ),
                    child: BottomNavigationBar(
                      currentIndex: widget._tabStack.indexOf(_currentIndex),
                      backgroundColor: ext.cardBackground,
                      type: BottomNavigationBarType.fixed,
                      onTap: _onNavTap,
                      selectedItemColor: ext.primary,
                      unselectedItemColor: ext.textHint,
                      items: [
                        for (final semantic in widget._tabStack)
                          _navItem(semantic),
                      ],
                    ),
                  ),
          ),
          if (_currentIndex == 2)
            ValueListenableBuilder<int>(
              valueListenable: _diaryButtonTick,
              builder: (context, _, _) {
                final state = _diaryTabKey.currentState;
                if (state == null) return const SizedBox.shrink();
                return DiaryFloatingButton(
                  modelAvailable: RecognizerSingleton.hasModel,
                  isReady: state.isReady,
                  isListening: state.isListening,
                  isProcessing: state.isProcessing,
                  isLockedRecording: state.isLockedRecording,
                  isSilenceCountdown: state.isSilenceCountdown,
                  statusText: state.statusText,
                  onStartListening: () => state.startListening(),
                  onStopListening: state.stopListening,
                  onNewTextNote: () => state.startNewTextNote(),
                );
              },
            ),
          if (_currentIndex == 1)
            ValueListenableBuilder<int>(
              valueListenable: _listButtonTick,
              builder: (context, _, _) => _buildFloatingListButton(),
            ),
          if (_currentIndex == 0)
            ValueListenableBuilder<int>(
              valueListenable: _recordBarTick,
              builder: (context, _, _) => _buildRecordBottomBar(),
            ),
          ListenableBuilder(
            listenable: _alarmRinging,
            builder: (context, _) => _alarmRinging.ringing
                ? _buildAlarmRingingBanner()
                : const SizedBox.shrink(),
          ),
          if (_showGlobalLoading) BlurLoadingOverlay(message: _loadingMessage),
        ],
      ),
    );
  }

  void _onNavTap(int displayIndex) {
    final semantic = widget._tabStack[displayIndex];
    setState(() {
      _currentIndex = semantic;
    });

    Future.microtask(() {
      if (semantic == tabIndexRecord) {
        _recordTabKey.currentState?.initializeIfNeeded();
      }
      if (semantic == tabIndexList) {
        _listTabKey.currentState?.refreshItems();
      }
      if (semantic == tabIndexDiary) {
        _diaryTabKey.currentState?.refreshEngine();
        _diaryTabKey.currentState?.refreshList();
        _supplementMarkdownExport();
      }
      if (semantic == tabIndexSettings) {
        _settingsTabKey.currentState?.refreshCloudSyncSummary();
      }
    });
  }

  Widget _buildNeuBottomNav() {
    final ext = AppThemeExtension.of(context);
    final displayIndex = widget._tabStack.indexOf(_currentIndex);
    return Container(
      color: ext.cardBackground,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: [
              for (var i = 0; i < widget._tabStack.length; i++)
                Expanded(
                  child: _buildNeuNavItem(
                    widget._tabStack[i],
                    selected: i == displayIndex,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNeuNavItem(int semantic, {required bool selected}) {
    final ext = AppThemeExtension.of(context);
    final item = _navItem(semantic);
    final color = selected ? ext.primaryDark : ext.textHint;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _onNavTap(widget._tabStack.indexOf(semantic)),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 44,
            height: 28,
            child: selected
                ? NeuInset(
                    radius: 14,
                    child: Center(
                      child: Icon(
                        _navIconData(semantic),
                        color: color,
                        size: 20,
                      ),
                    ),
                  )
                : Center(
                    child: Icon(_navIconData(semantic), color: color, size: 20),
                  ),
          ),
          const SizedBox(height: 3),
          Text(
            item.label!,
            style: TextStyle(
              fontSize: 10.5,
              color: color,
              fontWeight: selected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }

  IconData _navIconData(int semantic) => switch (semantic) {
    tabIndexRecord => Icons.mic,
    tabIndexList => Icons.search,
    tabIndexDiary => Icons.book,
    tabIndexSettings => Icons.settings,
    _ => throw ArgumentError('未知的 Tab 语义索引: $semantic'),
  };

  BottomNavigationBarItem _navItem(int semantic) => switch (semantic) {
    tabIndexRecord => const BottomNavigationBarItem(
      icon: Icon(Icons.mic),
      label: "存物品",
    ),
    tabIndexList => const BottomNavigationBarItem(
      icon: Icon(Icons.search),
      label: "查物品",
    ),
    tabIndexDiary => const BottomNavigationBarItem(
      icon: Icon(Icons.book),
      label: "随手记",
    ),
    tabIndexSettings => const BottomNavigationBarItem(
      icon: Icon(Icons.settings),
      label: "设置",
    ),
    _ => throw ArgumentError('未知的 Tab 语义索引: $semantic'),
  };

  Widget _buildTabPage(int semantic) {
    switch (semantic) {
      case tabIndexRecord:
        return RecordTab(
          key: _recordTabKey,
          processor: _processor,
          dbHelper: _dbHelper,
          onLoadingChanged: (show, {message}) {
            if (show) {
              showGlobalLoading(message: message);
            } else {
              hideGlobalLoading();
            }
          },
          onStateChanged: () => _recordBarTick.value++,
        );
      case tabIndexList:
        return ListTab(
          key: _listTabKey,
          dbHelper: _dbHelper,
          onStateChanged: () => _listButtonTick.value++,
        );
      case tabIndexDiary:
        return DiaryTab(
          key: _diaryTabKey,
          dbHelper: _dbHelper,
          processor: _processor,
          onStateChanged: () => _diaryButtonTick.value++,
          onLoadingChanged: (show, {message}) {
            if (show) {
              showGlobalLoading(message: message);
            } else {
              hideGlobalLoading();
            }
          },
          onJumpToSearch: (keyword) {
            if (widget.listTabHidden) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('查物品页已隐藏，可在「设置 → 功能页面」中开启'),
                  duration: Duration(seconds: 2),
                ),
              );
              return;
            }
            setState(() => _currentIndex = tabIndexList);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _listTabKey.currentState?.setSearchQuery(keyword);
            });
          },
        );
      case tabIndexSettings:
        return SettingsTab(
          key: _settingsTabKey,
          processor: _processor,
          dbHelper: _dbHelper,
        );
      default:
        throw ArgumentError('未知的 Tab 语义索引: $semantic');
    }
  }

  Widget _buildAlarmRingingBanner() {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        child: Material(
          color: Colors.redAccent,
          elevation: 4,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.alarm, color: Colors.white),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '闹钟响铃中...',
                    style: TextStyle(color: Colors.white, fontSize: 16),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    try {
                      await _platform.invokeMethod('stopAlarmRingtone');
                    } catch (e) {
                      log('⚠️ 停止闹钟失败: $e');
                    }
                    _alarmRinging.markStopped();
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: Colors.red.shade700,
                  ),
                  child: const Text('停止'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFloatingListButton() {
    final state = _listTabKey.currentState;
    if (state == null) return const SizedBox.shrink();

    final ext = AppThemeExtension.of(context);

    final bool isNeu = ext.isNeumorphic;
    Color btnColor = ext.fabReady;
    Widget btnChild = Icon(
      Icons.mic,
      color: isNeu ? ext.primary : ext.fabContentColor,
      size: 46,
    );

    if (!state.isReady && !RecognizerSingleton.hasModel) {
      btnColor = ext.fabDisabled;
      btnChild = Icon(
        Icons.mic,
        color: isNeu ? ext.textHint : ext.fabContentColor,
        size: 46,
      );
    } else if (state.isListening) {
      btnColor = ext.fabRecording;
      btnChild = Icon(
        Icons.fiber_manual_record,
        color: isNeu ? ext.fabRecording : ext.fabContentColor,
        size: 46,
      );
    } else if (state.isProcessing) {
      btnColor = ext.fabProcessing;
      btnChild = SizedBox(
        width: 40,
        height: 40,
        child: CircularProgressIndicator(
          color: isNeu ? ext.fabProcessing : ext.fabContentColor,
          strokeWidth: 3,
        ),
      );
    }

    String statusText = '';
    if (state.isListening) {
      statusText = '松开停止';
    } else if (state.isProcessing) {
      statusText = '识别中...';
    }

    return Positioned(
      left: 0,
      right: 0,
      bottom: 90,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onLongPressStart: (_) {
              if (state.isProcessing) return;
              state.startVoiceSearch();
            },
            onLongPressEnd: (_) {
              if (state.isProcessing) return;
              state.stopVoiceSearch();
            },
            child: isNeu
                ? NeuVoiceFab(size: 94, child: btnChild)
                : AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 94,
                    height: 94,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: btnColor,
                      boxShadow: ext.fabClayShadow,
                    ),
                    child: Center(child: btnChild),
                  ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 22,
            child: Center(
              child: Text(
                statusText,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.fontFamily,
                  fontSize: 16,
                  color: ext.textHint,
                  fontWeight: FontWeight.w500,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecordBottomBar() {
    final state = _recordTabKey.currentState;
    if (state == null) return const SizedBox.shrink();
    if (state.isMoveMode) return const SizedBox.shrink();

    final ext = AppThemeExtension.of(context);

    final bool isNeu = ext.isNeumorphic;
    Color btnColor = ext.fabReady;
    Widget btnChild = Icon(
      Icons.mic,
      color: isNeu ? ext.primary : ext.fabContentColor,
      size: 55,
    );

    if (!state.isReady && !RecognizerSingleton.hasModel) {
      btnColor = ext.fabDisabled;
      btnChild = Icon(
        Icons.mic,
        color: isNeu ? ext.textHint : ext.fabContentColor,
        size: 55,
      );
    } else if (state.isListening) {
      btnColor = ext.fabRecording;
      btnChild = Icon(
        Icons.fiber_manual_record,
        color: isNeu ? ext.fabRecording : ext.fabContentColor,
        size: 55,
      );
    } else if (state.isProcessing) {
      btnColor = ext.fabProcessing;
      btnChild = SizedBox(
        width: 45,
        height: 45,
        child: CircularProgressIndicator(
          color: isNeu ? ext.fabProcessing : ext.fabContentColor,
          strokeWidth: 3,
        ),
      );
    }

    return Positioned(
      left: 0,
      right: 0,
      bottom: 155,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 22,
                child: Center(
                  child: Text(
                    state.statusText,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: ext.textSecondary,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  GestureDetector(
                    onLongPressStart: (_) => state.startListening(),
                    onLongPressEnd: (_) => state.stopListening(),
                    child: ext.isNeumorphic
                        ? NeuVoiceFab(size: 100, child: btnChild)
                        : AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              boxShadow: ext.fabClayShadow,
                            ),
                            child: CircleAvatar(
                              radius: 50,
                              backgroundColor: btnColor,
                              child: btnChild,
                            ),
                          ),
                  ),
                  SizedBox(
                    width: 140,
                    height: 100,
                    child: AppThemeExtension.of(context).isNeumorphic
                        ? NeuPressable(
                            onTap: state.saveData,
                            radius: 18,
                            child: Center(
                              child: Text(
                                "确认保存",
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: AppThemeExtension.of(context).primary,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ),
                          )
                        : ElevatedButton(
                            onPressed: state.saveData,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: ext.primary,
                              foregroundColor: ext.fabContentColor,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            child: const Text(
                              "确认保存",
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<bool> _handleBackButtonPressed() async {
    final now = DateTime.now();

    if (_backButtonCount == 0) {
      _backButtonCount = 1;
      _firstBackPressedTime = now;

      _showExitPrompt();

      await Future.delayed(_exitPromptTimeout);
      if (_backButtonCount == 1) {
        _resetExitState();
      }
    } else {
      if (_firstBackPressedTime != null &&
          now.difference(_firstBackPressedTime!) < _exitPromptTimeout) {
        return true;
      } else {
        _resetExitState();
        return await _handleBackButtonPressed();
      }
    }

    return false;
  }

  void _resetExitState() {
    if (!mounted) return;
    setState(() {
      _backButtonCount = 0;
      _firstBackPressedTime = null;
    });
  }

  void _showExitPrompt() {
    final ext = AppThemeExtension.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(Icons.info_outline, color: ext.scaffoldBackground, size: 16),
            const SizedBox(width: 8),
            Text(
              '再按一次退出应用',
              style: TextStyle(fontSize: 12, color: ext.scaffoldBackground),
            ),
          ],
        ),
        duration: _exitPromptTimeout,
        backgroundColor: ext.textPrimary,
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(
          90,
          90,
          90,
          MediaQuery.of(context).padding.bottom + 180,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}
