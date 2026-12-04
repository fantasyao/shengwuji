import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme_extension.dart';
import 'neu_widgets.dart';

class CalendarConfirmResult {
  final DateTime time;

  final bool enableAlarm;

  const CalendarConfirmResult({required this.time, required this.enableAlarm});
}

Future<CalendarConfirmResult?> showCalendarConfirmSheet(
  BuildContext context, {
  required String eventTitle,
  required DateTime initialTime,
  String? recognizedPhrase,
  bool alarmAvailable = true,
  bool defaultAlarmOn = true,
  void Function(String type)? onHaptic,
}) {
  return showModalBottomSheet<CalendarConfirmResult>(
    context: context,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    isScrollControlled: true,
    builder: (context) => CalendarConfirmSheet(
      eventTitle: eventTitle,
      initialTime: initialTime,
      recognizedPhrase: recognizedPhrase,
      alarmAvailable: alarmAvailable,
      defaultAlarmOn: defaultAlarmOn,
      onHaptic: onHaptic,
    ),
  );
}

class CalendarConfirmSheet extends StatefulWidget {
  final String eventTitle;
  final DateTime initialTime;
  final String? recognizedPhrase;
  final bool alarmAvailable;

  final bool defaultAlarmOn;

  final void Function(String type)? onHaptic;

  const CalendarConfirmSheet({
    super.key,
    required this.eventTitle,
    required this.initialTime,
    this.recognizedPhrase,
    this.alarmAvailable = true,
    this.defaultAlarmOn = true,
    this.onHaptic,
  });

  @override
  State<CalendarConfirmSheet> createState() => _CalendarConfirmSheetState();
}

class _CalendarConfirmSheetState extends State<CalendarConfirmSheet> {
  static const double _calendarMinWidth = 206;

  static const double _sideBySideChrome = 32 + 10;

  static const double _stackedTimeWheelHeight = 106;

  static const double _compactDayRowHeight = 40;

  static const double _calendarHeaderHeight = 52;

  static double _timeWheelWidth(bool is24h) => is24h ? 176 : 240;

  static double _wideThreshold(bool is24h) =>
      _sideBySideChrome + _calendarMinWidth + _timeWheelWidth(is24h);

  late DateTime _selectedTime;
  late bool _enableAlarm;

  late final DateTime _clampedInitialDate;

  @override
  void initState() {
    super.initState();
    _selectedTime = widget.initialTime;
    _enableAlarm = widget.alarmAvailable && widget.defaultAlarmOn;
    final now = DateTime.now();
    final firstDate = DateTime(now.year - 1);
    final lastDate = DateTime(now.year + 5);
    _clampedInitialDate = widget.initialTime.isBefore(firstDate)
        ? firstDate
        : (widget.initialTime.isAfter(lastDate)
              ? lastDate
              : widget.initialTime);
  }

  void _applyDate(DateTime date) {
    setState(() {
      _selectedTime = DateTime(
        date.year,
        date.month,
        date.day,
        _selectedTime.hour,
        _selectedTime.minute,
      );
    });
    widget.onHaptic?.call('tick');
  }

  void _applyTimeOfDay(DateTime dt) {
    setState(() {
      _selectedTime = DateTime(
        _selectedTime.year,
        _selectedTime.month,
        _selectedTime.day,
        dt.hour,
        dt.minute,
      );
    });
    widget.onHaptic?.call('tick');
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isNeu =
        Theme.of(context).extension<AppThemeExtension>()?.isNeumorphic ?? false;
    final now = DateTime.now();
    final is24h = MediaQuery.of(context).alwaysUse24HourFormat;
    final wide = MediaQuery.of(context).size.width > _wideThreshold(is24h);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '添加日历提醒',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              if (widget.recognizedPhrase != null)
                _buildHintRow(
                  Icons.alarm_on,
                  '识别到：${widget.recognizedPhrase}（可在日历上调整）',
                  colorScheme.primary,
                ),
              if (!widget.alarmAvailable)
                _buildHintRow(
                  Icons.notifications_off_outlined,
                  '未授予通知权限，响铃不可用（仅日历事件）',
                  colorScheme.outline,
                ),
              const SizedBox(height: 8),
              Text(
                widget.eventTitle,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 12),
              if (wide)
                _buildSideBySidePickers(colorScheme, now, is24h, isNeu)
              else
                _buildStackedPickers(colorScheme, now, isNeu),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('calendar_confirm_ok'),
                      onPressed: () => Navigator.of(context).pop(
                        CalendarConfirmResult(
                          time: _selectedTime,
                          enableAlarm: _enableAlarm,
                        ),
                      ),
                      child: const Text('添加到日历'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSideBySidePickers(
    ColorScheme colorScheme,
    DateTime now,
    bool is24h,
    bool isNeu,
  ) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _buildCalendarPicker(colorScheme, now, isNeu)),
          const SizedBox(width: 10),
          SizedBox(
            width: _timeWheelWidth(is24h),
            child: _buildTimeWheelPicker(colorScheme, now),
          ),
        ],
      ),
    );
  }

  Widget _buildStackedPickers(
    ColorScheme colorScheme,
    DateTime now,
    bool isNeu,
  ) {
    return Column(
      children: [
        _buildCalendarPicker(colorScheme, now, isNeu),
        const SizedBox(height: 10),
        SizedBox(
          height: _stackedTimeWheelHeight,
          child: _buildTimeWheelPicker(colorScheme, now),
        ),
      ],
    );
  }

  Widget _buildCalendarPicker(
    ColorScheme colorScheme,
    DateTime now,
    bool isNeu,
  ) {
    final textScale =
        MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 3.0).scale(14) /
        14;
    final compact = textScale <= 1.3;
    return Container(
      decoration: _pickerBoxDecoration(colorScheme),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          SizedBox(
            height: compact
                ? _calendarHeaderHeight + _compactDayRowHeight * 7
                : null,
            child: CalendarDatePicker(
              key: const ValueKey('calendar_confirm_calendar'),
              initialDate: _clampedInitialDate,
              firstDate: DateTime(now.year - 1),
              lastDate: DateTime(now.year + 5),
              onDateChanged: _applyDate,
            ),
          ),
          Positioned(
            right: 14,
            bottom: 0,
            height: _compactDayRowHeight,
            child: _buildInlineAlarmToggle(colorScheme, isNeu),
          ),
        ],
      ),
    );
  }

  Widget _buildInlineAlarmToggle(ColorScheme colorScheme, bool isNeu) {
    final enabled = widget.alarmAvailable;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled
          ? () => setState(() => _enableAlarm = !_enableAlarm)
          : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 6, right: 4),
            child: Text(
              '响铃',
              style: TextStyle(
                fontSize: 12,
                color: _enableAlarm
                    ? colorScheme.onSurfaceVariant
                    : colorScheme.outline,
              ),
            ),
          ),
          if (isNeu)
            NeuSwitch(
              value: _enableAlarm,
              onChanged: enabled
                  ? (v) => setState(() => _enableAlarm = v)
                  : null,
            )
          else
            Align(
              widthFactor: 0.75,
              heightFactor: 0.75,
              child: Transform.scale(
                scale: 0.75,
                child: Switch(
                  value: _enableAlarm,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: enabled
                      ? (v) => setState(() => _enableAlarm = v)
                      : null,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTimeWheelPicker(ColorScheme colorScheme, DateTime now) {
    return Container(
      decoration: _pickerBoxDecoration(colorScheme),
      clipBehavior: Clip.antiAlias,
      child: CupertinoDatePicker(
        key: const ValueKey('calendar_confirm_picker'),
        mode: CupertinoDatePickerMode.time,
        use24hFormat: MediaQuery.of(context).alwaysUse24HourFormat,
        minuteInterval: 1,
        initialDateTime: widget.initialTime,
        onDateTimeChanged: _applyTimeOfDay,
      ),
    );
  }

  BoxDecoration _pickerBoxDecoration(ColorScheme colorScheme) {
    return BoxDecoration(
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
      borderRadius: BorderRadius.circular(12),
    );
  }

  Widget _buildHintRow(IconData icon, String text, Color color) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              style: TextStyle(fontSize: 12, color: color),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
