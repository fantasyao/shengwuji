import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../online_asr/online_asr_config.dart';
import '../online_asr/online_asr_upgrade.dart';
import '../online_asr/online_asr_usage.dart';
import '../online_asr/online_transcriber.dart';
import '../theme/app_theme_extension.dart';
import '../utils/wav_file.dart';
import 'settings_widgets.dart';

class OnlineAsrSettingsPage extends StatefulWidget {
  const OnlineAsrSettingsPage({super.key});

  @override
  State<OnlineAsrSettingsPage> createState() => _OnlineAsrSettingsPageState();
}

class _OnlineAsrSettingsPageState extends State<OnlineAsrSettingsPage> {
  bool _enabled = false;
  bool _obscureKey = true;
  bool _obscureSecretKey = true;
  bool _testing = false;
  OnlineAsrProvider _provider = OnlineAsrProvider.openai;

  OnlineAsrUsage _usage = const OnlineAsrUsage();

  final _keyController = TextEditingController();
  final _baseUrlController = TextEditingController();
  final _modelController = TextEditingController();

  final _tencentAppIdController = TextEditingController();
  final _tencentSecretIdController = TextEditingController();
  final _tencentSecretKeyController = TextEditingController();

  bool get _isTencent => _provider == OnlineAsrProvider.tencent;

  Timer? _saveDebounce;

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    _keyController.dispose();
    _baseUrlController.dispose();
    _modelController.dispose();
    _tencentAppIdController.dispose();
    _tencentSecretIdController.dispose();
    _tencentSecretKeyController.dispose();
    super.dispose();
  }

  Future<void> _loadConfig() async {
    final cfg = await OnlineAsrConfig.load();
    final usage = await OnlineAsrUsageStore.load(cfg.provider);
    if (!mounted) return;
    setState(() {
      _enabled = cfg.enabled;
      _provider = cfg.provider;
      _keyController.text = cfg.apiKey;
      _baseUrlController.text = cfg.baseUrl;
      _modelController.text = cfg.model;
      _tencentAppIdController.text = cfg.tencent.appId;
      _tencentSecretIdController.text = cfg.tencent.secretId;
      _tencentSecretKeyController.text = cfg.tencent.secretKey;
      _usage = usage;
    });
  }

  Future<void> _refreshUsage() async {
    final usage = await OnlineAsrUsageStore.load(_provider);
    if (mounted) setState(() => _usage = usage);
  }

  void _scheduleSave() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 600), _saveNow);
  }

  Future<void> _saveNow() async {
    await OnlineAsrConfig.save(
      enabled: _enabled,
      provider: _provider,
      baseUrl: _baseUrlController.text,
      model: _modelController.text,
      apiKey: _keyController.text,
      tencent: TencentAsrCredentials(
        appId: _tencentAppIdController.text,
        secretId: _tencentSecretIdController.text,
        secretKey: _tencentSecretKeyController.text,
      ),
    );
    print(
      '🔧 [Settings] online_asr saved: enabled=$_enabled provider=${_provider.id} '
      'baseUrl=${_baseUrlController.text.trim()} model=${_modelController.text.trim()}',
    );
  }

  Future<void> _openUrl(String url) async {
    try {
      final ok = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (!ok && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('打开失败，请手动访问: $url')));
      }
    } catch (e) {
      print('⚠️ [OnlineAsr] 打开链接失败: $e');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('打开失败，请手动访问: $url')));
      }
    }
  }

  Future<String?> _runTest() async {
    final dir = await getTemporaryDirectory();
    final pcm = Uint8List(16000);
    final wavPath = await writeWavFile(
      pcm,
      p.join(dir.path, 'online_asr_test.wav'),
    );
    try {
      final transcriber = OnlineTranscriber();
      final text = await transcriber.transcribeFile(
        wavPath,
        baseUrl: _baseUrlController.text.trim(),
        apiKey: _keyController.text.trim(),
        model: _modelController.text.trim(),
        provider: _provider,
        tencent: TencentAsrCredentials(
          appId: _tencentAppIdController.text.trim(),
          secretId: _tencentSecretIdController.text.trim(),
          secretKey: _tencentSecretKeyController.text.trim(),
        ),
      );
      await OnlineAsrUsageStore.record(_provider, audioSeconds: 0.5);
      return text;
    } finally {
      try {
        File(wavPath).deleteSync();
      } catch (_) {}
    }
  }

  Future<void> _onTestPressed() async {
    if (_testing) return;
    await _saveNow();
    final cfg = await OnlineAsrConfig.load();
    if (!cfg.isUsable) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isTencent
                  ? '请先填写 APPID / SecretId / SecretKey 并打开开关'
                  : '请先填写 API Key 并打开开关',
            ),
          ),
        );
      }
      return;
    }
    setState(() => _testing = true);
    try {
      final text = await _runTest();
      await _refreshUsage();
      if (mounted) {
        final preview = (text == null || text.trim().isEmpty)
            ? '（静音音频，返回空文本属正常）'
            : '返回文本：${text.trim()}';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ 连接成功$preview'),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      print('🌐 [Settings] 在线识别测试失败: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('❌ 测试失败：$e'),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    return Scaffold(
      backgroundColor: ext.scaffoldBackground,
      appBar: AppBar(
        title: const Text('在线识别'),
        backgroundColor: ext.scaffoldBackground,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.cloud_done_outlined,
                      size: 20,
                      color: ext.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '本地兜底，在线升级',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: ext.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '录音仍会先用本地模型立刻出结果；随后把这段录音上传到你填写的'
                  '服务商做在线转写，结果更准时自动替换，替换不会覆盖你手动改过的'
                  '内容。网络不通时录音打上「待优化」标记，联网后自动补跑。',
                  style: TextStyle(
                    fontSize: 13,
                    color: ext.textSecondary,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '⚠️ 开启即表示你同意把录音上传到下方填写的服务商。'
                  '不填 API Key 或关闭开关，一切保持纯本地，录音不出设备。',
                  style: TextStyle(
                    fontSize: 13,
                    color: ext.textHint,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.vpn_key_outlined, size: 20, color: ext.primary),
                    const SizedBox(width: 8),
                    Text(
                      '如何获取 API Key',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: ext.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '在下面任意一家服务商注册账号 → 控制台创建密钥 → 复制粘贴到下方。'
                  '腾讯云需要 APPID、SecretId、SecretKey 三项，且要先在语音识别'
                  '控制台开通服务。点按可直达密钥页面：',
                  style: TextStyle(
                    fontSize: 13,
                    color: ext.textSecondary,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 4),
                _buildProviderLink(
                  ext,
                  '硅基流动（默认 · 注册送免费额度 · 国内直连）',
                  'https://cloud.siliconflow.cn/account/ak',
                ),
                _buildProviderLink(
                  ext,
                  '阿里云百炼（qwen3-asr-flash · 有免费额度）',
                  'https://bailian.console.aliyun.com/?apiKey=1#/api-key',
                ),
                _buildProviderLink(
                  ext,
                  '火山引擎（豆包录音识别 · 语音控制台创建应用取 Key）',
                  'https://console.volcengine.com/speech/app',
                ),
                _buildProviderLink(
                  ext,
                  '腾讯云（录音文件识别极速版 · 取 APPID/SecretId/SecretKey）',
                  'https://console.cloud.tencent.com/cam/capi',
                ),
                const SizedBox(height: 4),
                Text(
                  'Key 只保存在本机加密存储，不会随日记同步或备份上传。'
                  '讯飞暂不支持（其文件转写是异步任务制，不适合短录音秒回场景）。',
                  style: TextStyle(fontSize: 12, color: ext.textHint),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SettingsCard(
            padding: EdgeInsets.zero,
            child: SwitchListTile(
              title: Text(
                '启用在线识别',
                style: TextStyle(fontSize: 15, color: ext.textPrimary),
              ),
              subtitle: Text(
                _enabled ? '已开启 · 新录音将自动尝试在线升级' : '关闭 · 纯本地识别',
                style: TextStyle(fontSize: 12, color: ext.textHint),
              ),
              value: _enabled,
              activeColor: ext.primary,
              onChanged: (v) {
                setState(() => _enabled = v);
                _scheduleSave();
              },
            ),
          ),
          const SizedBox(height: 12),
          SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildLabel(ext, '服务商'),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: ext.divider),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<OnlineAsrProvider>(
                      value: _provider,
                      isExpanded: true,
                      items: [
                        for (final p in OnlineAsrProvider.values)
                          DropdownMenuItem(
                            value: p,
                            child: Text(
                              _providerLabel(p),
                              style: TextStyle(
                                fontSize: 14,
                                color: ext.textPrimary,
                              ),
                            ),
                          ),
                      ],
                      onChanged: (p) async {
                        if (p == null || p == _provider) return;
                        _saveDebounce?.cancel();
                        setState(() {
                          _provider = p;
                          _baseUrlController.text = p.defaultBaseUrl;
                          _modelController.text = p.defaultModel;
                          _usage = const OnlineAsrUsage();
                        });
                        if (p == OnlineAsrProvider.tencent &&
                            _tencentAppIdController.text.isEmpty &&
                            _tencentSecretIdController.text.isEmpty &&
                            _tencentSecretKeyController.text.isEmpty) {
                          final cred =
                              await OnlineAsrConfig.loadTencentCredentials();
                          if (!mounted) return;
                          setState(() {
                            _tencentAppIdController.text = cred.appId;
                            _tencentSecretIdController.text = cred.secretId;
                            _tencentSecretKeyController.text = cred.secretKey;
                          });
                        }
                        final usage = await OnlineAsrUsageStore.load(p);
                        if (!mounted) return;
                        setState(() => _usage = usage);
                        _scheduleSave();
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (_isTencent) ...[
                  _buildLabel(ext, 'APPID'),
                  TextField(
                    controller: _tencentAppIdController,
                    autofillHints: const [],
                    keyboardType: TextInputType.number,
                    style: TextStyle(fontSize: 14, color: ext.textPrimary),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '125xxxxxxx',
                      hintStyle: TextStyle(fontSize: 14, color: ext.textHint),
                    ),
                    onChanged: (_) => _scheduleSave(),
                  ),
                  const SizedBox(height: 16),
                  _buildLabel(ext, 'SecretId'),
                  TextField(
                    controller: _tencentSecretIdController,
                    autofillHints: const [],
                    style: TextStyle(fontSize: 14, color: ext.textPrimary),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'AKID...',
                      hintStyle: TextStyle(fontSize: 14, color: ext.textHint),
                    ),
                    onChanged: (_) => _scheduleSave(),
                  ),
                  const SizedBox(height: 16),
                  _buildLabel(ext, 'SecretKey（加密存储在本机，不上传）'),
                  TextField(
                    controller: _tencentSecretKeyController,
                    obscureText: _obscureSecretKey,
                    autofillHints: const [],
                    style: TextStyle(fontSize: 14, color: ext.textPrimary),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '••••••••',
                      hintStyle: TextStyle(fontSize: 14, color: ext.textHint),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureSecretKey
                              ? Icons.visibility_off
                              : Icons.visibility,
                          size: 20,
                          color: ext.textHint,
                        ),
                        onPressed: () => setState(
                          () => _obscureSecretKey = !_obscureSecretKey,
                        ),
                      ),
                    ),
                    onChanged: (_) => _scheduleSave(),
                  ),
                  const SizedBox(height: 16),
                  _buildLabel(ext, '识别引擎'),
                  TextField(
                    controller: _modelController,
                    autofillHints: const [],
                    style: TextStyle(fontSize: 14, color: ext.textPrimary),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '16k_zh',
                      hintStyle: TextStyle(fontSize: 14, color: ext.textHint),
                    ),
                    onChanged: (_) => _scheduleSave(),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '接口地址固定为 ${OnlineAsrProvider.tencent.defaultBaseUrl}。'
                    '≤60 秒的录音自动走「一句话识别」，超过走「录音文件识别极速版」'
                    '——两个接口的免费额度分开计，短录音失败会自动回落极速版。'
                    '16k_zh 为中文通用引擎；16k_zh-PY 为中英粤；16k_zh_en 为'
                    '中英粤+方言大模型引擎（仅极速版支持，短录音会回落）。',
                    style: TextStyle(fontSize: 12, color: ext.textHint),
                  ),
                ] else ...[
                  _buildLabel(ext, 'API Key（加密存储在本机）'),
                  TextField(
                    controller: _keyController,
                    obscureText: _obscureKey,
                    autofillHints: const [],
                    style: TextStyle(fontSize: 14, color: ext.textPrimary),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'sk-...',
                      hintStyle: TextStyle(fontSize: 14, color: ext.textHint),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureKey ? Icons.visibility_off : Icons.visibility,
                          size: 20,
                          color: ext.textHint,
                        ),
                        onPressed: () =>
                            setState(() => _obscureKey = !_obscureKey),
                      ),
                    ),
                    onChanged: (_) => _scheduleSave(),
                  ),
                  const SizedBox(height: 16),
                  _buildLabel(ext, '接口地址'),
                  TextField(
                    controller: _baseUrlController,
                    autofillHints: const [],
                    keyboardType: TextInputType.url,
                    style: TextStyle(fontSize: 14, color: ext.textPrimary),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: _provider.defaultBaseUrl,
                      hintStyle: TextStyle(fontSize: 14, color: ext.textHint),
                    ),
                    onChanged: (_) => _scheduleSave(),
                  ),
                  const SizedBox(height: 16),
                  _buildLabel(ext, '模型名'),
                  TextField(
                    controller: _modelController,
                    autofillHints: const [],
                    style: TextStyle(fontSize: 14, color: ext.textPrimary),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: _provider.defaultModel,
                      hintStyle: TextStyle(fontSize: 14, color: ext.textHint),
                    ),
                    onChanged: (_) => _scheduleSave(),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '清空地址/模型会回落到当前服务商的默认值；硅基流动一项也'
                    '兼容任何 OpenAI 格式的服务商（改地址即可）。',
                    style: TextStyle(fontSize: 12, color: ext.textHint),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _testing ? null : _onTestPressed,
                    icon: _testing
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.network_check, size: 18),
                    label: Text(_testing ? '正在测试…' : '发送测试请求'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ext.primary,
                      side: BorderSide(color: ext.primary),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () {
                    OnlineAsrUpgrade.instance.processPendingQueue();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已开始补跑「待优化」条目')),
                      );
                    }
                  },
                  child: Text(
                    '立即补跑待优化条目',
                    style: TextStyle(fontSize: 13, color: ext.primary),
                  ),
                ),
                Text(
                  '「待优化」= 录音时网络不通或在线请求失败，本地结果已可用，'
                  '联网后会自动用在线结果替换（补跑每条最多尝试 5 次）。',
                  style: TextStyle(
                    fontSize: 12,
                    color: ext.textHint,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.bar_chart_rounded, size: 20, color: ext.primary),
                    const SizedBox(width: 8),
                    Text(
                      '本月用量',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: ext.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _usage.count == 0
                      ? '本月还没有在线识别记录'
                      : '已识别 ${_usage.count} 次 · 音频累计 ${_formatUsageDuration(_usage.seconds)}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: ext.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '当前服务商：${_providerLabel(_provider)}',
                  style: TextStyle(fontSize: 12, color: ext.textHint),
                ),
                const SizedBox(height: 6),
                Text(
                  '成功返回才计 1 次（失败不计），时长是本次上传音频的长度，'
                  '含设置页测试请求。按本机日期自然月统计、各服务商分开累计；'
                  '按次与按时长计费请分别对照，实际扣费以厂商控制台为准。',
                  style: TextStyle(
                    fontSize: 12,
                    color: ext.textHint,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatUsageDuration(int seconds) {
    if (seconds < 60) return '$seconds 秒';
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return s == 0 ? '$m 分钟' : '$m 分 $s 秒';
  }

  String _providerLabel(OnlineAsrProvider p) => switch (p) {
    OnlineAsrProvider.openai => '硅基流动（OpenAI 兼容格式，默认）',
    OnlineAsrProvider.aliyun => '阿里云百炼（qwen3-asr-flash）',
    OnlineAsrProvider.volcengine => '火山引擎（豆包 录音文件极速版）',
    OnlineAsrProvider.tencent => '腾讯云（录音文件识别极速版）',
  };

  Widget _buildLabel(AppThemeExtension ext, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(text, style: TextStyle(fontSize: 12, color: ext.textHint)),
    );
  }

  Widget _buildProviderLink(AppThemeExtension ext, String label, String url) {
    return InkWell(
      onTap: () => _openUrl(url),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(fontSize: 14, color: ext.primary),
              ),
            ),
            Icon(Icons.open_in_new, size: 16, color: ext.textHint),
          ],
        ),
      ),
    );
  }
}
