import 'dart:convert';
import 'dart:typed_data';

const int kImageSyncProtocolVersion = 2;

const int kImageSyncBatchLimit = 80;

const int kMaxSyncedImageBytes = 20 * 1024 * 1024;

final RegExp _shaPattern = RegExp(r'^[0-9a-f]{64}$');

class ImageSyncEntry {
  const ImageSyncEntry({
    required this.noteUuid,
    required this.deviceId,
    required this.sha256,
    required this.name,
    required this.mimeType,
    required this.byteSize,
    required this.updatedAt,
    this.position = 0,
    this.source = '',
  });

  final String noteUuid;

  final String deviceId;

  final String sha256;

  final String name;

  final String mimeType;
  final int byteSize;

  final String updatedAt;

  final int position;

  final String source;

  bool get isValid =>
      noteUuid.isNotEmpty &&
      _shaPattern.hasMatch(sha256) &&
      isSafeImageName(name) &&
      name.contains('.');

  String get remotePath => 'v2/assets/${sha256.substring(0, 2)}/$name';

  String get key => '$noteUuid\u0000$deviceId\u0000$sha256';

  Map<String, dynamic> toJson() => {
    'note_uuid': noteUuid,
    'device_id': deviceId,
    'sha256': sha256,
    'name': name,
    'mime': mimeType,
    'size': byteSize,
    'updated_at': updatedAt,
    'position': position,
    if (source.isNotEmpty) 'source': source,
  };

  static ImageSyncEntry? tryFromJson(Object? value) {
    if (value is! Map) return null;
    final raw = value.map((key, item) => MapEntry(key.toString(), item));
    final noteUuid = (raw['note_uuid'] ?? raw['uuid'] ?? '') as String? ?? '';
    final sha = (raw['sha256'] as String? ?? '').trim().toLowerCase();
    final name = safeImageName(raw['name'] as String? ?? '');
    if (noteUuid.isEmpty || !_shaPattern.hasMatch(sha) || name.isEmpty) {
      return null;
    }
    return ImageSyncEntry(
      noteUuid: noteUuid,
      deviceId: (raw['device_id'] as String? ?? '').trim(),
      sha256: sha,
      name: name,
      mimeType: (raw['mime'] as String? ?? '').trim(),
      byteSize: (raw['size'] as num?)?.toInt() ?? 0,
      updatedAt: (raw['updated_at'] as String? ?? '').trim(),
      position: ((raw['position'] as num?)?.toInt() ?? 0).clamp(0, 100000),
      source: (raw['source'] as String? ?? '').trim(),
    );
  }
}

bool isSafeImageName(String name) =>
    name.isNotEmpty &&
    !name.contains('/') &&
    !name.contains('\\') &&
    !name.contains('..');

String safeImageName(String value) {
  final normalized = value.trim().replaceAll(r'\', '/');
  final last = normalized.split('/').last;
  return last.replaceAll(RegExp(r'[\x00-\x1f]'), '').trim();
}

List<ImageSyncEntry>? tryDecodeImageEntries(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return null;
    return [for (final item in decoded) ?ImageSyncEntry.tryFromJson(item)];
  } catch (_) {
    return null;
  }
}

String encodeImageEntries(List<ImageSyncEntry> entries) {
  final sorted = List<ImageSyncEntry>.from(entries)
    ..sort((a, b) {
      final byNote = a.noteUuid.compareTo(b.noteUuid);
      if (byNote != 0) return byNote;
      final byDevice = a.deviceId.compareTo(b.deviceId);
      if (byDevice != 0) return byDevice;
      final byPosition = a.position.compareTo(b.position);
      return byPosition != 0 ? byPosition : a.sha256.compareTo(b.sha256);
    });
  return jsonEncode([for (final entry in sorted) entry.toJson()]);
}

List<ImageSyncEntry> mergeImageIndex({
  required List<ImageSyncEntry> remote,
  required List<ImageSyncEntry> local,
  required String deviceId,
  required Set<String> localNoteUuids,
  Set<String> keepOwnFor = const {},
}) {
  final byKey = <String, ImageSyncEntry>{};
  for (final entry in remote) {
    if (!entry.isValid) continue;
    if (entry.deviceId == deviceId &&
        localNoteUuids.contains(entry.noteUuid) &&
        !keepOwnFor.contains(entry.noteUuid)) {
      continue;
    }
    final current = byKey[entry.key];
    if (current == null || _updatedAtMs(entry) > _updatedAtMs(current)) {
      byKey[entry.key] = entry;
    }
  }
  for (final entry in local) {
    if (!entry.isValid) continue;
    byKey[entry.key] = entry;
  }
  return byKey.values.toList(growable: false);
}

typedef PendingImageDownload = ({
  String noteUuid,
  String deviceId,
  String sha256,
  String name,
  int position,
});

(List<PendingImageDownload>, int) planImageDownloads({
  required List<ImageSyncEntry> remote,
  required String deviceId,
  required Set<String> localNoteUuids,
  required Set<String> tombstones,
  required Set<String> existingKeys,
  required Set<String> notesWithOwnImage,
  int limit = kImageSyncBatchLimit,
}) {
  final remoteCandidates = <ImageSyncEntry>[];
  final ownLatest = <String, ImageSyncEntry>{};
  for (final entry in remote) {
    if (!entry.isValid ||
        !localNoteUuids.contains(entry.noteUuid) ||
        tombstones.contains(entry.noteUuid)) {
      continue;
    }
    if (entry.deviceId == deviceId) {
      if (notesWithOwnImage.contains(entry.noteUuid)) continue;
      final current = ownLatest[entry.noteUuid];
      if (current == null || _updatedAtMs(entry) > _updatedAtMs(current)) {
        ownLatest[entry.noteUuid] = entry;
      }
      continue;
    }
    if (existingKeys.contains(entry.key)) continue;
    remoteCandidates.add(entry);
  }
  remoteCandidates.sort((a, b) {
    final byNote = a.noteUuid.compareTo(b.noteUuid);
    if (byNote != 0) return byNote;
    final byPosition = a.position.compareTo(b.position);
    if (byPosition != 0) return byPosition;
    final byDevice = a.deviceId.compareTo(b.deviceId);
    return byDevice != 0 ? byDevice : a.sha256.compareTo(b.sha256);
  });
  final pending = <PendingImageDownload>[
    for (final entry in remoteCandidates)
      (
        noteUuid: entry.noteUuid,
        deviceId: entry.deviceId,
        sha256: entry.sha256,
        name: entry.name,
        position: entry.position,
      ),
    for (final entry in ownLatest.values)
      (
        noteUuid: entry.noteUuid,
        deviceId: entry.deviceId,
        sha256: entry.sha256,
        name: entry.name,
        position: entry.position,
      ),
  ];
  if (pending.length <= limit) return (pending, 0);
  return (pending.sublist(0, limit), pending.length - limit);
}

int _updatedAtMs(ImageSyncEntry entry) =>
    DateTime.tryParse(entry.updatedAt)?.millisecondsSinceEpoch ?? 0;

String? detectImageExtension(Uint8List bytes) {
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return 'png';
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return 'jpg';
  }
  if (bytes.length >= 6 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46) {
    return 'gif';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'webp';
  }
  if (bytes.length >= 2 && bytes[0] == 0x42 && bytes[1] == 0x4D) {
    return 'bmp';
  }
  return null;
}

String imageMimeType(String extension) {
  switch (extension.toLowerCase()) {
    case 'png':
      return 'image/png';
    case 'jpg':
    case 'jpeg':
      return 'image/jpeg';
    case 'gif':
      return 'image/gif';
    case 'webp':
      return 'image/webp';
    case 'bmp':
      return 'image/bmp';
    default:
      return 'application/octet-stream';
  }
}
