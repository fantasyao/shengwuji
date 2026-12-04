import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../app_logger.dart';
import '../widgets/pro_unlock_dialog.dart';

class ProGate {
  static const kKeyIsProUnlocked = 'is_pro_unlocked';

  static const kKeyLicenseCode = 'pro_license_code';

  static const kKeyTrialDeadlineMs = 'pro_trial_deadline_ms';

  static const trialDuration = Duration(days: 7);

  static Future<bool> isUnlocked() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getBool(kKeyIsProUnlocked) ?? false) &&
        (prefs.getString(kKeyLicenseCode)?.isNotEmpty ?? false);
  }

  static bool isProActiveWithPrefs(SharedPreferences prefs, {int? nowMs}) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final unlocked =
        (prefs.getBool(kKeyIsProUnlocked) ?? false) &&
        (prefs.getString(kKeyLicenseCode)?.isNotEmpty ?? false);
    if (unlocked) return true;
    final deadline = prefs.getInt(kKeyTrialDeadlineMs) ?? 0;
    return deadline > 0 && now < deadline;
  }

  static Future<bool> isProActive() async {
    final prefs = await SharedPreferences.getInstance();
    return isProActiveWithPrefs(prefs);
  }

  static int remainingTrialDaysWithPrefs(
    SharedPreferences prefs, {
    int? nowMs,
  }) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final deadline = prefs.getInt(kKeyTrialDeadlineMs) ?? 0;
    if (deadline <= now) return 0;
    return ((deadline - now) / Duration.millisecondsPerDay).ceil();
  }

  static Future<bool> startTrial() async {
    final prefs = await SharedPreferences.getInstance();
    if ((prefs.getInt(kKeyTrialDeadlineMs) ?? 0) != 0) return false;
    final deadline = DateTime.now().add(trialDuration).millisecondsSinceEpoch;
    await prefs.setInt(kKeyTrialDeadlineMs, deadline);
    log('✓ Pro 试用已开启，截止 $deadline（7 天）');
    return true;
  }

  static Future<bool> tryAccess(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    if (isProActiveWithPrefs(prefs)) return true;

    if (!context.mounted) return false;
    return ProUnlockDialog.show(context);
  }
}
