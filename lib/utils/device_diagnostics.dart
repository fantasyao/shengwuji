import 'package:shengwuji_app/app_logger.dart';

class DeviceDiagnosticsLogger {
  static bool _logged = false;

  static List<String> formatDeviceDiagnostics(
    Map<dynamic, dynamic> info, {
    required String engine,
  }) {
    String str(String key) => info[key]?.toString() ?? '?';
    final abis = info['abis'] is List ? (info['abis'] as List).join(',') : '?';
    final density = info['density'] is num
        ? (info['density'] as num).toStringAsFixed(2)
        : '?';
    final refreshRate = info['refreshRate'] is num
        ? (info['refreshRate'] as num).toStringAsFixed(1)
        : '?';
    final miui = str('miuiVersion');
    final navMode = switch (info['navigationMode']) {
      2 => '手势导航(2)',
      1 => '两键(1)',
      0 => '三键(0)',
      final other => '未知($other)',
    };
    final a11yRaw = str('enabledAccessibilityServices');
    final a11yList = a11yRaw.isEmpty
        ? '（无）'
        : a11yRaw.split(':').map((c) => c.split('/').first).toSet().join(', ');
    return [
      '📱 [设备诊断/$engine] ${str('manufacturer')} ${str('brand')} '
          '${str('model')} (device=${str('device')}, hw=${str('hardware')})',
      '📱 [设备诊断/$engine] Android ${str('androidRelease')} '
          '(SDK ${str('sdkInt')}), display=${str('displayId')}'
          '${miui.isEmpty ? '' : ', MIUI=$miui'}',
      '📱 [设备诊断/$engine] 屏幕 ${str('screenWidthPx')}x'
          '${str('screenHeightPx')}px @${str('densityDpi')}dpi(x$density), '
          '刷新率=${refreshRate}Hz, ABI=[$abis]',
      '📱 [设备诊断/$engine] 导航=$navMode, '
          '悬浮窗权限=${str('canDrawOverlays')}, 麦克风=${str('micGranted')}, '
          '通知=${str('notifGranted')}',
      '📱 [设备诊断/$engine] 已启用无障碍服务: $a11yList',
    ];
  }

  static Future<void> logOnce({
    required String engine,
    required Future<Map<dynamic, dynamic>?> Function() fetch,
  }) async {
    if (_logged) return;
    _logged = true;
    try {
      final info = await fetch();
      if (info == null) {
        log('⚠️ [设备诊断/$engine] 原生返回空，本次不记录');
        return;
      }
      for (final line in formatDeviceDiagnostics(info, engine: engine)) {
        log(line);
      }
    } catch (e) {
      log('⚠️ [设备诊断/$engine] 读取失败: $e');
    }
  }
}
