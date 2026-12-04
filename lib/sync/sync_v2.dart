import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

const int kV2ProtocolVersion = 2;
const int kV2MinReaderVersion = 2;

const Duration kV2ConflictWindow = Duration(minutes: 5);

String formatUtcIso(int milliseconds) => DateTime.fromMillisecondsSinceEpoch(
  milliseconds,
  isUtc: true,
).toIso8601String();

String formatLocalIso(int milliseconds) =>
    DateTime.fromMillisecondsSinceEpoch(milliseconds).toIso8601String();

int? parseIsoMillis(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  return DateTime.tryParse(value.trim())?.toUtc().millisecondsSinceEpoch;
}

class V2Attachment {
  const V2Attachment({
    required this.uuid,
    required this.kind,
    this.origin = 'download',
    this.sha256,
    this.name,
    this.mimeType,
    this.byteSize,
    this.durationMs,
    this.sortOrder = 0,
    this.rev = 1,
    this.extras = const {},
  });

  final String uuid;
  final String kind;
  final String origin;
  final String? sha256;

  final String? name;
  final String? mimeType;
  final int? byteSize;
  final int? durationMs;
  final int sortOrder;
  final int rev;

  final Map<String, dynamic> extras;

  bool get isAudio => kind == 'audio';

  bool get isImage => kind == 'image';

  String get payloadKey {
    if (isAudio && name != null && name!.isNotEmpty) return 'audio:$name';
    return '$kind:${sha256 ?? name ?? ''}';
  }

  static const Set<String> _knownKeys = {
    'uuid',
    'kind',
    'origin',
    'sha256',
    'name',
    'sync_name',
    'mime',
    'mime_type',
    'size',
    'byte_size',
    'duration_ms',
    'sort_order',
    'rev',
    'extras',
  };

  factory V2Attachment.fromRaw(Map<String, dynamic> raw) {
    final uuid = (raw['uuid'] as String?)?.trim() ?? '';
    final extras = <String, dynamic>{};
    final rawExtras = raw['extras'];
    if (rawExtras is Map) {
      rawExtras.forEach((key, value) {
        extras[key.toString()] = value;
      });
    }
    for (final entry in raw.entries) {
      if (_knownKeys.contains(entry.key)) continue;
      extras[entry.key] = entry.value;
    }
    final name = raw['name'] ?? raw['sync_name'];
    final sha = raw['sha256'];
    return V2Attachment(
      uuid: uuid,
      kind: raw['kind'] is String ? raw['kind'] as String : 'file',
      origin: raw['origin'] is String ? raw['origin'] as String : 'download',
      sha256: sha is String && sha.isNotEmpty ? sha : null,
      name: name is String && name.isNotEmpty ? name : null,
      mimeType: raw['mime'] is String
          ? raw['mime'] as String
          : raw['mime_type'] is String
          ? raw['mime_type'] as String
          : null,
      byteSize: raw['size'] is num
          ? (raw['size'] as num).toInt()
          : raw['byte_size'] is num
          ? (raw['byte_size'] as num).toInt()
          : null,
      durationMs: raw['duration_ms'] is num
          ? (raw['duration_ms'] as num).toInt()
          : null,
      sortOrder: raw['sort_order'] is num
          ? (raw['sort_order'] as num).toInt()
          : 0,
      rev: raw['rev'] is num ? (raw['rev'] as num).toInt() : 1,
      extras: extras,
    );
  }

  V2Attachment copyWith({
    String? uuid,
    String? name,
    int? durationMs,
    String? mimeType,
    String? origin,
  }) {
    return V2Attachment(
      uuid: uuid ?? this.uuid,
      kind: kind,
      origin: origin ?? this.origin,
      sha256: sha256,
      name: name ?? this.name,
      mimeType: mimeType ?? this.mimeType,
      byteSize: byteSize,
      durationMs: durationMs ?? this.durationMs,
      sortOrder: sortOrder,
      rev: rev,
      extras: extras,
    );
  }

  Map<String, dynamic> toJson() => {
    'uuid': uuid,
    'kind': kind,
    'origin': origin,
    'sha256': sha256,
    'name': name,
    'mime': mimeType,
    'size': byteSize,
    'duration_ms': durationMs,
    'sort_order': sortOrder,
    'rev': rev,
    'extras': extras,
  };
}

class V2Note {
  V2Note({
    required this.uuid,
    required this.content,
    required this.createdAtMs,
    required this.updatedAtMs,
    this.mark,
    this.archived = false,
    this.locked = false,
    this.pinned = false,
    this.sortOrder,
    this.rev = 1,
    this.tags = const [],
    this.attachments = const [],
    this.extras = const {},
  });

  final String uuid;
  final String content;
  final int createdAtMs;
  final int updatedAtMs;
  final String? mark;
  final bool archived;
  final bool locked;

  final bool pinned;

  final int? sortOrder;
  final int rev;

  final List<dynamic> tags;

  final List<V2Attachment> attachments;

  final Map<String, dynamic> extras;

  late final String payloadHash = _computePayloadHash();

  String _computePayloadHash() {
    final attachmentKeys = [for (final item in attachments) item.payloadKey]
      ..sort();
    final hashExtras = <String, dynamic>{...extras};
    if (tags.isNotEmpty) hashExtras['tags'] = tags;
    final extraKeys = hashExtras.keys.toList()..sort();
    final payload = jsonEncode([
      content,
      mark,
      archived,
      locked,
      pinned,
      sortOrder,
      attachmentKeys,
      [
        for (final key in extraKeys) [key, hashExtras[key]],
      ],
    ]);
    return sha256.convert(utf8.encode(payload)).toString();
  }

  String get naturalKey => '$content|$createdAtMs';

  V2Note copyWith({
    String? uuid,
    int? updatedAtMs,
    bool? archived,
    int? rev,
    Map<String, dynamic>? extras,
    List<V2Attachment>? attachments,
  }) {
    return V2Note(
      uuid: uuid ?? this.uuid,
      content: content,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      mark: mark,
      archived: archived ?? this.archived,
      locked: locked,
      sortOrder: sortOrder,
      rev: rev ?? this.rev,
      tags: tags,
      attachments: attachments ?? this.attachments,
      extras: extras ?? this.extras,
    );
  }

  static const Set<String> _knownKeys = {
    'uuid',
    'content',
    'created_at',
    'updated_at',
    'rev',
    'mark',
    'archived',
    'locked',
    'pinned',
    'sort_order',
    'tags',
    'attachments',
    'extras',
  };

  static V2Note? fromRaw(Map<String, dynamic> raw) {
    final uuid = (raw['uuid'] as String?)?.trim() ?? '';
    final content = raw['content'];
    final createdAt = parseIsoMillis(raw['created_at']);
    final updatedAt = parseIsoMillis(raw['updated_at']) ?? createdAt;
    if (uuid.isEmpty || content is! String || createdAt == null) return null;
    if (updatedAt == null) return null;

    final extras = <String, dynamic>{};
    final rawExtras = raw['extras'];
    if (rawExtras is Map) {
      rawExtras.forEach((key, value) {
        extras[key.toString()] = value;
      });
    }
    for (final entry in raw.entries) {
      if (_knownKeys.contains(entry.key)) continue;
      extras[entry.key] = entry.value;
    }

    final tags = <dynamic>[];
    final rawTags = raw['tags'];
    if (rawTags is List && rawTags.isNotEmpty) {
      tags.addAll(rawTags);
    } else {
      final legacyTags = extras.remove('tags');
      if (legacyTags is List) tags.addAll(legacyTags);
    }

    final attachments = <V2Attachment>[];
    final rawAttachments = raw['attachments'];
    if (rawAttachments is List) {
      for (final item in rawAttachments) {
        if (item is! Map) continue;
        final map = item.map((key, value) => MapEntry(key.toString(), value));
        final attachment = V2Attachment.fromRaw(map);
        if (attachment.uuid.isEmpty) continue;
        attachments.add(attachment);
      }
    }

    final rawAudio = extras.remove('audio');
    final rawDuration = extras.remove('duration');
    final audioName = rawAudio is String ? _safeBaseName(rawAudio) : '';
    final durationMs = _durationToMs(rawDuration);
    final audioIndex = attachments.indexWhere((item) => item.isAudio);
    if (audioIndex >= 0) {
      final current = attachments[audioIndex];
      final name = current.name ?? (audioName.isEmpty ? null : audioName);
      final duration = current.durationMs ?? durationMs;
      final mime = current.mimeType ?? _audioMimeType(name);
      if (name != current.name ||
          duration != current.durationMs ||
          mime != current.mimeType) {
        attachments[audioIndex] = current.copyWith(
          name: name,
          durationMs: duration,
          mimeType: mime,
        );
      }
    } else if (audioName.isNotEmpty) {
      attachments.add(
        V2Attachment(
          uuid: audioAttachmentUuid(uuid, audioName),
          kind: 'audio',
          origin: 'download',
          name: audioName,
          mimeType: _audioMimeType(audioName),
          durationMs: durationMs,
        ),
      );
    }

    return V2Note(
      uuid: uuid,
      content: content,
      createdAtMs: createdAt,
      updatedAtMs: updatedAt,
      mark: raw['mark'] is String ? raw['mark'] as String : null,
      archived: raw['archived'] == true || raw['archived'] == 1,
      locked: raw['locked'] == true || raw['locked'] == 1,
      pinned: raw['pinned'] == true || raw['pinned'] == 1,
      sortOrder: raw['sort_order'] is num
          ? (raw['sort_order'] as num).toInt()
          : null,
      rev: raw['rev'] is num ? (raw['rev'] as num).toInt() : 1,
      tags: tags,
      attachments: attachments,
      extras: extras,
    );
  }

  Map<String, dynamic> toJson() => {
    'uuid': uuid,
    'content': content,
    'created_at': formatUtcIso(createdAtMs),
    'updated_at': formatUtcIso(updatedAtMs),
    'rev': rev,
    'mark': mark,
    'archived': archived,
    'locked': locked,
    'pinned': pinned,
    'sort_order': sortOrder,
    'tags': tags,
    'attachments': [for (final item in attachments) item.toJson()],
    'extras': extras,
  };
}

class V2NotesParseResult {
  const V2NotesParseResult({
    required this.notes,
    required this.skipped,
    this.topExtras = const {},
  });

  final List<V2Note> notes;
  final int skipped;

  final Map<String, dynamic> topExtras;
}

V2NotesParseResult parseNotesV2(String? raw) {
  if (raw == null || raw.trim().isEmpty) {
    return const V2NotesParseResult(notes: [], skipped: 0);
  }
  final decoded = jsonDecode(raw);
  if (decoded is! Map) {
    throw const FormatException('v2/notes.json 顶层不是对象');
  }
  final map = decoded.map((key, value) => MapEntry(key.toString(), value));
  final rawNotes = map['notes'];
  if (rawNotes is! List) {
    throw const FormatException('v2/notes.json 缺少 notes 数组');
  }
  final notes = <V2Note>[];
  var skipped = 0;
  for (final item in rawNotes) {
    if (item is! Map) {
      skipped++;
      continue;
    }
    final note = V2Note.fromRaw(
      item.map((key, value) => MapEntry(key.toString(), value)),
    );
    if (note == null) {
      skipped++;
      continue;
    }
    notes.add(note);
  }
  final topExtras = <String, dynamic>{
    for (final entry in map.entries)
      if (!const {
        'format',
        'version',
        'generated_at',
        'device_id',
        'notes',
      }.contains(entry.key))
        entry.key: entry.value,
  };
  return V2NotesParseResult(
    notes: notes,
    skipped: skipped,
    topExtras: topExtras,
  );
}

Map<String, dynamic> encodeNotesV2({
  required List<V2Note> notes,
  required Map<String, dynamic> topExtras,
  required String deviceId,
  required int nowMs,
}) {
  return {
    ...topExtras,
    'format': 'shengwuji.notes',
    'version': kV2ProtocolVersion,
    'generated_at': formatUtcIso(nowMs),
    'device_id': deviceId,
    'notes': [for (final note in notes) note.toJson()],
  };
}

class V2Tombstone {
  const V2Tombstone({
    required this.uuid,
    required this.deletedAtMs,
    this.rev = 1,
    this.origin = 'local',
  });

  final String uuid;
  final int deletedAtMs;
  final int rev;
  final String origin;
}

class V2TombstonesParseResult {
  const V2TombstonesParseResult({
    required this.tombstones,
    required this.preservedRows,
    this.topExtras = const {},
  });

  final Map<String, V2Tombstone> tombstones;

  final List<Map<String, dynamic>> preservedRows;
  final Map<String, dynamic> topExtras;
}

V2TombstonesParseResult parseTombstonesV2(String? raw) {
  if (raw == null || raw.trim().isEmpty) {
    return const V2TombstonesParseResult(tombstones: {}, preservedRows: []);
  }
  final decoded = jsonDecode(raw);
  if (decoded is! Map) {
    throw const FormatException('v2/tombstones.json 顶层不是对象');
  }
  final map = decoded.map((key, value) => MapEntry(key.toString(), value));
  final rawTombstones = map['tombstones'];
  if (rawTombstones is! List) {
    return const V2TombstonesParseResult(tombstones: {}, preservedRows: []);
  }
  final tombstones = <String, V2Tombstone>{};
  final preserved = <Map<String, dynamic>>[];
  for (final item in rawTombstones) {
    if (item is! Map) continue;
    final row = item.map((key, value) => MapEntry(key.toString(), value));
    if (row['entity'] != 'note') {
      preserved.add(row);
      continue;
    }
    final uuid = (row['uuid'] as String?)?.trim() ?? '';
    final deletedAt = parseIsoMillis(row['deleted_at']);
    if (uuid.isEmpty || deletedAt == null) continue;
    tombstones[uuid] = V2Tombstone(
      uuid: uuid,
      deletedAtMs: deletedAt,
      rev: row['rev'] is num ? (row['rev'] as num).toInt() : 1,
      origin: row['origin'] is String ? row['origin'] as String : 'remote',
    );
  }
  final topExtras = <String, dynamic>{
    for (final entry in map.entries)
      if (!const {
        'format',
        'version',
        'generated_at',
        'tombstones',
      }.contains(entry.key))
        entry.key: entry.value,
  };
  return V2TombstonesParseResult(
    tombstones: tombstones,
    preservedRows: preserved,
    topExtras: topExtras,
  );
}

Map<String, dynamic> encodeTombstonesV2({
  required Iterable<V2Tombstone> tombstones,
  required List<Map<String, dynamic>> preservedRows,
  required Map<String, dynamic> topExtras,
  required int nowMs,
}) {
  final sorted = List<V2Tombstone>.from(tombstones)
    ..sort((a, b) => a.uuid.compareTo(b.uuid));
  return {
    ...topExtras,
    'format': 'shengwuji.tombstones',
    'version': kV2ProtocolVersion,
    'generated_at': formatUtcIso(nowMs),
    'tombstones': [
      for (final row in preservedRows) row,
      for (final item in sorted)
        {
          'entity': 'note',
          'uuid': item.uuid,
          'deleted_at': formatUtcIso(item.deletedAtMs),
          'rev': item.rev,
          'origin': item.origin,
        },
    ],
  };
}

class V2Manifest {
  const V2Manifest({
    required this.raw,
    required this.protocolVersion,
    required this.minReaderVersion,
    required this.writers,
  });

  final Map<String, dynamic> raw;
  final int protocolVersion;
  final int minReaderVersion;
  final Map<String, dynamic> writers;

  static V2Manifest? tryParse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('v2/manifest.json 顶层不是对象');
    }
    final map = decoded.map((key, value) => MapEntry(key.toString(), value));
    return V2Manifest(
      raw: map,
      protocolVersion: map['protocol_version'] is num
          ? (map['protocol_version'] as num).toInt()
          : 1,
      minReaderVersion: map['min_reader_version'] is num
          ? (map['min_reader_version'] as num).toInt()
          : 1,
      writers: map['writers'] is Map
          ? (map['writers'] as Map).map(
              (key, value) => MapEntry(key.toString(), value),
            )
          : <String, dynamic>{},
    );
  }

  void ensureSupported() {
    if (protocolVersion > kV2ProtocolVersion ||
        minReaderVersion > kV2MinReaderVersion) {
      throw FormatException('远端同步协议版本较高（v$protocolVersion），请升级 App 后再同步');
    }
  }
}

Map<String, dynamic> encodeManifestV2({
  required V2Manifest? previous,
  required String deviceId,
  required int nowMs,
  required Map<String, int> counts,
}) {
  final writers = <String, dynamic>{...(previous?.writers ?? const {})};
  writers[deviceId] = {
    'protocol': kV2ProtocolVersion,
    'last_seen': formatUtcIso(nowMs),
  };
  return {
    ...(previous?.raw ?? const {}),
    'format': 'shengwuji.manifest',
    'protocol_version': kV2ProtocolVersion,
    'min_reader_version': kV2MinReaderVersion,
    'device_id': deviceId,
    'updated_at': formatUtcIso(nowMs),
    'last_writer': deviceId,
    'writers': writers,
    'counts': counts,
  };
}

bool sameV2Content(
  Object? previous,
  Map<String, dynamic> next, {
  required Set<String> ignoreKeys,
  required String deviceId,
}) {
  if (previous is! Map) return false;
  return sameJsonContent(
    _normalizeForCompare(previous, ignoreKeys, deviceId),
    _normalizeForCompare(next, ignoreKeys, deviceId),
  );
}

bool sameJsonContent(Object? a, Object? b) {
  if (a == null || b == null) return false;
  return jsonEncode(_sortJson(a)) == jsonEncode(_sortJson(b));
}

Map<String, dynamic> _normalizeForCompare(
  Map raw,
  Set<String> ignoreKeys,
  String deviceId,
) {
  final map = <String, dynamic>{
    for (final entry in raw.entries)
      if (!ignoreKeys.contains(entry.key.toString()))
        entry.key.toString(): entry.value,
  };
  final writers = map['writers'];
  if (writers is Map) {
    final copy = <String, dynamic>{
      for (final entry in writers.entries) entry.key.toString(): entry.value,
    };
    final self = copy[deviceId];
    if (self is Map) {
      copy[deviceId] = {
        for (final entry in self.entries)
          if (entry.key != 'last_seen') entry.key.toString(): entry.value,
      };
    }
    map['writers'] = copy;
  }
  return _sortJson(map) as Map<String, dynamic>;
}

Object? _sortJson(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((k) => k.toString()).toList()..sort();
    return {for (final key in keys) key: _sortJson(value[key])};
  }
  if (value is List) return [for (final item in value) _sortJson(item)];
  return value;
}

V2Note noteFromDiaryRow(
  Map<String, dynamic> row, {
  Map<String, dynamic>? meta,
  V2Note? seed,
}) {
  final uuid = (row['sync_uuid'] as String?) ?? '';
  final createdAtMs =
      parseIsoMillis(row['created_at']) ??
      DateTime.tryParse(
        (row['created_at'] as String?) ?? '',
      )?.millisecondsSinceEpoch ??
      0;
  final updatedAtMs = (row['updated_at'] as int?) ?? createdAtMs;

  final hasMeta = meta != null;
  final tags = hasMeta
      ? _decodeJsonList(meta['tags_json'])
      : List<dynamic>.from(seed?.tags ?? const []);
  final extras = hasMeta
      ? _decodeJsonMap(meta['extras_json'])
      : Map<String, dynamic>.from(seed?.extras ?? const {});
  extras.remove('tags');
  final attachments = hasMeta
      ? _decodeMetaAttachments(meta['attachments_json'])
      : List<V2Attachment>.from(seed?.attachments ?? const []);

  final audioPath = row['audio_path'] as String?;
  final audioName = (audioPath == null || audioPath.isEmpty)
      ? ''
      : p.basename(audioPath);
  if (audioName.isNotEmpty) {
    attachments.removeWhere((item) => item.isAudio && item.name != audioName);
    final durationMs = row['duration'] is int
        ? (row['duration'] as int) * 1000
        : null;
    final mime = _audioMimeType(audioName);
    final index = attachments.indexWhere(
      (item) => item.isAudio && item.name == audioName,
    );
    if (index >= 0) {
      attachments[index] = attachments[index].copyWith(
        durationMs: durationMs,
        mimeType: mime,
      );
    } else {
      attachments.add(
        V2Attachment(
          uuid: audioAttachmentUuid(uuid, audioName),
          kind: 'audio',
          origin: 'record',
          name: audioName,
          mimeType: mime,
          durationMs: durationMs,
        ),
      );
    }
  }

  return V2Note(
    uuid: uuid,
    content: (row['content'] as String?) ?? '',
    createdAtMs: createdAtMs,
    updatedAtMs: updatedAtMs,
    mark: row['tag'] as String?,
    archived: (row['is_archived'] as int? ?? 0) != 0,
    locked: (row['is_locked'] as int? ?? 0) != 0,
    pinned: (row['is_pinned'] as int? ?? 0) != 0,
    sortOrder: row['sort_order'] as int?,
    rev: meta != null && meta['rev'] is int
        ? meta['rev'] as int
        : (seed?.rev ?? 1),
    tags: tags,
    attachments: attachments,
    extras: extras,
  );
}

Map<String, dynamic> diaryRowFromV2Note(V2Note note) => {
  'sync_uuid': note.uuid,
  'content': note.content,
  'created_at': formatLocalIso(note.createdAtMs),
  'duration': _firstAudio(note)?.durationMs != null
      ? ((_firstAudio(note)!.durationMs!) / 1000).round()
      : null,
  'is_archived': note.archived ? 1 : 0,
  'is_locked': note.locked ? 1 : 0,
  'is_pinned': note.archived ? 0 : (note.pinned ? 1 : 0),
  'tag': note.mark,
  'sort_order': note.archived ? null : note.sortOrder,
  'updated_at': note.updatedAtMs,
};

Map<String, dynamic> metaRowFromV2Note(V2Note note, {String? baseHash}) => {
  'note_uuid': note.uuid,
  'base_hash': baseHash ?? note.payloadHash,
  'rev': note.rev,
  'tags_json': jsonEncode(note.tags),
  'attachments_json': jsonEncode([
    for (final item in note.attachments) item.toJson(),
  ]),
  'extras_json': jsonEncode(note.extras),
};

V2Attachment? _firstAudio(V2Note note) {
  final audios = note.attachments.where((item) => item.isAudio).toList()
    ..sort((a, b) {
      final byOrder = a.sortOrder.compareTo(b.sortOrder);
      return byOrder != 0 ? byOrder : a.uuid.compareTo(b.uuid);
    });
  return audios.isEmpty ? null : audios.first;
}

String audioAttachmentUuid(String noteUuid, String syncName) =>
    const Uuid().v5(Namespace.url.value, 'shengwuji/audio/$noteUuid/$syncName');

List<dynamic> _decodeJsonList(Object? raw) {
  if (raw is! String || raw.trim().isEmpty) return [];
  try {
    final decoded = jsonDecode(raw);
    return decoded is List ? List<dynamic>.from(decoded) : [];
  } catch (_) {
    return [];
  }
}

Map<String, dynamic> _decodeJsonMap(Object? raw) {
  if (raw is! String || raw.trim().isEmpty) return {};
  try {
    final decoded = jsonDecode(raw);
    return decoded is Map
        ? decoded.map((key, value) => MapEntry(key.toString(), value))
        : {};
  } catch (_) {
    return {};
  }
}

List<V2Attachment> _decodeMetaAttachments(Object? raw) {
  if (raw is! String || raw.trim().isEmpty) return [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];
    return [
      for (final item in decoded)
        if (item is Map)
          V2Attachment.fromRaw(
            item.map((key, value) => MapEntry(key.toString(), value)),
          ),
    ]..removeWhere((item) => item.uuid.isEmpty);
  } catch (_) {
    return [];
  }
}

String? _audioMimeType(String? name) {
  if (name == null || name.isEmpty) return null;
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return null;
  switch (name.substring(dot + 1).toLowerCase()) {
    case 'wav':
      return 'audio/wav';
    case 'mp3':
      return 'audio/mpeg';
    case 'm4a':
      return 'audio/mp4';
    case 'aac':
      return 'audio/aac';
    case 'ogg':
      return 'audio/ogg';
    case 'flac':
      return 'audio/flac';
    default:
      return null;
  }
}

String _safeBaseName(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return '';
  return trimmed.split(RegExp(r'[/\\]')).last;
}

int? _durationToMs(Object? value) {
  final seconds = value is num
      ? value.toDouble()
      : value is String
      ? double.tryParse(value.trim())
      : null;
  if (seconds == null || seconds < 0) return null;
  return (seconds * 1000).round();
}
