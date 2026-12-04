import 'sync_models.dart';

String mergeHotwordContent(String local, String remote) {
  final localLines = <String>{};
  final localLiteralKeys = <String>{};
  for (var line in local.split('\n')) {
    line = line.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    localLines.add(line);
    final parts = line.split(' = ');
    if (parts.length == 2 && parts[0].trim().isNotEmpty) {
      localLiteralKeys.add(parts[0].trim());
    }
  }

  final added = <String>[];
  final addedLiteralKeys = <String>{};
  for (var line in remote.split('\n')) {
    line = line.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (localLines.contains(line) || added.contains(line)) continue;
    final parts = line.split(' = ');
    if (parts.length == 2 && parts[0].trim().isNotEmpty) {
      final key = parts[0].trim();
      if (localLiteralKeys.contains(key) || addedLiteralKeys.contains(key)) {
        continue;
      }
      addedLiteralKeys.add(key);
    }
    added.add(line);
  }

  if (added.isEmpty) return local;
  final head = local.isEmpty || local.endsWith('\n') ? local : '$local\n';
  return '$head${added.join('\n')}\n';
}

int countHotwordRules(String content) => content
    .split('\n')
    .map((l) => l.trim())
    .where((l) => l.isNotEmpty && !l.startsWith('#'))
    .length;

List<DiarySyncEntry> planDiaryInserts({
  required List<Map<String, dynamic>> localRows,
  required List<DiarySyncEntry> remoteEntries,
  required Set<String> tombstones,
}) {
  final localUuids = <String>{};
  final localNaturalKeys = <String>{};
  for (final r in localRows) {
    final u = r['sync_uuid'] as String?;
    if (u != null && u.isNotEmpty) localUuids.add(u);
    localNaturalKeys.add('${r['content']}|${r['created_at']}');
  }
  return remoteEntries
      .where(
        (e) =>
            e.uuid.isNotEmpty &&
            !tombstones.contains(e.uuid) &&
            !localUuids.contains(e.uuid) &&
            !localNaturalKeys.contains('${e.content}|${e.createdAt}'),
      )
      .toList();
}

List<ItemSyncEntry> planItemInserts({
  required List<Map<String, dynamic>> localRows,
  required List<ItemSyncEntry> remoteEntries,
  required Set<String> tombstones,
}) {
  final localUuids = <String>{};
  final localNaturalKeys = <String>{};
  for (final r in localRows) {
    final u = r['sync_uuid'] as String?;
    if (u != null && u.isNotEmpty) localUuids.add(u);
    localNaturalKeys.add('${r['name']}|${r['location']}');
  }
  return remoteEntries
      .where(
        (e) =>
            e.uuid.isNotEmpty &&
            !tombstones.contains(e.uuid) &&
            !localUuids.contains(e.uuid) &&
            !localNaturalKeys.contains('${e.name}|${e.location}'),
      )
      .toList();
}

const int kAudioSyncBatchLimit = 80;

bool isSafeAudioName(String name) =>
    name.isNotEmpty &&
    !name.contains('/') &&
    !name.contains('\\') &&
    !name.contains('..');

(List<String>, int) planAudioUploads({
  required Iterable<String> localAudioNames,
  required Set<String> uploadedIndex,
  int limit = kAudioSyncBatchLimit,
}) {
  final pending = <String>[];
  final seen = <String>{};
  for (final name in localAudioNames) {
    if (name.isEmpty ||
        !isSafeAudioName(name) ||
        uploadedIndex.contains(name) ||
        !seen.add(name)) {
      continue;
    }
    pending.add(name);
  }
  if (pending.length <= limit) return (pending, 0);
  return (pending.sublist(0, limit), pending.length - limit);
}

typedef PendingAudioDownload = ({String uuid, String name});

(List<PendingAudioDownload>, int) planAudioDownloads({
  required List<DiarySyncEntry> remoteEntries,
  required Set<String> localExistingNames,
  required Set<String> tombstones,
  int limit = kAudioSyncBatchLimit,
}) {
  final pending = <PendingAudioDownload>[];
  final seen = <String>{};
  for (final e in remoteEntries) {
    final name = e.audioName;
    if (e.uuid.isEmpty ||
        name == null ||
        !isSafeAudioName(name) ||
        tombstones.contains(e.uuid) ||
        localExistingNames.contains(name) ||
        !seen.add(name)) {
      continue;
    }
    pending.add((uuid: e.uuid, name: name));
  }
  if (pending.length <= limit) return (pending, 0);
  return (pending.sublist(0, limit), pending.length - limit);
}
