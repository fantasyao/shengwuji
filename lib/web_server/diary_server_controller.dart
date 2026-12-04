import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_logger.dart';
import 'diary_web_server.dart';

class DiaryServerController {
  DiaryServerController({DiaryWebServer? server})
    : _server = server ?? DiaryWebServer.instance;

  static final DiaryServerController instance = DiaryServerController();

  static const String enabledPrefKey = 'diary_web_server_enabled';

  static const MethodChannel _platform = MethodChannel('com.shengwuji.app/app');

  final DiaryWebServer _server;

  final ValueNotifier<DiaryServerStatus> status = ValueNotifier(
    const DiaryServerStatus(),
  );

  bool _starting = false;

  bool get isRunning => _server.isRunning;

  Future<void> start() async {
    if (_starting) return;
    _starting = true;
    status.value = const DiaryServerStatus(phase: DiaryServerPhase.starting);
    log('💻 [WebServer] 开启电脑访问服务');

    try {
      await _platform.invokeMethod<bool>('startDiaryServerService');
    } catch (e) {
      log('💻 [WebServer] ⚠️ 前台服务拉起失败（服务仍将启动）: $e');
    }

    try {
      final fgsAck = await _platform.invokeMethod<bool>(
        'startDiaryServerService',
      );
      log('💻 [WebServer] 前台保活服务指令已发（ack=$fgsAck）');
    } catch (e) {
      log('💻 [WebServer] ⚠️ 前台服务拉起失败（服务仍将启动）: $e');
    }

    final result = await _server.start();
    log('💻 [WebServer] HTTP 启动结果: ${result.status} — ${result.userMessage}');
    if (!result.isSuccess) {
      await _stopForegroundService();
      status.value = DiaryServerStatus(
        phase: DiaryServerPhase.error,
        message: result.userMessage,
      );
      _starting = false;
      return;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(enabledPrefKey, true);
    } catch (e) {
      log('💻 [WebServer] ⚠️ 开关持久化失败（不影响本次运行）: $e');
    }

    status.value = const DiaryServerStatus(phase: DiaryServerPhase.running);
    _starting = false;
  }

  Future<void> stop() async {
    log('💻 [WebServer] 关闭电脑访问服务');
    await _server.stop();
    await _stopForegroundService();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(enabledPrefKey, false);
    } catch (_) {}
    status.value = const DiaryServerStatus(phase: DiaryServerPhase.idle);
  }

  Future<void> _stopForegroundService() async {
    try {
      await _platform.invokeMethod<bool>('stopDiaryServerService');
    } catch (e) {
      log('💻 [WebServer] ⚠️ 前台服务停止失败: $e');
    }
  }

  Future<void> autoStartIfEnabled({
    Duration delay = const Duration(milliseconds: 1500),
  }) async {
    bool enabled = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled = prefs.getBool(enabledPrefKey) ?? false;
    } catch (e) {
      log('💻 [WebServer] 读取服务开关失败，跳过自动恢复: $e');
      return;
    }
    if (!enabled) return;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (isRunning || _starting) return;
    log('💻 [WebServer] 上次开启过电脑访问服务，自动恢复');
    await start();
  }

  static Future<List<String>> lanAddresses() async {
    final result = <String>[];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
      for (final itf in interfaces) {
        for (final addr in itf.addresses) {
          result.add(addr.address);
        }
      }
    } catch (e) {
      log('💻 [WebServer] 获取局域网地址失败: $e');
    }
    int rank(String ip) {
      if (ip.startsWith('192.168.')) return 0;
      if (ip.startsWith('10.')) return 1;
      if (ip.startsWith('172.')) return 2;
      return 3;
    }

    result.sort((a, b) => rank(a).compareTo(rank(b)));
    return result;
  }
}

enum DiaryServerPhase { idle, starting, running, error }

class DiaryServerStatus {
  const DiaryServerStatus({this.phase = DiaryServerPhase.idle, this.message});

  final DiaryServerPhase phase;

  final String? message;
}
