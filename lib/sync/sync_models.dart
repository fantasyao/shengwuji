import 'dart:convert';

import 'package:path/path.dart' as p;

class DiarySyncEntry {
  const DiarySyncEntry({
    required this.uuid,
    required this.content,
    required this.createdAt,
    this.audioName,
    this.duration,
    this.isArchived = false,
    this.isLocked = false,
    this.isPinned = false,
    this.tag,
    this.sortOrder,
  });

  final String uuid;
  final String content;
  final String createdAt;

  final String? audioName;
  final int? duration;
  final bool isArchived;

  final bool isLocked;

  final bool isPinned;

  final String? tag;

  final int? sortOrder;

  factory DiarySyncEntry.fromRow(Map<String, dynamic> row) {
    final audioPath = row['audio_path'] as String?;
    return DiarySyncEntry(
      uuid: (row['sync_uuid'] as String?) ?? '',
      content: (row['content'] as String?) ?? '',
      createdAt: (row['created_at'] as String?) ?? '',
      audioName: (audioPath == null || audioPath.isEmpty)
          ? null
          : p.basename(audioPath),
      duration: row['duration'] as int?,
      isArchived: (row['is_archived'] as int? ?? 0) != 0,
      isLocked: (row['is_locked'] as int? ?? 0) != 0,
      isPinned: (row['is_pinned'] as int? ?? 0) != 0,
      tag: row['tag'] as String?,
      sortOrder: row['sort_order'] as int?,
    );
  }

  Map<String, dynamic> toRow() => {
    'sync_uuid': uuid,
    'content': content,
    'created_at': createdAt,
    'duration': duration,
    'is_archived': isArchived ? 1 : 0,
    'is_locked': isLocked ? 1 : 0,
    'is_pinned': isPinned ? 1 : 0,
    'tag': tag,
    'sort_order': sortOrder,
  };

  Map<String, dynamic> toJson() => {
    'uuid': uuid,
    'content': content,
    'created_at': createdAt,
    if (audioName != null) 'audio': audioName,
    if (duration != null) 'duration': duration,
    if (isArchived) 'archived': 1,
    if (isLocked) 'locked': 1,
    if (isPinned) 'pinned': 1,
    if (tag != null) 'tag': tag,
    if (sortOrder != null) 'sort_order': sortOrder,
  };

  static DiarySyncEntry fromJson(Map<String, dynamic> j) => DiarySyncEntry(
    uuid: (j['uuid'] as String?) ?? '',
    content: (j['content'] as String?) ?? '',
    createdAt: (j['created_at'] as String?) ?? '',
    audioName: j['audio'] as String?,
    duration: (j['duration'] as num?)?.toInt(),
    isArchived: j['archived'] == 1,
    isLocked: j['locked'] == 1,
    isPinned: j['pinned'] == 1,
    tag: j['tag'] as String?,
    sortOrder: (j['sort_order'] as num?)?.toInt(),
  );
}

class ItemSyncEntry {
  const ItemSyncEntry({
    required this.uuid,
    required this.name,
    required this.location,
  });

  final String uuid;
  final String name;
  final String location;

  factory ItemSyncEntry.fromRow(Map<String, dynamic> row) => ItemSyncEntry(
    uuid: (row['sync_uuid'] as String?) ?? '',
    name: (row['name'] as String?) ?? '',
    location: (row['location'] as String?) ?? '',
  );

  Map<String, dynamic> toRow() => {
    'sync_uuid': uuid,
    'name': name,
    'location': location,
  };

  Map<String, dynamic> toJson() => {
    'uuid': uuid,
    'name': name,
    'location': location,
  };

  static ItemSyncEntry fromJson(Map<String, dynamic> j) => ItemSyncEntry(
    uuid: (j['uuid'] as String?) ?? '',
    name: (j['name'] as String?) ?? '',
    location: (j['location'] as String?) ?? '',
  );
}

class PairSyncEntry {
  const PairSyncEntry({
    required this.error,
    required this.correct,
    this.hitCount = 1,
    this.createdAt,
    this.lastUsedAt,
  });

  final String error;
  final String correct;
  final int hitCount;
  final String? createdAt;
  final String? lastUsedAt;

  factory PairSyncEntry.fromRow(Map<String, dynamic> row) => PairSyncEntry(
    error: (row['error_text'] as String?) ?? '',
    correct: (row['corrected_text'] as String?) ?? '',
    hitCount: (row['hit_count'] as int?) ?? 1,
    createdAt: row['created_at'] as String?,
    lastUsedAt: row['last_used_at'] as String?,
  );

  Map<String, dynamic> toDbRow() => {
    'error_text': error,
    'corrected_text': correct,
    'hit_count': hitCount,
    'created_at': createdAt,
    'last_used_at': lastUsedAt,
  };

  Map<String, dynamic> toJson() => {
    'error': error,
    'correct': correct,
    'hit_count': hitCount,
    if (createdAt != null) 'created_at': createdAt,
    if (lastUsedAt != null) 'last_used_at': lastUsedAt,
  };

  static PairSyncEntry fromJson(Map<String, dynamic> j) => PairSyncEntry(
    error: (j['error'] as String?) ?? '',
    correct: (j['correct'] as String?) ?? '',
    hitCount: (j['hit_count'] as num?)?.toInt() ?? 1,
    createdAt: j['created_at'] as String?,
    lastUsedAt: j['last_used_at'] as String?,
  );
}

String encodeDiaryEntries(List<Map<String, dynamic>> rows) => jsonEncode(
  rows.map(DiarySyncEntry.fromRow).map((e) => e.toJson()).toList(),
);

List<DiarySyncEntry> decodeDiaryEntries(String raw) {
  final list = _decodeList(raw);
  return [
    for (final j in list)
      if (j is Map<String, dynamic> &&
          ((j['uuid'] as String?) ?? '').isNotEmpty)
        DiarySyncEntry.fromJson(j),
  ];
}

String encodeItemEntries(List<Map<String, dynamic>> rows) =>
    jsonEncode(rows.map(ItemSyncEntry.fromRow).map((e) => e.toJson()).toList());

List<ItemSyncEntry> decodeItemEntries(String raw) {
  final list = _decodeList(raw);
  return [
    for (final j in list)
      if (j is Map<String, dynamic> &&
          ((j['uuid'] as String?) ?? '').isNotEmpty)
        ItemSyncEntry.fromJson(j),
  ];
}

String encodePairRows(List<Map<String, dynamic>> rows) =>
    jsonEncode(rows.map(PairSyncEntry.fromRow).map((e) => e.toJson()).toList());

List<PairSyncEntry> decodePairEntries(String raw) {
  final list = _decodeList(raw);
  return [
    for (final j in list)
      if (j is Map<String, dynamic> &&
          ((j['error'] as String?) ?? '').isNotEmpty)
        PairSyncEntry.fromJson(j),
  ];
}

List<dynamic> _decodeList(String raw) {
  try {
    final decoded = jsonDecode(raw);
    return decoded is List ? decoded : const [];
  } catch (_) {
    return const [];
  }
}

List<String> decodeStringList(String raw) => [
  for (final v in _decodeList(raw))
    if (v is String) v,
];

const int kSyncManifestVersion = 1;

class SyncLock {
  const SyncLock({required this.deviceId, required this.at});

  final String deviceId;
  final String at;

  bool isStale(DateTime now, {Duration timeout = const Duration(minutes: 10)}) {
    final t = DateTime.tryParse(at);
    if (t == null) return true;
    return now.difference(t) > timeout;
  }

  Map<String, dynamic> toJson() => {'device_id': deviceId, 'at': at};

  static SyncLock? fromJson(Map<String, dynamic> j) {
    final id = j['device_id'] as String?;
    final at = j['at'] as String?;
    if (id == null || at == null) return null;
    return SyncLock(deviceId: id, at: at);
  }
}

class SyncManifest {
  const SyncManifest({
    this.version = kSyncManifestVersion,
    this.deviceId,
    this.updatedAt,
    this.lock,
    this.counts = const {},
    this.raw = const {},
  });

  final int version;
  final String? deviceId;
  final String? updatedAt;
  final SyncLock? lock;
  final Map<String, int> counts;

  final Map<String, dynamic> raw;

  Map<String, dynamic> toJson() => {
    'v': version,
    if (deviceId != null) 'device_id': deviceId,
    if (updatedAt != null) 'updated_at': updatedAt,
    'lock': lock?.toJson(),
    'counts': counts,
  };

  static SyncManifest? tryParse(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final j = decoded.map((key, value) => MapEntry(key.toString(), value));
      final counts = <String, int>{};
      final rawCounts = j['counts'];
      if (rawCounts is Map) {
        rawCounts.forEach((k, v) {
          if (v is num) counts[k.toString()] = v.toInt();
        });
      }
      final rawLock = j['lock'];
      return SyncManifest(
        version: (j['v'] as num?)?.toInt() ?? kSyncManifestVersion,
        deviceId: j['device_id'] as String?,
        updatedAt: j['updated_at'] as String?,
        lock: rawLock is Map<String, dynamic>
            ? SyncLock.fromJson(rawLock)
            : null,
        counts: counts,
        raw: j,
      );
    } catch (_) {
      return null;
    }
  }
}
