import 'package:flutter/services.dart';

class CalendarEventActions {
  CalendarEventActions._();

  static String channelName = 'com.shengwuji.app/app';

  static const _timeout = Duration(seconds: 5);

  static Future<void> deleteCalendarEvent(int? eventId) async {
    if (eventId == null || eventId <= 0) return;
    try {
      final ok = await MethodChannel(
        channelName,
      ).invokeMethod('deleteCalendarEvent', {'eventId': eventId});
      print('🗑️ [CalendarActions] 删除日历事件 eventId=$eventId → $ok');
    } catch (e) {
      print('⚠️ [CalendarActions] 删除日历事件失败（便签已删，日历事件保留）: $e');
    }
  }

  static Future<void> completeCalendarEvent(int? eventId) async {
    if (eventId == null || eventId <= 0) return;
    try {
      final ok = await MethodChannel(
        channelName,
      ).invokeMethod('completeCalendarEvent', {'eventId': eventId});
      print('✅ [CalendarActions] 事件转已完成 eventId=$eventId → $ok');
    } catch (e) {
      print('⚠️ [CalendarActions] 事件转已完成失败（日历事件保持原形态）: $e');
    }
  }
}
