import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme_extension.dart';
import '../utils/alarm_ringtone.dart';
import '../utils/calendar_default_alarm.dart';
import '../utils/diary_markdown_export.dart';
import '../utils/diary_sync_bridge.dart';
import '../utils/note_lock_settings.dart';
import '../utils/note_unlock_session.dart';
import '../utils/share_image_settings.dart';
import '../widgets/alarm_ringtone_sheet.dart';
import 'settings_widgets.dart';

class DiaryInteractionSettingsPage extends StatefulWidget {
  const DiaryInteractionSettingsPage({super.key});

  @override
  State<DiaryInteractionSettingsPage> createState() =>
      _DiaryInteractionSettingsPageState();
}

class _DiaryInteractionSettingsPageState
    extends State<DiaryInteractionSettingsPage> {
  bool _noteLockEnabled = true;
  bool _itemTransferEnabled = true;
  bool _queryAnswerEnabled = true;
  bool _swapTapLongPress = false;
  String _alarmRingtoneSource = '';
  String? _alarmRingtoneTitle;
  bool _calendarDefaultAlarmOn = true;

  bool _mdAutoExport = true;
  bool _mdAudioExport = false;
  bool _mdExitMove = true;
  bool _hasExportDir = false;

  final TextEditingController _nicknameController = TextEditingController();
  Timer? _saveDebounce;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    _nicknameController.dispose();
    super.dispose();
  }

  void _scheduleSaveNickname() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 600), () {
      final value = _nicknameController.text;
      ShareImageSettings.setNickname(value);
      print('🔧 [Settings] share_image_nickname 已保存 (len=${value.length})');
    });
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final noteLock = await NoteLockSettings.isEnabled();
    final nickname = await ShareImageSettings.nickname();
    final ringtone = await AlarmRingtone.selectedSource();
    final defaultAlarmOn = await CalendarDefaultAlarm.defaultEnabled();
    final mdAuto =
        prefs.getBool(DiaryMarkdownExporter.autoExportPrefKey) ?? true;
    final mdAudio =
        prefs.getBool(DiaryMarkdownExporter.audioExportPrefKey) ?? false;
    final mdDelete =
        prefs.getBool(DiaryMarkdownExporter.exitMovePrefKey) ?? true;
    final hasDir =
        prefs.getString(DiaryMarkdownExporter.exportDirPrefKey) != null;
    final ringtoneTitle = ringtone.isEmpty || ringtone.startsWith('builtin:')
        ? null
        : await AlarmRingtone.customTitle(ringtone);
    if (!mounted) return;
    setState(() {
      _noteLockEnabled = noteLock;
      _itemTransferEnabled =
          prefs.getBool('diary_item_transfer_enabled') ?? true;
      _queryAnswerEnabled = prefs.getBool('diary_query_answer_enabled') ?? true;
      _swapTapLongPress =
          prefs.getBool('diary_card_swap_tap_longpress') ?? false;
      _nicknameController.text = nickname;
      _alarmRingtoneSource = ringtone;
      _alarmRingtoneTitle = ringtoneTitle;
      _calendarDefaultAlarmOn = defaultAlarmOn;
      _mdAutoExport = mdAuto;
      _mdAudioExport = mdAudio;
      _mdExitMove = mdDelete;
      _hasExportDir = hasDir;
    });
  }

  Future<void> _saveCalendarDefaultAlarm(bool enabled) async {
    setState(() => _calendarDefaultAlarmOn = enabled);
    await CalendarDefaultAlarm.setDefaultEnabled(enabled);
    print('🔧 [Settings] calendar_default_alarm_on=$enabled');
  }

  Future<void> _saveNoteLockEnabled(bool enabled) async {
    setState(() => _noteLockEnabled = enabled);
    await NoteLockSettings.setEnabled(enabled);
    if (!enabled) {
      await NoteUnlockSession.revoke();
    }
    await DiarySyncBridge.bump();
    print('🔧 [Settings] note_lock_enabled=$enabled');
  }

  Future<void> _saveItemTransferEnabled(bool enabled) async {
    setState(() => _itemTransferEnabled = enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('diary_item_transfer_enabled', enabled);
  }

  Future<void> _saveQueryAnswerEnabled(bool enabled) async {
    setState(() => _queryAnswerEnabled = enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('diary_query_answer_enabled', enabled);
  }

  Future<void> _saveSwapTapLongPress(bool enabled) async {
    setState(() => _swapTapLongPress = enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('diary_card_swap_tap_longpress', enabled);
  }

  Future<void> _saveMdAutoExport(bool enabled) async {
    setState(() => _mdAutoExport = enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(DiaryMarkdownExporter.autoExportPrefKey, enabled);
    print('🔧 [Settings] diary_md_auto_export=$enabled');
  }

  Future<void> _saveMdAudioExport(bool enabled) async {
    setState(() => _mdAudioExport = enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(DiaryMarkdownExporter.audioExportPrefKey, enabled);
    print('🔧 [Settings] diary_md_export_audio=$enabled');
  }

  Future<void> _saveMdExitMove(bool enabled) async {
    setState(() => _mdExitMove = enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(DiaryMarkdownExporter.exitMovePrefKey, enabled);
    print('🔧 [Settings] diary_md_move_on_exit=$enabled');
  }

  Future<void> _pickExportDir() async {
    final dirUri = await DiaryMarkdownExporter.requestDirectory();
    if (dirUri == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(DiaryMarkdownExporter.exportDirPrefKey, dirUri);
    print('🔧 [Settings] 导出目录已保存: $dirUri');
    if (mounted) setState(() => _hasExportDir = true);
  }

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    return Scaffold(
      backgroundColor: ext.scaffoldBackground,
      appBar: AppBar(
        title: Text(
          '日记智能与交互',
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
          const SettingsSectionTitle('隐私'),
          SettingsCard(
            child: buildSettingsSwitchTile(
              context,
              title: const Text('笔记锁定', style: TextStyle(fontSize: 13)),
              subtitle: Text(
                '随手记和悬浮窗卡片可加锁，锁屏时旁人也看不到内容。关闭后锁按钮隐藏、已锁定笔记按明文显示（锁定标记保留，重新开启恢复保护）',
                style: TextStyle(fontSize: 11, color: ext.textHint),
              ),
              value: _noteLockEnabled,
              onChanged: _saveNoteLockEnabled,
            ),
          ),
          const SizedBox(height: 24),
          const SettingsSectionTitle('智能识别与交互'),
          SettingsCard(
            child: Column(
              children: [
                buildSettingsSwitchTile(
                  context,
                  title: const Text('日记智能识别物品', style: TextStyle(fontSize: 13)),
                  subtitle: Text(
                    '识别"物品+位置"语句并显示转存按钮',
                    style: TextStyle(fontSize: 11, color: ext.textHint),
                  ),
                  value: _itemTransferEnabled,
                  onChanged: _saveItemTransferEnabled,
                ),
                buildSettingsSwitchTile(
                  context,
                  title: const Text(
                    '日记智能查询物品位置',
                    style: TextStyle(fontSize: 13),
                  ),
                  subtitle: Text(
                    '识别"XX在哪儿"语句并显示答案区',
                    style: TextStyle(fontSize: 11, color: ext.textHint),
                  ),
                  value: _queryAnswerEnabled,
                  onChanged: _saveQueryAnswerEnabled,
                ),
                const Divider(height: 1),
                buildSettingsSwitchTile(
                  context,
                  title: const Text('交换单击与双击', style: TextStyle(fontSize: 13)),
                  subtitle: Text(
                    '开启后：单击=编辑、双击=复制（默认：单击=复制、双击=编辑）；长按=大爆炸分词不受开关影响。修改后需重启 App 生效',
                    style: TextStyle(fontSize: 11, color: ext.textHint),
                  ),
                  value: _swapTapLongPress,
                  onChanged: _saveSwapTapLongPress,
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const SettingsSectionTitle('图片分享'),
          SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(left: 16, top: 12),
                  child: Text('分享图署名', style: TextStyle(fontSize: 13)),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 16, top: 4, right: 16),
                  child: Text(
                    '长按随手记/悬浮窗的 AI 对话按钮生成图片分享，卡片上显示的昵称。留空显示「我」',
                    style: TextStyle(fontSize: 11, color: ext.textHint),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                  child: TextField(
                    key: const Key('shareNicknameField'),
                    controller: _nicknameController,
                    onChanged: (_) => _scheduleSaveNickname(),
                    maxLength: 20,
                    decoration: const InputDecoration(
                      hintText: '例如：青云',
                      isDense: true,
                      border: OutlineInputBorder(),
                      counterText: '',
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const SettingsSectionTitle('闹钟提醒'),
          SettingsCard(
            child: Column(
              children: [
                buildSettingsSwitchTile(
                  context,
                  title: const Text('新建提醒默认响铃', style: TextStyle(fontSize: 13)),
                  subtitle: Text(
                    '随手记和悬浮窗新建日历提醒时，响铃开关的默认状态（弹层里仍可临时改，只影响当次）',
                    style: TextStyle(fontSize: 11, color: ext.textHint),
                  ),
                  value: _calendarDefaultAlarmOn,
                  onChanged: _saveCalendarDefaultAlarm,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(
                    Icons.notifications_active_outlined,
                    color: ext.textSecondary,
                  ),
                  title: const Text('闹钟铃声', style: TextStyle(fontSize: 13)),
                  subtitle: Text(
                    _alarmRingtoneTitle != null
                        ? '当前：自定义铃声 · ${_alarmRingtoneTitle}'
                        : '当前：${AlarmRingtone.displayName(_alarmRingtoneSource)}',
                    style: TextStyle(fontSize: 11, color: ext.textHint),
                  ),
                  trailing: Icon(Icons.chevron_right, color: ext.textSecondary),
                  onTap: () async {
                    await showAlarmRingtoneSheet(context);
                    if (context.mounted) {
                      final source = await AlarmRingtone.selectedSource();
                      final title =
                          source.isEmpty || source.startsWith('builtin:')
                          ? null
                          : await AlarmRingtone.customTitle(source);
                      if (context.mounted) {
                        setState(() {
                          _alarmRingtoneSource = source;
                          _alarmRingtoneTitle = title;
                        });
                      }
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const SettingsSectionTitle('Markdown 导出'),
          SettingsCard(
            child: Column(
              children: [
                buildSettingsSwitchTile(
                  context,
                  title: const Text('保存后自动导出', style: TextStyle(fontSize: 13)),
                  subtitle: Text(
                    '选定导出目录后（随手记页右上角导出按钮首次导出时选），随手记保存/识别完成即自动写入该文件夹，不用再点按钮。悬浮窗存的笔记在下次打开 App 时补上',
                    style: TextStyle(fontSize: 11, color: ext.textHint),
                  ),
                  value: _mdAutoExport,
                  onChanged: _saveMdAutoExport,
                ),
                const Divider(height: 1),
                buildSettingsSwitchTile(
                  context,
                  title: const Text('录音图片一并写入', style: TextStyle(fontSize: 13)),
                  subtitle: Text(
                    '导出时把录音复制到「附件目录/录音」、图片复制到「附件目录/图片」，并在笔记末尾加可点链接。目录跟随 Obsidian 设置（导出目录需选 Obsidian 库根目录才能读到；读不到时放「声物记附件/」下）。笔记退场（归档/删除）时附件随 md 一起搬进归档夹',
                    style: TextStyle(fontSize: 11, color: ext.textHint),
                  ),
                  value: _mdAudioExport,
                  onChanged: _saveMdAudioExport,
                ),
                const Divider(height: 1),
                buildSettingsSwitchTile(
                  context,
                  title: const Text(
                    '退场笔记移入归档夹',
                    style: TextStyle(fontSize: 13),
                  ),
                  subtitle: Text(
                    '归档或删除的笔记（含悬浮窗），其在导出目录的 md 和录音自动搬进「声物记归档」文件夹并打标记（已归档/已删除），根目录永远只剩活跃内容。清空历史 = 在 Obsidian 里直接清空那个文件夹；取消归档自动搬回。无删除操作，不怕误碰',
                    style: TextStyle(fontSize: 11, color: ext.textHint),
                  ),
                  value: _mdExitMove,
                  onChanged: _saveMdExitMove,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(
                    Icons.folder_outlined,
                    color: ext.textSecondary,
                  ),
                  title: const Text('导出目录', style: TextStyle(fontSize: 13)),
                  subtitle: Text(
                    _hasExportDir ? '已选定，点此更换' : '未选择（点随手记页导出按钮或这里选）',
                    style: TextStyle(fontSize: 11, color: ext.textHint),
                  ),
                  trailing: Icon(Icons.chevron_right, color: ext.textSecondary),
                  onTap: _pickExportDir,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
