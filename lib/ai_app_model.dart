import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class AIApp {
  final String id;
  final String name;
  final String packageName;
  final String scheme;
  final String url;
  final String icon;

  const AIApp({
    required this.id,
    required this.name,
    required this.packageName,
    this.scheme = '',
    this.url = '',
    this.icon = '📱',
  });

  static const List<AIApp> allApps = [
    AIApp(
      id: 'chatgpt',
      name: 'ChatGPT',
      packageName: 'com.openai.chatgpt',
      scheme: 'chatgpt://new-chat',
      url: 'https://chat.openai.com/',
      icon: '🤖',
    ),
    AIApp(
      id: 'deepseek',
      name: 'DeepSeek',
      packageName: 'com.deepseek.chat',
      scheme: 'deepseek://chat',
      url: 'https://chat.deepseek.com/',
      icon: '🧠',
    ),
    AIApp(
      id: 'kimi',
      name: 'Kimi',
      packageName: 'com.moonshot.kimichat',
      scheme: 'kimi://chat',
      url: 'https://kimi.moonshot.cn/',
      icon: '🌙',
    ),
    AIApp(
      id: 'wechat',
      name: '微信',
      packageName: 'com.tencent.mm',
      scheme: 'weixin://',
      url: 'https://weixin.qq.com/',
      icon: '💬',
    ),
  ];

  static AIApp? findById(String id) {
    try {
      return allApps.firstWhere((app) => app.id == id);
    } catch (e) {
      return null;
    }
  }

  static AIApp get defaultApp => allApps[0];

  static const int maxCustomApps = 3;
  static const String customAppsPrefsKey = 'custom_ai_apps';

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'packageName': packageName,
  };

  factory AIApp.fromJson(Map<String, dynamic> json) => AIApp(
    id: json['id'] as String,
    name: json['name'] as String,
    packageName: json['packageName'] as String,
  );

  static Future<List<AIApp>> loadCustomApps() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(customAppsPrefsKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      final apps = <AIApp>[];
      for (final e in list) {
        if (e is! Map) continue;
        try {
          apps.add(AIApp.fromJson(e.cast<String, dynamic>()));
        } catch (_) {}
      }
      return apps;
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveCustomApps(List<AIApp> apps) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      customAppsPrefsKey,
      jsonEncode(apps.map((a) => a.toJson()).toList()),
    );
  }

  static Future<String?> addCustomApp(String name, String packageName) async {
    if (allApps.any((a) => a.packageName == packageName)) {
      return '「$name」已在应用列表中';
    }
    final custom = await loadCustomApps();
    if (custom.any((a) => a.packageName == packageName)) {
      return '「$name」已添加过';
    }
    if (custom.length >= maxCustomApps) {
      return '最多添加 $maxCustomApps 个应用';
    }
    custom.add(
      AIApp(id: 'custom_$packageName', name: name, packageName: packageName),
    );
    await saveCustomApps(custom);
    return null;
  }

  static Future<void> removeCustomApp(AIApp app) async {
    final custom = await loadCustomApps();
    custom.removeWhere((a) => a.packageName == app.packageName);
    await saveCustomApps(custom);
  }

  static Future<AIApp?> resolveAppById(String id) async {
    final builtin = findById(id);
    if (builtin != null) return builtin;
    if (!id.startsWith('custom_')) return null;
    final custom = await loadCustomApps();
    try {
      return custom.firstWhere((app) => app.id == id);
    } catch (e) {
      return null;
    }
  }
}
