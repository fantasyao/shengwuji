import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AlarmRingingNotifier extends ChangeNotifier {
  bool _ringing = false;

  bool get ringing => _ringing;

  Future<void> restoreOnce() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('is_alarm_ringing') ?? false) {
      if (!_ringing) {
        _ringing = true;
        notifyListeners();
      }
    }
  }

  void handleNativeEvent(String method) {
    final bool? value = switch (method) {
      'onAlarmRinging' => true,
      'onAlarmStopped' => false,
      _ => null,
    };
    if (value != null && value != _ringing) {
      _ringing = value;
      notifyListeners();
    }
  }

  void markStopped() {
    if (_ringing) {
      _ringing = false;
      notifyListeners();
    }
  }
}
