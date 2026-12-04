import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'diary_sync_bridge.dart';

class DiaryTag {
  DiaryTag._();

  static const String urgent = 'urgent';

  static const String star = 'star';

  static const String idea = 'idea';

  static const String task = 'task';

  static const List<String> tagIds = <String>[urgent, star, idea, task];

  static const String filterNormal = '__untagged__';

  static const Color normalColor = Color(0xFF6F9AF0);

  static DiaryTagStyle? styleOf(String? tag) =>
      isValid(tag) ? DiaryTagStyles.config.styleOf(tag!) : null;

  static Color? colorOf(String? tag) =>
      tag == filterNormal ? normalColor : (styleOf(tag)?.color);

  static IconData? iconOf(String? tag) => styleOf(tag)?.icon;

  static bool isValid(String? tag) => tag != null && tagIds.contains(tag);
}

@immutable
class DiaryTagIcon {
  const DiaryTagIcon({required this.id, required this.icon});

  final String id;
  final IconData icon;
}

const List<DiaryTagIcon> kTagIconChoices = <DiaryTagIcon>[
  DiaryTagIcon(id: 'urgent', icon: Icons.priority_high),
  DiaryTagIcon(id: 'star', icon: Icons.star_rounded),
  DiaryTagIcon(id: 'idea', icon: Icons.lightbulb_outline),
  DiaryTagIcon(id: 'task', icon: Icons.task_alt),
  DiaryTagIcon(id: 'work', icon: Icons.work_outline),
  DiaryTagIcon(id: 'calendar', icon: Icons.event_outlined),
  DiaryTagIcon(id: 'mail', icon: Icons.mail_outline),
  DiaryTagIcon(id: 'phone', icon: Icons.call_outlined),
  DiaryTagIcon(id: 'home', icon: Icons.home_outlined),
  DiaryTagIcon(id: 'heart', icon: Icons.favorite_border),
  DiaryTagIcon(id: 'coffee', icon: Icons.local_cafe_outlined),
  DiaryTagIcon(id: 'food', icon: Icons.restaurant_outlined),
  DiaryTagIcon(id: 'cart', icon: Icons.shopping_cart_outlined),
  DiaryTagIcon(id: 'money', icon: Icons.savings_outlined),
  DiaryTagIcon(id: 'fitness', icon: Icons.fitness_center),
  DiaryTagIcon(id: 'health', icon: Icons.health_and_safety_outlined),
  DiaryTagIcon(id: 'study', icon: Icons.school_outlined),
  DiaryTagIcon(id: 'book', icon: Icons.menu_book_outlined),
  DiaryTagIcon(id: 'pet', icon: Icons.pets),
  DiaryTagIcon(id: 'celebrate', icon: Icons.celebration_outlined),
  DiaryTagIcon(id: 'flight', icon: Icons.flight_takeoff),
  DiaryTagIcon(id: 'car', icon: Icons.directions_car_outlined),
  DiaryTagIcon(id: 'place', icon: Icons.place_outlined),
  DiaryTagIcon(id: 'camera', icon: Icons.photo_camera_outlined),
];

class DiaryTagIcons {
  DiaryTagIcons._();

  static DiaryTagIcon? byId(String id) => _byId[id];

  static IconData iconOf(String id) => _byId[id]?.icon ?? Icons.label_outline;

  static bool exists(String id) => _byId.containsKey(id);

  static final Map<String, DiaryTagIcon> _byId = <String, DiaryTagIcon>{
    for (final choice in kTagIconChoices) choice.id: choice,
  };
}

const List<Color> kTagColorChoices = <Color>[
  Color(0xFFFF6B6B),
  Color(0xFFFEA545),
  Color(0xFFD99A1B),
  Color(0xFF2E9F5C),
  Color(0xFF168C8C),
  Color(0xFF6F9AF0),
  Color(0xFF5B5BC9),
  Color(0xFFAE82E4),
  Color(0xFFD4548C),
  Color(0xFF5C6B7A),
];

@immutable
class DiaryTagStyle {
  const DiaryTagStyle({
    required this.tag,
    required this.iconId,
    required this.color,
  });

  final String tag;
  final String iconId;
  final Color color;

  IconData get icon => DiaryTagIcons.iconOf(iconId);

  DiaryTagStyle copyWith({String? iconId, Color? color}) => DiaryTagStyle(
    tag: tag,
    iconId: iconId ?? this.iconId,
    color: color ?? this.color,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'tag': tag,
    'icon': iconId,
    'color': color.toARGB32(),
  };

  @override
  bool operator ==(Object other) =>
      other is DiaryTagStyle &&
      other.tag == tag &&
      other.iconId == iconId &&
      other.color == color;

  @override
  int get hashCode => Object.hash(tag, iconId, color);
}

const List<DiaryTagStyle> kDefaultTagStyles = <DiaryTagStyle>[
  DiaryTagStyle(
    tag: DiaryTag.urgent,
    iconId: 'urgent',
    color: Color(0xFFFF6B6B),
  ),
  DiaryTagStyle(tag: DiaryTag.star, iconId: 'star', color: Color(0xFFFEA545)),
  DiaryTagStyle(tag: DiaryTag.idea, iconId: 'idea', color: Color(0xFFAE82E4)),
  DiaryTagStyle(tag: DiaryTag.task, iconId: 'task', color: Color(0xFF2E9F5C)),
];

DiaryTagStyle kDefaultTagStyle(String tag) {
  for (final style in kDefaultTagStyles) {
    if (style.tag == tag) return style;
  }
  return kDefaultTagStyles.first;
}

@immutable
class DiaryTagStyleConfig {
  const DiaryTagStyleConfig._(this._byTag);

  final Map<String, DiaryTagStyle> _byTag;

  static final DiaryTagStyleConfig defaults = DiaryTagStyleConfig._(
    Map<String, DiaryTagStyle>.unmodifiable(<String, DiaryTagStyle>{
      for (final style in kDefaultTagStyles) style.tag: style,
    }),
  );

  List<DiaryTagStyle> get styles => <DiaryTagStyle>[
    for (final tag in DiaryTag.tagIds) styleOf(tag),
  ];

  DiaryTagStyle styleOf(String tag) => _byTag[tag] ?? kDefaultTagStyle(tag);

  Color? colorOf(String? tag) {
    if (tag == null) return null;
    return _byTag[tag]?.color;
  }

  IconData? iconOf(String? tag) {
    if (tag == null) return null;
    return _byTag[tag]?.icon;
  }

  DiaryTagStyleConfig replace(DiaryTagStyle style) {
    if (!DiaryTag.isValid(style.tag)) return this;
    final next = Map<String, DiaryTagStyle>.from(_byTag)..[style.tag] = style;
    return DiaryTagStyleConfig._(Map<String, DiaryTagStyle>.unmodifiable(next));
  }

  String encode() =>
      jsonEncode(<Map<String, Object?>>[for (final s in styles) s.toJson()]);

  static DiaryTagStyleConfig parse(String? raw) => tryParse(raw) ?? defaults;

  static DiaryTagStyleConfig? tryParse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      final parsed = <String, DiaryTagStyle>{};
      for (final item in decoded) {
        if (item is! Map) continue;
        final tag = item['tag'];
        final iconId = item['icon'];
        final colorValue = item['color'];
        if (tag is! String || !DiaryTag.isValid(tag)) continue;
        if (iconId is! String || !DiaryTagIcons.exists(iconId)) continue;
        if (colorValue is! int) continue;
        final argb = (colorValue & 0xFFFFFFFF) | 0xFF000000;
        parsed[tag] = DiaryTagStyle(
          tag: tag,
          iconId: iconId,
          color: Color(argb),
        );
      }
      if (parsed.isEmpty) return null;
      for (final tag in DiaryTag.tagIds) {
        parsed.putIfAbsent(tag, () => kDefaultTagStyle(tag));
      }
      return DiaryTagStyleConfig._(
        Map<String, DiaryTagStyle>.unmodifiable(parsed),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is DiaryTagStyleConfig && mapEquals(other._byTag, _byTag);

  @override
  int get hashCode =>
      Object.hashAll(<Object?>[for (final tag in DiaryTag.tagIds) _byTag[tag]]);
}

class DiaryTagStyles {
  DiaryTagStyles._();

  static const String prefsKey = 'diary_tag_styles_v1';

  static final ValueNotifier<DiaryTagStyleConfig> notifier =
      ValueNotifier<DiaryTagStyleConfig>(DiaryTagStyleConfig.defaults);

  static DiaryTagStyleConfig get config => notifier.value;

  static Future<DiaryTagStyleConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    return loadFromPrefs(prefs);
  }

  static DiaryTagStyleConfig loadFromPrefs(SharedPreferences prefs) {
    final config = DiaryTagStyleConfig.parse(prefs.getString(prefsKey));
    notifier.value = config;
    return config;
  }

  static Future<void> save(DiaryTagStyleConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    await prefs.setString(prefsKey, config.encode());
    notifier.value = config;
    await DiarySyncBridge.bump();
  }

  @visibleForTesting
  static void resetForTest() {
    notifier.value = DiaryTagStyleConfig.defaults;
  }
}
