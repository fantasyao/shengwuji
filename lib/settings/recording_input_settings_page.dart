import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme_extension.dart';
import '../utils/recording_input.dart';
import 'settings_widgets.dart';

class RecordingInputSettingsPage extends StatefulWidget {
  const RecordingInputSettingsPage({super.key});

  @override
  State<RecordingInputSettingsPage> createState() =>
      _RecordingInputSettingsPageState();
}

class _RecordingInputSettingsPageState
    extends State<RecordingInputSettingsPage> {
  static const _channel = MethodChannel('com.shengwuji.app/app');

  RecordingInputMode _mode = RecordingInputMode.auto;
  RecordingInputStatus? _status;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final status = await readRecordingInputStatus(channel: _channel);
    if (mounted) {
      setState(() {
        _mode = status.mode;
        _status = status;
      });
    }
  }

  Future<void> _save(RecordingInputMode mode) async {
    setState(() => _mode = mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(RecordingInputMode.prefKey, mode.name);
    print('🎙️ [RecordingInput] 设置档位=${mode.name}');
    await _load();
  }

  String get _sensorLine {
    final status = _status;
    if (status == null) return '正在读取距离传感器…';
    if (!status.hasProximitySensor) {
      return '本机没有距离传感器：自动档固定使用手机麦克风';
    }
    return status.proximityCovered ? '距离传感器：已遮挡（放兜里 / 贴近身体）' : '距离传感器：未遮挡';
  }

  String get _hint {
    switch (_mode) {
      case RecordingInputMode.builtin:
        return '始终用手机麦克风：戴蓝牙耳机时也不会切到耳机麦。'
            '注意：有线耳机在部分机型上系统会强制走耳机麦，App 只能尽量请求，无法完全覆盖';
      case RecordingInputMode.headset:
        return '始终用耳机麦克风：连蓝牙耳机时会短暂切走耳机里的音乐（走通话信道）；'
            '没连耳机时仍用手机麦克风';
      default:
        return '自动（推荐）：手机被遮挡（放兜里、贴近身体）时用耳机麦克风，'
            '否则用手机麦克风';
    }
  }

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    return Scaffold(
      backgroundColor: ext.scaffoldBackground,
      appBar: AppBar(
        title: Text(
          '录音输入',
          style: TextStyle(color: ext.textPrimary, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        systemOverlayStyle: ext.isDarkOverlay
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const SettingsSectionTitle('使用哪路麦克风'),
          SettingsCard(child: _buildModeSelector(ext)),
          const SizedBox(height: 24),

          const SettingsSectionTitle('传感器状态'),
          SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.sensors, size: 16, color: ext.textSecondary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _sensorLine,
                        style: TextStyle(
                          color: ext.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.mic_none, size: 16, color: ext.textSecondary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _status == null
                            ? '当前实际：读取中…'
                            : '当前实际：${_status!.effective.label}',
                        style: TextStyle(
                          color: ext.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh, size: 16),
                    label: const Text('重新检测'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          const SettingsSectionTitle('说明'),
          SettingsCard(
            child: Text(
              '本设置只影响 App 内的录音：主界面录音、日记、清单查询、搬家模式\n'
              '和悬浮窗语音速记。外部输入法（如 fcitx5 语音输入）由输入法自己\n'
              '录音，不受本设置影响。\n\n'
              'Android 同一时刻基本只有一条录音通路，无法“两份同时录、再挑好\n'
              '的”；这里是在开麦前选一路。自动档不会增加录音延迟：距离传感器\n'
              '在后台常驻监听，开麦前只读缓存结果。',
              style: TextStyle(color: ext.textHint, fontSize: 11, height: 1.6),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModeSelector(AppThemeExtension ext) {
    const options = [
      (RecordingInputMode.auto, '自动（推荐）', Icons.auto_awesome),
      (RecordingInputMode.builtin, '手机麦克风', Icons.smartphone),
      (RecordingInputMode.headset, '耳机麦克风', Icons.headset_mic),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: options.map((opt) {
            final (mode, label, icon) = opt;
            return buildSettingsChoiceChip(
              context,
              icon: icon,
              label: Text(label),
              selected: _mode == mode,
              onTap: () => _save(mode),
            );
          }).toList(),
        ),
        const SizedBox(height: 6),
        Text(_hint, style: TextStyle(color: ext.textHint, fontSize: 11)),
      ],
    );
  }
}
