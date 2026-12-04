import 'package:flutter/services.dart';

class AccessibilityOverlay {
  static const MethodChannel _channel = MethodChannel(
    'com.shengwuji.app/accessibility_overlay',
  );

  static const MethodChannel channel = _channel;

  static Future<void> resizeOverlay(
    int width,
    int height, {
    bool enableDrag = false,
  }) async {
    await _channel.invokeMethod('resizeOverlay', {
      'width': width,
      'height': height,
      'enableDrag': enableDrag,
    });
  }

  static Future<void> updateFlag(String flag) async {
    await _channel.invokeMethod('updateFlag', {'flag': flag});
  }

  static Future<void> closeOverlay() async {
    await _channel.invokeMethod('closeOverlay');
  }

  static Future<Map<dynamic, dynamic>?> getDeviceDiagnostics() async {
    try {
      final raw = await _channel.invokeMethod('getDeviceDiagnostics');
      return raw is Map ? raw : null;
    } catch (_) {
      return null;
    }
  }

  static void setupNativeChannel({
    required VoidCallback onExpand,
    required VoidCallback onReset,
    required void Function(bool hiddenReveal, bool ptt) onStartVoiceMemo,
    required VoidCallback onStopVoiceMemo,
    VoidCallback? onNewNote,
    void Function(bool ephemeral)? onSaveClipboardNote,
    void Function(String text, bool ephemeral)? onSaveSharedNote,
    VoidCallback? onShowProLockedHint,
    VoidCallback? onRelockNotes,
    void Function(bool success)? onNoteUnlockResult,
    VoidCallback? onScreenAutoHide,
  }) {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'expand':
          onExpand();
        case 'reset':
          onReset();
        case 'startVoiceMemo':
          final args = call.arguments;
          onStartVoiceMemo(
            args is Map && args['hiddenReveal'] == true,
            args is Map && args['ptt'] == true,
          );
        case 'stopVoiceMemo':
          onStopVoiceMemo();
        case 'newNote':
          onNewNote?.call();
        case 'saveClipboardNote':
          final args = call.arguments;
          onSaveClipboardNote?.call(args is Map && args['ephemeral'] == true);
        case 'saveSharedNote':
          final args = call.arguments;
          final rawText = args is Map ? args['text'] : null;
          onSaveSharedNote?.call(
            rawText is String ? rawText : '',
            args is Map && args['ephemeral'] == true,
          );
        case 'showProLockedHint':
          onShowProLockedHint?.call();
        case 'relockNotes':
          onRelockNotes?.call();
        case 'noteUnlockResult':
          final args = call.arguments;
          onNoteUnlockResult?.call(args is Map && args['success'] == true);
        case 'screenAutoHide':
          onScreenAutoHide?.call();
      }
      return null;
    });
  }

  static Future<void> startVoiceMemo() async {
    await _channel.invokeMethod('startVoiceMemo');
  }

  static Future<void> notifyDartReady() async {
    await _channel.invokeMethod('dartReady');
  }

  static Future<void> voiceMemoStarted() async {
    await _channel.invokeMethod('voiceMemoStarted');
  }

  static Future<void> voiceMemoUiReady() async {
    await _channel.invokeMethod('voiceMemoUiReady');
  }

  static Future<void> voiceMemoStopped() async {
    await _channel.invokeMethod('voiceMemoStopped');
  }

  static Future<void> voiceMemoFailed(String reason) async {
    await _channel.invokeMethod('voiceMemoFailed', {'reason': reason});
  }

  static Future<void> voiceMemoFinished() async {
    await _channel.invokeMethod('voiceMemoFinished');
  }

  static Future<void> performHaptic(String type) async {
    await _channel.invokeMethod('performHaptic', {'type': type});
  }

  static Future<void> shareText(String text) async {
    await _channel.invokeMethod('shareText', {'text': text});
  }

  static Future<bool> launchApp({
    required String name,
    required String packageName,
    required String scheme,
    required String url,
  }) async {
    final ok = await _channel.invokeMethod('launchApp', {
      'name': name,
      'packageName': packageName,
      'scheme': scheme,
      'url': url,
    });
    return ok == true;
  }

  static Future<bool> openUrl({
    required String url,
    String packageName = '',
  }) async {
    final ok = await _channel.invokeMethod('openUrl', {
      'url': url,
      'packageName': packageName,
    });
    return ok == true;
  }

  static Future<bool> openDiaryPage() async {
    final ok = await _channel.invokeMethod('openDiaryPage');
    return ok == true;
  }

  static Future<bool> copyText(String text) async {
    final ok = await _channel.invokeMethod('copyText', {'text': text});
    return ok == true;
  }

  static Future<String?> readClipboard() async {
    try {
      final raw = await _channel.invokeMethod('readClipboard');
      return raw is String ? raw : null;
    } catch (e) {
      print('❌ [AccessibilityOverlay] 读取剪贴板失败: $e');
      return null;
    }
  }

  static Future<void> clipboardNoteDone() async {
    try {
      await _channel.invokeMethod('clipboardNoteDone');
    } catch (e) {
      print('⚠️ [AccessibilityOverlay] 剪贴板笔记回执失败: $e');
    }
  }

  static Future<void> sharedNoteDone() async {
    try {
      await _channel.invokeMethod('sharedNoteDone');
    } catch (e) {
      print('⚠️ [AccessibilityOverlay] 分享落库回执失败: $e');
    }
  }

  static Future<Map<dynamic, dynamic>?> captureScreenshot(String path) async {
    try {
      final raw = await _channel.invokeMethod('captureScreenshot', {
        'path': path,
      });
      return raw is Map ? raw : null;
    } catch (e) {
      print('❌ [AccessibilityOverlay] 调用截图通道失败: $e');
      return null;
    }
  }

  static Future<void> showToast(String text) async {
    try {
      await _channel.invokeMethod('showToast', {'text': text});
    } catch (e) {
      print('⚠️ [AccessibilityOverlay] 原生 Toast 失败: $e');
    }
  }

  static Future<void> vibrateTick() async {
    await _channel.invokeMethod('vibrateTick');
  }

  static Future<bool> requestUnlockAuth() async {
    return await _channel.invokeMethod('requestUnlockAuth') == true;
  }

  static Future<bool> isDeviceSecure() async {
    try {
      return await _channel.invokeMethod('isDeviceSecure') == true;
    } catch (e) {
      print('❌ [AccessibilityOverlay] 查询锁屏凭据失败: $e');
      return false;
    }
  }

  static Future<bool> openSecuritySettings() async {
    try {
      return await _channel.invokeMethod('openSecuritySettings') == true;
    } catch (e) {
      print('❌ [AccessibilityOverlay] 拉起安全设置页失败: $e');
      return false;
    }
  }

  static Future<void> beginHandleDrag() async {
    await _channel.invokeMethod('beginHandleDrag');
  }

  static Future<void> dragHandle(double dy) async {
    await _channel.invokeMethod('dragHandle', {'dy': dy});
  }

  static Future<void> endHandleDrag() async {
    await _channel.invokeMethod('endHandleDrag');
  }

  static Future<void> muteMedia() async {
    await _channel.invokeMethod('muteMedia');
  }

  static Future<void> restoreMedia() async {
    await _channel.invokeMethod('restoreMedia');
  }

  static Future<({bool calendar, bool notification})?>
  checkAlarmPermissions() async {
    try {
      final raw = await _channel.invokeMethod('checkAlarmPermissions');
      if (raw is Map) {
        return (
          calendar: raw['calendar'] == true,
          notification: raw['notification'] == true,
        );
      }
      return null;
    } catch (e) {
      print('⏰ [AccessibilityOverlay] checkAlarmPermissions 失败: $e');
      return null;
    }
  }

  static Future<void> requestCalendarPermission() async {
    await _channel.invokeMethod('requestCalendarPermission');
  }

  static Future<({String code, int? eventId})> addCalendarEvent({
    required DateTime time,
    required String title,
    required bool enableAlarm,
  }) async {
    final raw = await _channel.invokeMethod('addCalendarEvent', {
      'timestamp': time.millisecondsSinceEpoch,
      'title': title,
      'enableAlarm': enableAlarm,
    });
    if (raw is Map) {
      return (
        code: raw['code'] is String ? raw['code'] as String : 'write_failed',
        eventId: raw['eventId'] is int ? raw['eventId'] as int : null,
      );
    }
    return (code: 'write_failed', eventId: null);
  }
}
