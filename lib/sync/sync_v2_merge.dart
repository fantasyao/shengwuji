import 'package:uuid/uuid.dart';

import 'sync_v2.dart';

class V2MergeInput {
  const V2MergeInput({
    required this.localNotes,
    required this.localTombstones,
    required this.remoteNotes,
    required this.remoteTombstones,
    required this.bases,
    required this.nowMs,
  });

  final List<V2Note> localNotes;
  final Map<String, V2Tombstone> localTombstones;
  final List<V2Note> remoteNotes;
  final Map<String, V2Tombstone> remoteTombstones;

  final Map<String, String> bases;
  final int nowMs;
}

class V2MergeOutput {
  const V2MergeOutput({
    required this.notes,
    required this.tombstones,
    required this.appliedRemote,
    required this.keptLocal,
    required this.conflictCopies,
    required this.remoteDeletions,
    required this.resurrected,
  });

  final Map<String, V2Note> notes;
  final Map<String, V2Tombstone> tombstones;
  final int appliedRemote;
  final int keptLocal;
  final int conflictCopies;
  final int remoteDeletions;
  final int resurrected;
}

V2MergeOutput mergeV2Notes(V2MergeInput input, {Uuid? uuid}) {
  final uuidGen = uuid ?? const Uuid();
  final notes = <String, V2Note>{
    for (final note in input.localNotes) note.uuid: note,
  };
  final tombstones = <String, V2Tombstone>{
    for (final item in input.localTombstones.values) item.uuid: item,
  };
  final remoteTombstoneUuids = <String>{};

  for (final remote in input.remoteTombstones.values) {
    remoteTombstoneUuids.add(remote.uuid);
    final existing = tombstones[remote.uuid];
    if (existing == null || remote.deletedAtMs > existing.deletedAtMs) {
      tombstones[remote.uuid] = remote;
    }
  }

  var remoteDeletions = 0;
  var resurrected = 0;
  for (final tombstone in List<V2Tombstone>.from(tombstones.values)) {
    final note = notes[tombstone.uuid];
    if (note == null) continue;
    if (note.updatedAtMs > tombstone.deletedAtMs) {
      tombstones.remove(tombstone.uuid);
      if (remoteTombstoneUuids.contains(tombstone.uuid)) resurrected++;
      continue;
    }
    notes.remove(tombstone.uuid);
    if (remoteTombstoneUuids.contains(tombstone.uuid)) remoteDeletions++;
  }

  var appliedRemote = 0;
  var keptLocal = 0;
  var conflictCopies = 0;
  for (final remote in input.remoteNotes) {
    final local = notes[remote.uuid];
    if (local == null) {
      final tombstone = tombstones[remote.uuid];
      if (tombstone != null) {
        if (remote.updatedAtMs > tombstone.deletedAtMs) {
          tombstones.remove(remote.uuid);
          notes[remote.uuid] = remote;
          appliedRemote++;
          resurrected++;
        }
        continue;
      }
      notes[remote.uuid] = remote;
      appliedRemote++;
      continue;
    }

    final decision = _resolve(
      local: local,
      remote: remote,
      baseHash: input.bases[local.uuid],
    );
    if (decision.remoteWins) {
      if (decision.conflict) {
        final copy = _conflictCopy(local, uuidGen: uuidGen, nowMs: input.nowMs);
        notes[copy.uuid] = copy;
        conflictCopies++;
      }
      notes[remote.uuid] = remote;
      appliedRemote++;
    } else if (decision.changed) {
      keptLocal++;
    }
    tombstones.remove(remote.uuid);
  }

  for (final noteUuid in notes.keys) {
    tombstones.remove(noteUuid);
  }

  return V2MergeOutput(
    notes: notes,
    tombstones: tombstones,
    appliedRemote: appliedRemote,
    keptLocal: keptLocal,
    conflictCopies: conflictCopies,
    remoteDeletions: remoteDeletions,
    resurrected: resurrected,
  );
}

_V2Decision _resolve({
  required V2Note local,
  required V2Note remote,
  required String? baseHash,
}) {
  if (local.payloadHash == remote.payloadHash) {
    return const _V2Decision(remoteWins: false, changed: false);
  }

  if (baseHash != null) {
    final localChanged = local.payloadHash != baseHash;
    final remoteChanged = remote.payloadHash != baseHash;
    if (localChanged && !remoteChanged) {
      return const _V2Decision(remoteWins: false, changed: true);
    }
    if (!localChanged && remoteChanged) {
      return const _V2Decision(remoteWins: true, changed: true);
    }
    if (!localChanged && !remoteChanged) {
      return _lww(local: local, remote: remote, mayConflict: false);
    }
    return _lww(local: local, remote: remote, mayConflict: true);
  }

  return _lww(local: local, remote: remote, mayConflict: false);
}

_V2Decision _lww({
  required V2Note local,
  required V2Note remote,
  required bool mayConflict,
}) {
  var remoteWins = remote.updatedAtMs > local.updatedAtMs;
  var tie = false;
  if (remote.updatedAtMs == local.updatedAtMs) {
    remoteWins = remote.payloadHash.compareTo(local.payloadHash) < 0;
    tie = true;
  }
  if (!remoteWins) {
    return const _V2Decision(remoteWins: false, changed: true);
  }
  final close =
      tie ||
      (remote.updatedAtMs - local.updatedAtMs).abs() <=
          kV2ConflictWindow.inMilliseconds;
  return _V2Decision(
    remoteWins: true,
    changed: true,
    conflict: mayConflict && close,
    loser: local,
  );
}

V2Note _conflictCopy(
  V2Note loser, {
  required Uuid uuidGen,
  required int nowMs,
}) {
  final extras = <String, dynamic>{
    for (final entry in loser.extras.entries)
      if (entry.key != 'conflict_of') entry.key: entry.value,
    'conflict_of': loser.uuid,
  };
  return V2Note(
    uuid: uuidGen.v4(),
    content: loser.content,
    createdAtMs: loser.createdAtMs,
    updatedAtMs: nowMs,
    mark: loser.mark,
    archived: false,
    locked: loser.locked,
    pinned: loser.pinned,
    sortOrder: loser.sortOrder,
    rev: 1,
    tags: loser.tags,
    attachments: [
      for (final attachment in loser.attachments)
        V2Attachment(
          uuid: uuidGen.v4(),
          kind: attachment.kind,
          origin: attachment.origin,
          sha256: attachment.sha256,
          name: attachment.name,
          mimeType: attachment.mimeType,
          byteSize: attachment.byteSize,
          durationMs: attachment.durationMs,
          sortOrder: attachment.sortOrder,
          rev: 1,
          extras: attachment.extras,
        ),
    ],
    extras: extras,
  );
}

class _V2Decision {
  const _V2Decision({
    required this.remoteWins,
    required this.changed,
    this.conflict = false,
    this.loser,
  });

  final bool remoteWins;
  final bool changed;
  final bool conflict;
  final V2Note? loser;
}
