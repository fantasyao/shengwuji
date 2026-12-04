import 'package:shared_preferences/shared_preferences.dart';

class CloudSyncDataVersion {
  CloudSyncDataVersion._();

  static const String dataVersionKey = 'cloud_sync_data_version';

  static const String syncedVersionKey = 'cloud_sync_synced_data_version';

  static Future<void> bump() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final current = prefs.getInt(dataVersionKey) ?? 0;
      await prefs.setInt(dataVersionKey, current + 1);
    } catch (_) {}
  }

  static int current(SharedPreferences prefs) =>
      prefs.getInt(dataVersionKey) ?? 0;

  static Future<void> markSynced() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    await prefs.setInt(syncedVersionKey, current(prefs));
  }

  static bool hasPending({
    required bool hasLastSync,
    required int? syncedVersion,
    required int currentVersion,
  }) {
    if (!hasLastSync) return false;
    return syncedVersion == null || currentVersion > syncedVersion;
  }
}
