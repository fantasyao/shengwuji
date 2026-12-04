import '../app_logger.dart';
import 'package:flutter/services.dart';

class IconPack {
  final String id;
  final String name;
  final int backgroundColor;
  final int foregroundColor;
  final bool isPro;
  const IconPack({
    required this.id,
    required this.name,
    required this.backgroundColor,
    required this.foregroundColor,
    this.isPro = false,
  });
}

class IconPacks {
  static const defaultPack = IconPack(
    id: 'default',
    name: '默认',
    backgroundColor: 0xFF2C3E50,
    foregroundColor: 0xFFFFFFFF,
  );
  static const warm = IconPack(
    id: 'warm',
    name: '暖橙',
    backgroundColor: 0xFFE65100,
    foregroundColor: 0xFFFFFFFF,
  );
  static const festive = IconPack(
    id: 'festive',
    name: '节日红',
    backgroundColor: 0xFFC62828,
    foregroundColor: 0xFFFFFFFF,
    isPro: true,
  );
  static const minimal = IconPack(
    id: 'minimal',
    name: '极简白',
    backgroundColor: 0xFFFAFAFA,
    foregroundColor: 0xFF2C3E50,
    isPro: true,
  );

  static const all = [defaultPack, warm, festive, minimal];

  static IconPack? findById(String? id) {
    if (id == null) return null;
    for (final p in all) {
      if (p.id == id) return p;
    }
    return null;
  }
}

class IconPackSwitcher {
  static const _channel = MethodChannel('com.shengwuji.app/app');

  static Future<bool> switchTo(String packId) async {
    try {
      final r = await _channel.invokeMethod<bool>('setIconPack', {
        'packId': packId,
      });
      return r ?? false;
    } on PlatformException catch (e) {
      log('❌ [IconPackSwitcher] 切换失败: ${e.message}');
      return false;
    }
  }

  static Future<String> getCurrentPackId() async {
    try {
      return await _channel.invokeMethod<String>('getCurrentIconPack') ??
          'default';
    } on PlatformException catch (e) {
      log('❌ [IconPackSwitcher] 查询失败: ${e.message}');
      return 'default';
    }
  }
}
