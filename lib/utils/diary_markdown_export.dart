import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:persistent_user_dir_access_android/persistent_user_dir_access_android.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db_helper.dart';

class SafExtAccess {
  static String channelName = 'com.shengwuji.app/app';

  static MethodChannel get _channel => MethodChannel(channelName);

  static Future<String?> readText(String dirUri, String relativePath) async {
    try {
      return await _channel.invokeMethod<String>('safReadText', {
        'dir': dirUri,
        'path': relativePath,
      });
    } catch (e) {
      print('🔍 [MarkdownExport] safReadText($relativePath) 失败: $e');
      return null;
    }
  }

  static Future<bool> write(
    String dirUri,
    String relativePath,
    String mime,
    Uint8List data,
  ) async {
    try {
      return await _channel.invokeMethod<bool>('safWrite', {
            'dir': dirUri,
            'path': relativePath,
            'mime': mime,
            'data': data,
          }) ??
          false;
    } catch (e) {
      print('🔍 [MarkdownExport] safWrite($relativePath) 失败: $e');
      return false;
    }
  }

  static Future<bool> delete(String dirUri, String relativePath) async {
    try {
      return await _channel.invokeMethod<bool>('safDelete', {
            'dir': dirUri,
            'path': relativePath,
          }) ??
          false;
    } catch (e) {
      print('🔍 [MarkdownExport] safDelete($relativePath) 失败: $e');
      return false;
    }
  }

  static Future<Uint8List?> readBinary(
    String dirUri,
    String relativePath,
  ) async {
    try {
      return await _channel.invokeMethod<Uint8List>('safReadBinary', {
        'dir': dirUri,
        'path': relativePath,
      });
    } catch (e) {
      print('🔍 [MarkdownExport] safReadBinary($relativePath) 失败: $e');
      return null;
    }
  }
}

class DiaryExportOutcome {
  final int successCount;
  final int failCount;

  final bool skipped;
  const DiaryExportOutcome(
    this.successCount,
    this.failCount, {
    this.skipped = false,
  });
}

class DiaryMarkdownExporter {
  static const String exportDirPrefKey = 'diary_export_dir_uri';

  static const String autoExportPrefKey = 'diary_md_auto_export';

  static const String audioExportPrefKey = 'diary_md_export_audio';

  static const String exitMovePrefKey = 'diary_md_move_on_exit';

  static const String archiveFolderName = '声物记归档';

  static const String markerArchived = '已归档';
  static const String markerDeleted = '已删除';

  static const String exitPendingPrefKey = 'diary_md_exit_pending';

  static const String fallbackAudioDir = '声物记附件/录音';
  static const String fallbackImageDir = '声物记附件/图片';

  static const String audioSubdirName = '录音';
  static const String imageSubdirName = '图片';

  static const int titleMaxChars = 4;

  static const _safDir = PersistentUserDirAccessAndroid();

  static bool _running = false;
  static bool _queued = false;

  static bool crossEnginePrefs = false;

  static Future<bool> autoExportConfigured() async {
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool(autoExportPrefKey) ?? true)) return false;
    return prefs.getString(exportDirPrefKey) != null;
  }

  static Future<DiaryExportOutcome> exportPending({bool silent = true}) async {
    if (_running) {
      _queued = true;
      return const DiaryExportOutcome(0, 0, skipped: true);
    }
    if (crossEnginePrefs) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
    }
    if (silent) {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool(autoExportPrefKey) ?? true)) {
        return const DiaryExportOutcome(0, 0);
      }
    }
    _running = true;
    var success = 0;
    var fail = 0;
    try {
      do {
        _queued = false;
        final outcome = await _exportRound(silent: silent);
        success += outcome.successCount;
        fail += outcome.failCount;
      } while (_queued);
    } finally {
      _running = false;
    }
    return DiaryExportOutcome(success, fail);
  }

  static Future<DiaryExportOutcome> _exportRound({required bool silent}) async {
    final prefs = await SharedPreferences.getInstance();
    final dirUri = prefs.getString(exportDirPrefKey);
    if (dirUri == null) return const DiaryExportOutcome(0, 0);

    final audioEnabled = prefs.getBool(audioExportPrefKey) ?? false;
    final db = DbHelper();
    final diaries = await db.queryUnexportedDiaries();

    final targets = silent
        ? diaries
              .where((d) => (d['content']?.toString() ?? '').isNotEmpty)
              .toList()
        : diaries;
    if (targets.isEmpty) return const DiaryExportOutcome(0, 0);

    String? audioSubdir;
    String? imageSubdir;
    if (audioEnabled) {
      final obFolder = await readObsidianAttachmentFolder(dirUri);
      audioSubdir = resolveAudioSubdir(obFolder);
      imageSubdir = resolveImageSubdir(obFolder);
    }

    var success = 0;
    var fail = 0;
    for (final diary in targets) {
      try {
        String? audioLink;
        var imageLinks = const <String>[];
        if (audioSubdir != null) {
          audioLink = await _copyAudioAttachment(dirUri, audioSubdir, diary);
        }
        if (imageSubdir != null) {
          imageLinks = await _copyImageAttachments(dirUri, imageSubdir, diary);
        }
        final content = buildMarkdown(
          diary,
          audioLink: audioLink,
          imageLinks: imageLinks,
        );
        final mdName = await _nameForWrite(dirUri, diary);
        final ok = await SafExtAccess.write(
          dirUri,
          mdName,
          'text/markdown',
          utf8.encode(content),
        );
        if (ok) {
          success++;
          await db.markDiaryExported(diary['id'], fileName: mdName);
        } else {
          print(
            '🔍 [MarkdownExport] 导出日记 ID ${diary['id']} 失败: writeFile 返回 false',
          );
          fail++;
        }
      } catch (e) {
        print('🔍 [MarkdownExport] 导出日记 ID ${diary['id']} 失败: $e');
        fail++;
      }
    }
    if (silent) {
      print('🔍 [MarkdownExport] 自动导出完成: $success 成功 $fail 失败');
    }
    return DiaryExportOutcome(success, fail);
  }

  static Future<String?> readObsidianAttachmentFolder(String dirUri) async {
    final raw = await SafExtAccess.readText(dirUri, '.obsidian/app.json');
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return null;
      final v = json['attachmentFolderPath'];
      return v?.toString();
    } catch (e) {
      print('🔍 [MarkdownExport] 解析 .obsidian/app.json 失败: $e');
      return null;
    }
  }

  static String _attachmentBase(String? attachmentFolderPath) {
    final v = (attachmentFolderPath ?? '').trim();
    if (v.isEmpty || v == '/') return '声物记附件';
    if (v == './same' || v == './') return '';
    if (v.startsWith('./')) return v.substring(2);
    return v;
  }

  static String resolveAudioSubdir(String? attachmentFolderPath) {
    final base = _attachmentBase(attachmentFolderPath);
    return base.isEmpty ? '' : '$base/$audioSubdirName';
  }

  static String resolveImageSubdir(String? attachmentFolderPath) {
    final base = _attachmentBase(attachmentFolderPath);
    return base.isEmpty ? '' : '$base/$imageSubdirName';
  }

  static String cloudImageName(String? sha256, String baseName) {
    final sha = (sha256 ?? '').trim();
    final prefix = sha.length >= 8 ? sha.substring(0, 8) : 'img';
    return '${prefix}_$baseName';
  }

  static String _baseName(String path) => path.split('/').last.split('\\').last;

  static String _imageMime(String fileName) {
    final ext = fileName.contains('.')
        ? fileName.split('.').last.toLowerCase()
        : '';
    return switch (ext) {
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      _ => 'application/octet-stream',
    };
  }

  static Future<List<(String, String)>> _collectImageSources(
    Map<String, dynamic> diary,
  ) async {
    final sources = <(String, String)>[];
    final own = diary['image_path']?.toString() ?? '';
    if (own.isNotEmpty) sources.add((own, _baseName(own)));
    final uuid = diary['sync_uuid']?.toString() ?? '';
    if (uuid.isNotEmpty) {
      try {
        for (final row in await DbHelper().getDiaryImages(uuid)) {
          final path = row['image_path']?.toString() ?? '';
          if (path.isEmpty) continue;
          sources.add((
            path,
            cloudImageName(row['sha256']?.toString(), _baseName(path)),
          ));
        }
      } catch (e) {
        print('🔍 [MarkdownExport] 查询图片附件失败（跳过多图）: $e');
      }
    }
    return sources;
  }

  static Future<List<String>> _collectImageNames(
    Map<String, dynamic> diary,
  ) async => (await _collectImageSources(diary)).map((s) => s.$2).toList();

  static Future<List<String>> _copyImageAttachments(
    String dirUri,
    String subdir,
    Map<String, dynamic> diary,
  ) async {
    final links = <String>[];
    for (final (path, name) in await _collectImageSources(diary)) {
      try {
        final file = File(path);
        if (!file.existsSync()) continue;
        final bytes = await file.readAsBytes();
        final rel = subdir.isEmpty ? name : '$subdir/$name';
        if (await SafExtAccess.write(dirUri, rel, _imageMime(name), bytes)) {
          links.add(rel);
        } else {
          print('🔍 [MarkdownExport] 图片写入失败（md 不带此图）: $rel');
        }
      } catch (e) {
        print('🔍 [MarkdownExport] 图片附件处理失败（md 不带此图）: $e');
      }
    }
    return links;
  }

  static Future<String?> _copyAudioAttachment(
    String dirUri,
    String subdir,
    Map<String, dynamic> diary,
  ) async {
    final audioPath = diary['audio_path']?.toString();
    if (audioPath == null || audioPath.isEmpty) return null;
    try {
      final file = File(audioPath);
      if (!file.existsSync()) return null;
      final bytes = await file.readAsBytes();
      final fileName = audioPath.split('/').last.split('\\').last;
      final relPath = subdir.isEmpty ? fileName : '$subdir/$fileName';
      final ok = await SafExtAccess.write(dirUri, relPath, 'audio/wav', bytes);
      if (!ok) {
        print('🔍 [MarkdownExport] 录音写入失败（md 不带链接）: $relPath');
        return null;
      }
      return relPath;
    } catch (e) {
      print('🔍 [MarkdownExport] 录音附件处理失败（md 不带链接）: $e');
      return null;
    }
  }

  static String _mdLinkPath(String relPath) => relPath.replaceAll(' ', '%20');

  static bool isPlaceholderRow(Map<String, dynamic> diary) =>
      (diary['content']?.toString() ?? '').isEmpty;

  static final RegExp _titleCharPattern = RegExp(
    r'[\p{L}\p{N}]',
    unicode: true,
  );

  static String titleFromContent(String? content) {
    if (content == null || content.isEmpty) return '';
    final buf = StringBuffer();
    var taken = 0;
    for (final rune in content.runes) {
      final ch = String.fromCharCode(rune);
      if (!_titleCharPattern.hasMatch(ch)) continue;
      buf.write(ch);
      if (++taken >= titleMaxChars) break;
    }
    return buf.toString();
  }

  static String _datePart(Object? createdAt) {
    if (createdAt != null) {
      try {
        return DateFormat(
          'yyyy-MM-dd',
        ).format(DateTime.parse(createdAt.toString()));
      } catch (_) {}
    }
    return 'unknown';
  }

  static String generateFileName(Map<String, dynamic> diary) {
    final date = _datePart(diary['created_at']);
    final title = titleFromContent(diary['content']?.toString());
    return title.isEmpty ? '日记_$date.md' : '日记_${date}_$title.md';
  }

  static String legacyFileName(Object? createdAt) {
    String timestamp = 'unknown';
    if (createdAt != null) {
      try {
        timestamp = DateFormat(
          'yyyy-MM-dd_HH-mm-ss',
        ).format(DateTime.parse(createdAt.toString()));
      } catch (_) {}
    }
    return '日记_$timestamp.md';
  }

  static Future<String> resolveExportFileName(
    String dirUri,
    Map<String, dynamic> diary,
  ) async {
    final base = generateFileName(diary);
    final stem = base.substring(0, base.length - 3);
    for (var i = 1; i <= 20; i++) {
      final candidate = i == 1 ? base : '$stem-$i.md';
      final existing = await SafExtAccess.readText(dirUri, candidate);
      if (existing == null || _isSameDiaryFile(existing, diary)) {
        return candidate;
      }
    }
    return legacyFileName(diary['created_at']);
  }

  static Future<String> _nameForWrite(
    String dirUri,
    Map<String, dynamic> diary,
  ) async {
    final stored = (diary['md_file_name']?.toString() ?? '').trim();
    return stored.isNotEmpty ? stored : resolveExportFileName(dirUri, diary);
  }

  static bool _isSameDiaryFile(String md, Map<String, dynamic> diary) {
    final created = diary['created_at']?.toString() ?? '';
    if (created.isNotEmpty) {
      final v = _frontmatterValue(md, 'created_at');
      if (v != null) return v == created;
    }
    final id = diary['id']?.toString() ?? '';
    if (id.isNotEmpty) {
      final v = _frontmatterValue(md, 'id');
      if (v != null) return v == id;
    }
    return false;
  }

  static String? _frontmatterValue(String md, String key) {
    for (final line in md.split('\n')) {
      if (line.startsWith('$key: ')) {
        return line.substring(key.length + 2).trim();
      }
    }
    return null;
  }

  static String _storedMdName(Map<String, dynamic> row) {
    final stored = (row['md_file_name']?.toString() ?? '').trim();
    return stored.isNotEmpty ? stored : legacyFileName(row['created_at']);
  }

  static String buildMarkdown(
    Map<String, dynamic> diary, {
    String? audioLink,
    List<String> imageLinks = const [],
  }) {
    String date = '', time = '', createdAt = '';
    if (diary['created_at'] != null) {
      try {
        final dateTime = DateTime.parse(diary['created_at'].toString());
        date = DateFormat('yyyy-MM-dd').format(dateTime);
        time = DateFormat('HH:mm:ss').format(dateTime);
        createdAt = diary['created_at'].toString();
      } catch (_) {
        createdAt = diary['created_at'].toString();
      }
    }

    final content = diary['content']?.toString() ?? '';
    final audioSection = audioLink == null
        ? ''
        : '\n---\n\n🔊 [录音](${_mdLinkPath(audioLink)})\n';
    final imageSection = imageLinks.isEmpty
        ? ''
        : '\n---\n\n'
              '${imageLinks.map((l) => '![图片](${_mdLinkPath(l)})').join('\n')}\n';

    return '''---
title: 日记条目
date: $date
time: $time
created_at: $createdAt
id: ${diary['id']}
---

# 日记内容

$content$audioSection$imageSection
---
*由语音日记应用生成*
''';
  }

  static Future<String?> requestDirectory() => _safDir.requestDirectoryUri();

  static Future<void> onDiaryArchived(int id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool(exitMovePrefKey) ?? true)) return;
      final dirUri = prefs.getString(exportDirPrefKey);
      if (dirUri == null) return;
      final db = DbHelper();
      final row = await db.getDiaryById(id);
      if (row == null) return;
      if ((row['content']?.toString() ?? '').isEmpty) {
        return;
      }
      var mdName = _storedMdName(row);
      final audioEnabled = prefs.getBool(audioExportPrefKey) ?? false;

      if (row['exported_at'] == null) {
        String? audioLink;
        var imageLinks = const <String>[];
        if (audioEnabled) {
          final obFolder = await readObsidianAttachmentFolder(dirUri);
          audioLink = await _copyAudioAttachment(
            dirUri,
            resolveAudioSubdir(obFolder),
            row,
          );
          imageLinks = await _copyImageAttachments(
            dirUri,
            resolveImageSubdir(obFolder),
            row,
          );
        }
        mdName = await _nameForWrite(dirUri, row);
        final ok = await SafExtAccess.write(
          dirUri,
          mdName,
          'text/markdown',
          utf8.encode(
            buildMarkdown(row, audioLink: audioLink, imageLinks: imageLinks),
          ),
        );
        if (!ok) {
          print('🔍 [MarkdownExport] 归档补导出失败（夹内无副本）: $mdName');
          return;
        }
        await db.markDiaryExported(id, fileName: mdName);
      }

      var mdText = await SafExtAccess.readText(dirUri, mdName);
      if (mdText == null) {
        final legacy = legacyFileName(row['created_at']);
        if (legacy != mdName) {
          mdText = await SafExtAccess.readText(dirUri, legacy);
          if (mdText != null) mdName = legacy;
        }
      }
      final obFolder = await readObsidianAttachmentFolder(dirUri);
      String? oldAudioRel;
      if (audioEnabled && (row['audio_path']?.toString() ?? '').isNotEmpty) {
        final subdir = resolveAudioSubdir(obFolder);
        final wavName = _baseName(row['audio_path'].toString());
        oldAudioRel = subdir.isEmpty ? wavName : '$subdir/$wavName';
      }
      var oldImageRels = const <String>[];
      if (audioEnabled) {
        final imgSubdir = resolveImageSubdir(obFolder);
        oldImageRels = (await _collectImageNames(
          row,
        )).map((n) => imgSubdir.isEmpty ? n : '$imgSubdir/$n').toList();
      }
      final moved = await _moveToArchiveFolder(
        dirUri: dirUri,
        mdName: mdName,
        marker: markerArchived,
        existingMd: mdText,
        regenRow: row,
        oldAudioRel: oldAudioRel,
        oldImageRels: oldImageRels,
      );
      if (!moved) {
        print('🔍 [MarkdownExport] 归档移入失败（md 留在根目录）: $mdName');
      }
    } catch (e) {
      print('🔍 [MarkdownExport] 归档移入处理异常（不影响归档本身）: $e');
    }
  }

  static Future<void> onDiaryUnarchived(int id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final dirUri = prefs.getString(exportDirPrefKey);
      if (dirUri == null) return;
      final db = DbHelper();
      final row = await db.getDiaryById(id);
      if (row == null) return;
      if ((row['content']?.toString() ?? '').isEmpty) return;
      final mdName = _storedMdName(row);
      final folderMd = '$archiveFolderName/$mdName';
      final folderText = await SafExtAccess.readText(dirUri, folderMd);

      if (folderText != null) {
        String newMd = _stripMarker(folderText);
        final obFolder = await readObsidianAttachmentFolder(dirUri);
        String? movedWavRel;
        if ((row['audio_path']?.toString() ?? '').isNotEmpty &&
            (prefs.getBool(audioExportPrefKey) ?? false)) {
          final subdir = resolveAudioSubdir(obFolder);
          final wavName = _baseName(row['audio_path'].toString());
          final targetRel = subdir.isEmpty ? wavName : '$subdir/$wavName';
          final bytes = await SafExtAccess.readBinary(
            dirUri,
            '$archiveFolderName/$wavName',
          );
          if (bytes != null) {
            final ok = await SafExtAccess.write(
              dirUri,
              targetRel,
              'audio/wav',
              bytes,
            );
            if (ok) {
              movedWavRel = targetRel;
              await SafExtAccess.delete(dirUri, '$archiveFolderName/$wavName');
            }
          }
          if (movedWavRel != null) {
            newMd = newMd.replaceFirst(
              '🔊 [录音](${_mdLinkPath(wavName)})',
              '🔊 [录音](${_mdLinkPath(targetRel)})',
            );
          }
        }
        if (prefs.getBool(audioExportPrefKey) ?? false) {
          final imgSubdir = resolveImageSubdir(obFolder);
          for (final name in await _collectImageNames(row)) {
            final targetRel = imgSubdir.isEmpty ? name : '$imgSubdir/$name';
            final bytes = await SafExtAccess.readBinary(
              dirUri,
              '$archiveFolderName/$name',
            );
            if (bytes == null) continue;
            final ok = await SafExtAccess.write(
              dirUri,
              targetRel,
              _imageMime(name),
              bytes,
            );
            if (!ok) continue;
            await SafExtAccess.delete(dirUri, '$archiveFolderName/$name');
            newMd = newMd.replaceFirst(
              '![图片](${_mdLinkPath(name)})',
              '![图片](${_mdLinkPath(targetRel)})',
            );
          }
        }
        final ok = await SafExtAccess.write(
          dirUri,
          mdName,
          'text/markdown',
          utf8.encode(newMd),
        );
        if (ok) {
          await db.markDiaryExported(id, fileName: mdName);
          await SafExtAccess.delete(dirUri, folderMd);
          return;
        }
      }

      String? audioLink;
      if ((prefs.getBool(audioExportPrefKey) ?? false) &&
          (row['audio_path']?.toString() ?? '').isNotEmpty) {
        final subdir = resolveAudioSubdir(
          await readObsidianAttachmentFolder(dirUri),
        );
        audioLink = await _copyAudioAttachment(dirUri, subdir, row);
      }
      final ok = await SafExtAccess.write(
        dirUri,
        mdName,
        'text/markdown',
        utf8.encode(buildMarkdown(row, audioLink: audioLink)),
      );
      if (ok) {
        await db.markDiaryExported(id, fileName: mdName);
        await SafExtAccess.delete(dirUri, folderMd);
        if ((row['audio_path']?.toString() ?? '').isNotEmpty) {
          await SafExtAccess.delete(
            dirUri,
            '$archiveFolderName/${_baseName(row['audio_path'].toString())}',
          );
        }
        for (final name in await _collectImageNames(row)) {
          await SafExtAccess.delete(dirUri, '$archiveFolderName/$name');
        }
      }
    } catch (e) {
      print('🔍 [MarkdownExport] 取消归档搬回处理异常（不影响恢复本身）: $e');
    }
  }

  static Future<void> onDiaryDeleted(
    Map<String, dynamic> row, {
    required bool deleteLinkedCalendarEvent,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool(exitMovePrefKey) ?? true)) return;
      final dirUri = prefs.getString(exportDirPrefKey);
      if (dirUri == null) return;

      final entry = await _pendingEntryOf(row);
      final archived = (row['is_archived'] as int? ?? 0) == 1;
      if (!deleteLinkedCalendarEvent) {
        await enqueuePending(prefs, entry);
        return;
      }
      if (archived) {
        final marked = await _markFolderEntry(dirUri, entry, markerDeleted);
        if (!marked) await enqueuePending(prefs, entry);
        await processPending();
        return;
      }
      final moved = await _exitMoveFromRoot(dirUri, entry);
      if (!moved) await enqueuePending(prefs, entry);
      await processPending();
    } catch (e) {
      print('🔍 [MarkdownExport] 退场移入处理异常（不影响删库）: $e');
    }
  }

  static Future<bool> _moveToArchiveFolder({
    required String dirUri,
    required String mdName,
    required String marker,
    String? existingMd,
    Map<String, dynamic>? regenRow,
    String? oldAudioRel,
    List<String> oldImageRels = const [],
  }) async {
    final initial =
        existingMd ?? (regenRow == null ? null : buildMarkdown(regenRow));
    if (initial == null || initial.isEmpty) return false;
    var mdText = initial;

    if (oldAudioRel != null && oldAudioRel.isNotEmpty) {
      final wavName = oldAudioRel.split('/').last;
      final bytes = await SafExtAccess.readBinary(dirUri, oldAudioRel);
      if (bytes != null) {
        final ok = await SafExtAccess.write(
          dirUri,
          '$archiveFolderName/$wavName',
          'audio/wav',
          bytes,
        );
        if (ok) {
          await SafExtAccess.delete(dirUri, oldAudioRel);
          mdText = mdText.replaceFirst(
            '🔊 [录音](${_mdLinkPath(oldAudioRel)})',
            '🔊 [录音](${_mdLinkPath(wavName)})',
          );
        }
      }
    }

    for (final rel in oldImageRels) {
      if (rel.isEmpty) continue;
      final name = rel.split('/').last;
      final bytes = await SafExtAccess.readBinary(dirUri, rel);
      if (bytes == null) continue;
      final ok = await SafExtAccess.write(
        dirUri,
        '$archiveFolderName/$name',
        _imageMime(name),
        bytes,
      );
      if (!ok) continue;
      await SafExtAccess.delete(dirUri, rel);
      mdText = mdText.replaceFirst(
        '![图片](${_mdLinkPath(rel)})',
        '![图片](${_mdLinkPath(name)})',
      );
    }

    final ok = await SafExtAccess.write(
      dirUri,
      '$archiveFolderName/$mdName',
      'text/markdown',
      utf8.encode(withMarker(mdText, marker)),
    );
    if (!ok) return false;
    await SafExtAccess.delete(dirUri, mdName);
    return true;
  }

  static String _entryMdName(Map<String, String> entry) {
    final stored = (entry['n'] ?? '').trim();
    return stored.isNotEmpty ? stored : legacyFileName(entry['c']);
  }

  static Future<bool> _exitMoveFromRoot(
    String dirUri,
    Map<String, String> entry,
  ) async {
    final createdAt = entry['c'];
    if (createdAt == null || createdAt.isEmpty) return true;
    var mdName = _entryMdName(entry);
    var mdText = await SafExtAccess.readText(dirUri, mdName);
    if (mdText == null) {
      final legacy = legacyFileName(createdAt);
      if (legacy != mdName) {
        mdText = await SafExtAccess.readText(dirUri, legacy);
        if (mdText != null) mdName = legacy;
      }
    }
    if (mdText == null) return true;

    String? oldAudioRel;
    final a = entry['a'] ?? '';
    if (a.isNotEmpty) {
      final subdir = resolveAudioSubdir(
        await readObsidianAttachmentFolder(dirUri),
      );
      final wavName = a.split('/').last.split('\\').last;
      oldAudioRel = subdir.isEmpty ? wavName : '$subdir/$wavName';
    }
    var oldImageRels = const <String>[];
    final iRaw = entry['i'] ?? '';
    if (iRaw.isNotEmpty) {
      try {
        final names = (jsonDecode(iRaw) as List).cast<String>();
        final imgSubdir = resolveImageSubdir(
          await readObsidianAttachmentFolder(dirUri),
        );
        oldImageRels = names
            .map((n) => imgSubdir.isEmpty ? n : '$imgSubdir/$n')
            .toList();
      } catch (_) {}
    }
    return _moveToArchiveFolder(
      dirUri: dirUri,
      mdName: mdName,
      marker: markerDeleted,
      existingMd: mdText,
      oldAudioRel: oldAudioRel,
      oldImageRels: oldImageRels,
    );
  }

  static Future<bool> _markFolderEntry(
    String dirUri,
    Map<String, String> entry,
    String marker,
  ) async {
    final createdAt = entry['c'];
    if (createdAt == null || createdAt.isEmpty) return true;
    var mdName = _entryMdName(entry);
    var folderMd = '$archiveFolderName/$mdName';
    var text = await SafExtAccess.readText(dirUri, folderMd);
    if (text == null) {
      final legacy = legacyFileName(createdAt);
      if (legacy != mdName) {
        final legacyMd = '$archiveFolderName/$legacy';
        text = await SafExtAccess.readText(dirUri, legacyMd);
        if (text != null) {
          mdName = legacy;
          folderMd = legacyMd;
        }
      }
    }
    if (text == null) return false;
    final ok = await SafExtAccess.write(
      dirUri,
      folderMd,
      'text/markdown',
      utf8.encode(_reMarker(text, marker)),
    );
    return ok;
  }

  static String withMarker(String md, String marker) {
    final lines = md.split('\n');
    for (var i = 1; i < lines.length; i++) {
      if (lines[i].trim() == '---') {
        lines.insert(i, '声物记: $marker');
        return lines.join('\n');
      }
    }
    return '声物记: $marker\n$md';
  }

  static String _reMarker(String md, String marker) {
    final lines = md.split('\n');
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].startsWith('声物记: ')) {
        lines[i] = '声物记: $marker';
        return lines.join('\n');
      }
    }
    return withMarker(md, marker);
  }

  static String _stripMarker(String md) {
    return md.split('\n').where((l) => !l.startsWith('声物记: ')).join('\n');
  }

  static Future<Map<String, String>> _pendingEntryOf(
    Map<String, dynamic> row,
  ) async {
    return {
      'c': row['created_at']?.toString() ?? '',
      'a': row['audio_path']?.toString() ?? '',
      'i': jsonEncode(await _collectImageNames(row)),
      'n': row['md_file_name']?.toString() ?? '',
    };
  }

  static Future<void> enqueuePending(
    SharedPreferences prefs,
    Map<String, String> entry,
  ) async {
    if ((entry['c'] ?? '').isEmpty) return;
    final list = prefs.getStringList(exitPendingPrefKey) ?? [];
    final encoded = jsonEncode(entry);
    final key = entry['c'];
    final kept = list.where((e) => _pendingCreatedAt(e) != key).toList();
    kept.add(encoded);
    while (kept.length > 200) {
      kept.removeAt(0);
    }
    await prefs.setStringList(exitPendingPrefKey, kept);
  }

  static String? _pendingCreatedAt(String encoded) {
    try {
      return (jsonDecode(encoded) as Map)['c']?.toString();
    } catch (_) {
      return null;
    }
  }

  static Future<void> processPending() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(exitPendingPrefKey) ?? [];
      if (list.isEmpty) return;
      if (!(prefs.getBool(exitMovePrefKey) ?? true)) return;
      final dirUri = prefs.getString(exportDirPrefKey);
      if (dirUri == null) return;

      final db = DbHelper();
      final remain = <String>[];
      for (final encoded in list) {
        final createdAt = _pendingCreatedAt(encoded);
        final entryMap = createdAt == null
            ? null
            : (jsonDecode(encoded) as Map).cast<String, String>();
        if (createdAt != null && await db.diaryExistsWithCreatedAt(createdAt)) {
          continue;
        }
        if (entryMap == null || await _exitMoveFromRoot(dirUri, entryMap)) {
          continue;
        }
        remain.add(encoded);
      }
      await prefs.setStringList(exitPendingPrefKey, remain);
    } catch (e) {
      print('🔍 [MarkdownExport] 待办清算异常: $e');
    }
  }
}
