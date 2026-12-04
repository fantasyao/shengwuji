import 'dart:developer';
import 'dart:io';
import '../db_helper.dart';
import '../sync/cloud_sync_service.dart';
import '../text_processor.dart';

class OverlayDataClient {
  final DbHelper _dbHelper = DbHelper();

  late final CloudSyncService _cloudSyncService = CloudSyncService(
    dbHelper: _dbHelper,
    processor: TextProcessor(),
  );

  Future<List<Map<String, dynamic>>> getDiaries({
    bool pinnedFirst = false,
  }) async {
    try {
      final list = await _dbHelper.getDiaries(pinnedFirst: pinnedFirst);
      final mutable = list.map((row) => Map<String, dynamic>.of(row)).toList();
      print('📥 [OverlayDataClient] queryDiaries 返回 ${mutable.length} 条');
      return mutable;
    } catch (e, stack) {
      print('❌ [OverlayDataClient] 直连查询 diary 失败: $e');
      log('queryDiaries error', error: e, stackTrace: stack);
      rethrow;
    }
  }

  Future<List<String>> getDiaryImagePaths(Map<String, dynamic> diary) async {
    final paths = <String>[];
    final own = diary['image_path'] as String?;
    if (own != null && own.isNotEmpty) paths.add(own);
    final uuid = diary['sync_uuid'] as String?;
    if (uuid != null && uuid.isNotEmpty) {
      try {
        for (final row in await _dbHelper.getDiaryImages(uuid)) {
          final path = row['image_path'] as String?;
          if (path != null && path.isNotEmpty) paths.add(path);
        }
      } catch (e) {
        print('⚠️ [OverlayDataClient] 查询图片列表失败: $e');
      }
    }
    return paths;
  }

  Future<void> archiveDiary(int id) async {
    try {
      await _dbHelper.archiveDiary(id);
      print('📦 [OverlayDataClient] archiveDiary($id) 成功');
    } catch (e, stack) {
      print('❌ [OverlayDataClient] 直连归档 diary($id) 失败: $e');
      log('archiveDiary error', error: e, stackTrace: stack);
      rethrow;
    }
  }

  Future<void> restoreDiary(int id) async {
    try {
      await _dbHelper.restoreDiary(id);
      print('📤 [OverlayDataClient] restoreDiary($id) 成功');
    } catch (e, stack) {
      print('❌ [OverlayDataClient] 直连恢复 diary($id) 失败: $e');
      log('restoreDiary error', error: e, stackTrace: stack);
      rethrow;
    }
  }

  Future<void> setDiaryPinned(int id, bool pinned) async {
    try {
      await _dbHelper.setDiaryPinned(id, pinned);
      print('📌 [OverlayDataClient] setDiaryPinned($id, $pinned) 成功');
    } catch (e, stack) {
      print('❌ [OverlayDataClient] 直连置顶 diary($id) 失败: $e');
      log('setDiaryPinned error', error: e, stackTrace: stack);
      rethrow;
    }
  }

  Future<void> deleteDiary(
    int id,
    String? audioPath, {
    String? imagePath,
  }) async {
    try {
      await _dbHelper.deleteDiary(id);
      if (audioPath != null && audioPath.isNotEmpty) {
        try {
          await File(audioPath).delete();
        } catch (e) {
          print('⚠️ [OverlayDataClient] 删除录音文件失败（库行已删）: $e');
        }
      }
      if (imagePath != null && imagePath.isNotEmpty) {
        try {
          await File(imagePath).delete();
        } catch (e) {
          print('⚠️ [OverlayDataClient] 删除截图附件失败（库行已删）: $e');
        }
      }
      print('🗑️ [OverlayDataClient] deleteDiary($id) 成功');
    } catch (e, stack) {
      print('❌ [OverlayDataClient] 直连删除 diary($id) 失败: $e');
      log('deleteDiary error', error: e, stackTrace: stack);
      rethrow;
    }
  }

  Future<int> insertDiary(String content) async {
    try {
      final id = await _dbHelper.insertDiary(
        content,
        audioPath: null,
        duration: null,
      );
      print('📝 [OverlayDataClient] insertDiary 成功 id=$id');
      return id;
    } catch (e, stack) {
      print('❌ [OverlayDataClient] 直连插入 diary 失败: $e');
      log('insertDiary error', error: e, stackTrace: stack);
      rethrow;
    }
  }

  Future<void> deleteDiaryRowOnly(int id) async {
    try {
      await _dbHelper.deleteDiary(id, deleteLinkedCalendarEvent: false);
      print('🗑️ [OverlayDataClient] deleteDiaryRowOnly($id) 成功（音频/日历事件保留待窗口）');
    } catch (e, stack) {
      print('❌ [OverlayDataClient] 直连删除 diary 行($id) 失败: $e');
      log('deleteDiaryRowOnly error', error: e, stackTrace: stack);
      rethrow;
    }
  }

  Future<int> restoreDeletedDiary(Map<String, dynamic> row) async {
    try {
      final newId = await _dbHelper.restoreDeletedDiary(row);
      print('↩️ [OverlayDataClient] restoreDeletedDiary 成功 newId=$newId');
      return newId;
    } catch (e, stack) {
      print('❌ [OverlayDataClient] 直连恢复 diary 行失败: $e');
      log('restoreDeletedDiary error', error: e, stackTrace: stack);
      rethrow;
    }
  }

  Future<void> deleteAudioFile(String? audioPath) async {
    if (audioPath == null || audioPath.isEmpty) return;
    try {
      await File(audioPath).delete();
      print('🗑️ [OverlayDataClient] 删除录音文件成功: $audioPath');
    } catch (e) {
      print('⚠️ [OverlayDataClient] 删除录音文件失败: $e');
    }
  }

  Future<CloudSyncResult> syncFromCloud() async {
    log('☁️ [OverlayDataClient] 下拉刷新触发云同步');
    return _cloudSyncService.sync();
  }

  Future<void> deleteImageFile(String? imagePath) async {
    if (imagePath == null || imagePath.isEmpty) return;
    try {
      await File(imagePath).delete();
      print('🗑️ [OverlayDataClient] 删除截图附件成功: $imagePath');
    } catch (e) {
      print('⚠️ [OverlayDataClient] 删除截图附件失败: $e');
    }
  }
}
