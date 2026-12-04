import 'package:flutter/material.dart';

import '../theme/app_theme_extension.dart';
import '../utils/alarm_ringtone.dart';

Future<void> showAlarmRingtoneSheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    builder: (_) => const _AlarmRingtoneSheet(),
  ).whenComplete(() {
    AlarmRingtone.stopPreview();
  });
}

class _AlarmRingtoneSheet extends StatefulWidget {
  const _AlarmRingtoneSheet();

  @override
  State<_AlarmRingtoneSheet> createState() => _AlarmRingtoneSheetState();
}

class _AlarmRingtoneSheetState extends State<_AlarmRingtoneSheet> {
  String _selected = '';
  bool _loaded = false;

  String? _customTitle;

  @override
  void initState() {
    super.initState();
    AlarmRingtone.selectedSource().then((value) {
      if (!mounted) return;
      setState(() {
        _selected = value;
        _loaded = true;
      });
      _loadCustomTitleIfNeeded(value);
    });
  }

  Future<void> _loadCustomTitleIfNeeded(String source) async {
    if (source.isEmpty || source.startsWith('builtin:')) {
      if (mounted) setState(() => _customTitle = null);
      return;
    }
    final title = await AlarmRingtone.customTitle(source);
    if (!mounted) return;
    setState(() => _customTitle = title);
  }

  Future<void> _pick(String source) async {
    setState(() => _selected = source);
    await AlarmRingtone.setSelectedSource(source);
    await _loadCustomTitleIfNeeded(source);
    await AlarmRingtone.preview(source);
  }

  Future<void> _openSystemPicker() async {
    final picked = await AlarmRingtone.openSystemPicker();
    if (!mounted) return;
    if (picked == null) return;
    await _pick(picked);
  }

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 12, 0, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '闹钟铃声',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: ext.textPrimary,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '到点响铃的声音，保存后下次响铃即生效',
                style: TextStyle(fontSize: 11, color: ext.textHint),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    _buildRow(context, ext, source: '', name: '跟随系统默认'),
                    for (final tone in AlarmRingtone.kBuiltinTones)
                      _buildRow(
                        context,
                        ext,
                        source: 'builtin:${tone.key}',
                        name: tone.name,
                      ),
                    ListTile(
                      leading: Icon(
                        Icons.library_music_outlined,
                        color: ext.textSecondary,
                      ),
                      title: const Text(
                        '从手机铃声中选择…',
                        style: TextStyle(fontSize: 14),
                      ),
                      subtitle:
                          _loaded &&
                              _selected.isNotEmpty &&
                              !_selected.startsWith('builtin:')
                          ? Text(
                              _customTitle ?? '自定义铃声',
                              style: TextStyle(
                                fontSize: 11,
                                color: ext.textHint,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            )
                          : null,
                      trailing:
                          _loaded &&
                              _selected.isNotEmpty &&
                              !_selected.startsWith('builtin:')
                          ? Icon(
                              Icons.check_circle,
                              color: ext.positiveAccent,
                              size: 20,
                            )
                          : null,
                      onTap: _openSystemPicker,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRow(
    BuildContext context,
    AppThemeExtension ext, {
    required String source,
    required String name,
  }) {
    final isCurrent = _loaded && _selected == source;
    return ListTile(
      leading: Icon(
        source.isEmpty ? Icons.system_update_alt : Icons.music_note_outlined,
        color: ext.textSecondary,
      ),
      title: Text(name, style: const TextStyle(fontSize: 14)),
      trailing: isCurrent
          ? Icon(Icons.check_circle, color: ext.positiveAccent, size: 20)
          : IconButton(
              icon: Icon(
                Icons.play_circle_outline,
                color: ext.textSecondary,
                size: 22,
              ),
              tooltip: '试听',
              onPressed: () => AlarmRingtone.preview(source),
            ),
      onTap: () => _pick(source),
    );
  }
}
