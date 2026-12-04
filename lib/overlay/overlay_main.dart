import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

import 'overlay_app.dart';
import '../app_logger.dart';
import '../db_helper.dart';
import '../sync/webdav_request_counter.dart';
import '../utils/calendar_event_actions.dart';
import '../utils/diary_markdown_export.dart';

@pragma('vm:entry-point')
void overlayMain() async {
  AppLogger.setEngine('overlay');
  WidgetsFlutterBinding.ensureInitialized();
  sherpa_onnx.initBindings();
  await WebDavRequestCounter.initialize(engine: 'overlay');
  CalendarEventActions.channelName = 'com.shengwuji.app/accessibility_overlay';
  SafExtAccess.channelName = 'com.shengwuji.app/accessibility_overlay';
  DiaryMarkdownExporter.crossEnginePrefs = true;
  DbHelper.onDiaryContentChanged = () {
    unawaited(DiaryMarkdownExporter.exportPending(silent: true));
  };
  print('🚀 [overlayMain] 悬浮窗引擎已启动');
  runApp(const OverlayApp());
}
