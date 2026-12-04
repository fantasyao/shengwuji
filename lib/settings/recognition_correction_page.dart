import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../correction/correction_config.dart';
import '../db_helper.dart';
import '../hotword/phoneme_corrector.dart';
import '../text_processor.dart';
import '../theme/app_theme_extension.dart';
import '../widgets/correction_pairs_page.dart';
import 'settings_widgets.dart';

class RecognitionCorrectionPage extends StatefulWidget {
  const RecognitionCorrectionPage({
    super.key,
    required this.processor,
    required this.dbHelper,
  });

  final TextProcessor processor;
  final DbHelper dbHelper;

  @override
  State<RecognitionCorrectionPage> createState() =>
      _RecognitionCorrectionPageState();
}

class _RecognitionCorrectionPageState extends State<RecognitionCorrectionPage> {
  final TextEditingController _hotwordController = TextEditingController();
  int _correctionPairCount = 0;
  bool _phonemeEnabled = true;
  double _phonemeThreshold = PhonemeHotwordConfig.defaultThreshold;

  @override
  void initState() {
    super.initState();
    _loadHotwords();
    _loadCorrectionPairCount();
    _loadPhonemeConfig();
  }

  @override
  void dispose() {
    _hotwordController.dispose();
    super.dispose();
  }

  Future<void> _loadHotwords() async {
    final text = await widget.processor.getLocalContent();
    if (mounted) setState(() => _hotwordController.text = text);
  }

  Future<void> _loadCorrectionPairCount() async {
    final pairs = await widget.dbHelper.getAllCorrectionPairs();
    if (mounted) setState(() => _correctionPairCount = pairs.length);
  }

  Future<void> _loadPhonemeConfig() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _phonemeEnabled =
          prefs.getBool(PhonemeHotwordConfig.enabledPrefKey) ?? true;
      _phonemeThreshold = PhonemeHotwordConfig.normalizeThreshold(
        prefs.getDouble(PhonemeHotwordConfig.thresholdPrefKey) ??
            PhonemeHotwordConfig.defaultThreshold,
      );
    });
  }

  Future<void> _updatePhonemeConfig({bool? enabled, double? threshold}) async {
    final prefs = await SharedPreferences.getInstance();
    if (enabled != null) {
      await prefs.setBool(PhonemeHotwordConfig.enabledPrefKey, enabled);
      _phonemeEnabled = enabled;
    }
    if (threshold != null) {
      await prefs.setDouble(PhonemeHotwordConfig.thresholdPrefKey, threshold);
      _phonemeThreshold = threshold;
    }
    await widget.processor.reloadPhonemeConfig();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    return Scaffold(
      backgroundColor: ext.scaffoldBackground,
      appBar: AppBar(
        title: Text(
          "识别与修正",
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
          const SettingsSectionTitle("动态热词替换"),
          SettingsCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: buildSettingsSwitchTile(
                    context,
                    title: const Text('音素匹配热词', style: TextStyle(fontSize: 15)),
                    subtitle: Text(
                      '按发音匹配：识别结果与热词读音相似度超过阈值才替换，'
                      '识别写法稍有出入也能命中；关闭后退回逐字精确替换',
                      style: TextStyle(fontSize: 12, color: ext.textHint),
                    ),
                    value: _phonemeEnabled,
                    onChanged: (v) => _updatePhonemeConfig(enabled: v),
                  ),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Row(
                    children: [
                      Text('替换阈值', style: TextStyle(fontSize: 15)),
                      const Spacer(),
                      Text(
                        _phonemeThreshold.toStringAsFixed(2),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: ext.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                Slider(
                  value: _phonemeThreshold,
                  min: PhonemeHotwordConfig.minThreshold,
                  max: PhonemeHotwordConfig.maxThreshold,
                  divisions:
                      ((PhonemeHotwordConfig.maxThreshold -
                                  PhonemeHotwordConfig.minThreshold) *
                              100)
                          .round(),
                  label: _phonemeThreshold.toStringAsFixed(2),
                  onChanged: (v) => setState(() => _phonemeThreshold = v),
                  onChangeEnd: (v) => _updatePhonemeConfig(threshold: v),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                Padding(
                  padding: ext.isNeumorphic
                      ? const EdgeInsets.fromLTRB(16, 8, 16, 8)
                      : EdgeInsets.zero,
                  child: buildSettingsFieldShell(
                    context,
                    field: TextField(
                      controller: _hotwordController,
                      maxLines: 5,
                      decoration: InputDecoration(
                        filled: !ext.isNeumorphic,
                        fillColor: ext.cardBackground,
                        hintText: "错词 = 正词 / 目标 | 别名 (每行一个)",
                        hintStyle: TextStyle(color: ext.textHint, fontSize: 13),
                        contentPadding: const EdgeInsets.all(16),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(15),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: buildSettingsPrimaryButton(
                    context,
                    icon: Icons.save_rounded,
                    label: "保存并更新热词",
                    minHeight: 50,
                    onPressed: () async {
                      await widget.processor.saveContent(
                        _hotwordController.text,
                      );
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text("✅ 热词已保存生效")),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: Text(
                    '支持三种写法（每行一条，# 开头为注释）：\n'
                    '「错词 = 正词」逐字精确替换，同时按发音匹配；\n'
                    '「目标 | 别名 | 别名」多个别名写法都替换为第一个词，'
                    '可用作语音快捷短语（说别名上屏目标）；\n'
                    '「目标」单独一行，发音相似即替换。\n'
                    '单字热词容易误替换，命中时只会提示、不会自动改。',
                    style: TextStyle(
                      fontSize: 12,
                      color: ext.textHint,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          const SettingsSectionTitle("智能修正学习"),
          SettingsCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _buildCorrectionEntry(),
                const Divider(height: 1, indent: 16, endIndent: 16),
                FutureBuilder<bool>(
                  future: SharedPreferences.getInstance().then(
                    (prefs) =>
                        prefs.getBool(CorrectionConfig.enabledPrefKey) ?? true,
                  ),
                  builder: (context, snapshot) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: buildSettingsSwitchTile(
                        context,
                        title: const Text(
                          '同音词上下文纠错',
                          style: TextStyle(fontSize: 15),
                        ),
                        subtitle: Text(
                          '识别到「智谱/质朴」「事物/事务」这类同音词时，'
                          '结合上下文自动选择正确的写法；拿不准时保持原文不改',
                          style: TextStyle(fontSize: 12, color: ext.textHint),
                        ),
                        value: snapshot.data ?? true,
                        onChanged: (v) async {
                          final prefs = await SharedPreferences.getInstance();
                          await prefs.setBool(
                            CorrectionConfig.enabledPrefKey,
                            v,
                          );
                          setState(() {});
                        },
                      ),
                    );
                  },
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: Text(
                    '你在日记或存物品时手动修改识别文字，app 会记住「识别错误 → 你改成的文字」，'
                    '下次识别再出现相同错误时提示一键修正。与上方热词的区别：热词自动替换，'
                    '修正对每次先征求你同意。同音词纠错（如「质朴公司」自动改成「智谱公司」）'
                    '不走这张表，它按上下文判断并只在很有把握时才自动改，你的手动修改会帮它越学越准。',
                    style: TextStyle(
                      fontSize: 12,
                      color: ext.textHint,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCorrectionEntry() {
    return SettingsEntryRow(
      icon: Icons.auto_fix_high_outlined,
      title: '修正对管理',
      subtitle: _correctionPairCount > 0
          ? '已学到 $_correctionPairCount 条，点击查看/删除'
          : '暂无学习记录，点击了解详情',
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => CorrectionPairsPage(processor: widget.processor),
          ),
        );
        _loadCorrectionPairCount();
      },
    );
  }
}

int countHotwordLines(String content) {
  return content.split('\n').where((line) => line.trim().isNotEmpty).length;
}
