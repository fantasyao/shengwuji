import '../app_logger.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show rootBundle, Clipboard, ClipboardData;
import 'package:gal/gal.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/license_service.dart';
import '../utils/pro_gate.dart';

const Color _kGoldColor = Color(0xFFD4A437);
const Color _kGoldLight = Color(0xFFFFF8E7);
const Color _kGoldBorder = Color(0xFFE6C158);

void _showFloatingTip(BuildContext context, String text) {
  final overlay = Overlay.of(context, rootOverlay: true);
  final entry = OverlayEntry(
    builder: (context) => Positioned(
      left: 24,
      right: 24,
      bottom: 120,
      child: IgnorePointer(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              text,
              style: const TextStyle(fontSize: 13, color: Colors.white),
            ),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  Future.delayed(const Duration(milliseconds: 1400), () {
    if (entry.mounted) entry.remove();
  });
}

class ProUnlockDialog extends StatefulWidget {
  const ProUnlockDialog({super.key});

  @override
  State<ProUnlockDialog> createState() => _ProUnlockDialogState();

  static Future<bool> show(BuildContext context) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => const ProUnlockDialog(),
    );
    return result ?? false;
  }
}

class _ProUnlockDialogState extends State<ProUnlockDialog> {
  bool _unlocked = false;

  int? _trialDeadlineMs;

  String? _androidId;

  static const String _kFlowText =
      '¥5 起永久解锁 Pro，多多益善、上不封顶 ✨\n'
      '能走到今天，全靠大家一点点提供各种 idea\n'
      '如果它帮你省过时间，欢迎多支持一点，让我把更新做得更快更好\n'
      '① 扫码随心付 ② 发邮件附截图 + 安卓 ID ③ 输入授权码';

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  Future<void> _loadStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final androidId = await LicenseService.getAndroidId();
    if (!mounted) return;
    setState(() {
      _unlocked =
          (prefs.getBool(ProGate.kKeyIsProUnlocked) ?? false) &&
          (prefs.getString(ProGate.kKeyLicenseCode)?.isNotEmpty ?? false);
      _trialDeadlineMs = prefs.getInt(ProGate.kKeyTrialDeadlineMs) ?? 0;
      _androidId = androidId;
    });
  }

  Future<void> _startTrial() async {
    final ok = await ProGate.startTrial();
    if (!mounted) return;
    if (!ok) {
      _showFloatingTip(context, '试用已开启过，无法重复试用');
      return;
    }
    _showFloatingTip(context, '已开启 7 天试用，Pro 功能全部解锁 ✨');
    await Future.delayed(const Duration(milliseconds: 700));
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  Future<void> _showLicenseInputSheet() async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) => const _LicenseInputSheet(),
    );
    if (ok == true && mounted) {
      setState(() => _unlocked = true);
      Navigator.of(context).pop(true);
    }
  }

  void _copyText(String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    log('✓ 已复制$label到剪贴板');
    _showFloatingTip(context, '已复制$label');
  }

  void _showPayMethodSheet() {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Text(
                '选择付款方式（¥5 起，金额自定）',
                style: TextStyle(fontSize: 14, color: Colors.blueGrey),
              ),
            ),
            _payMethodTile(
              sheetContext,
              label: '微信支付',
              icon: Icons.chat_bubble,
              iconColor: const Color(0xFF07C160),
              assetPath: 'assets/weixinpay.png',
              viewerLabel: '微信',
            ),
            _payMethodTile(
              sheetContext,
              label: '支付宝',
              icon: Icons.account_balance_wallet,
              iconColor: const Color(0xFF1677FF),
              assetPath: 'assets/alipay.png',
              viewerLabel: '支付宝',
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _payMethodTile(
    BuildContext sheetContext, {
    required String label,
    required IconData icon,
    required Color iconColor,
    required String assetPath,
    required String viewerLabel,
  }) {
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: iconColor,
        child: Icon(icon, color: Colors.white, size: 20),
      ),
      title: Text(label, style: const TextStyle(fontSize: 15)),
      trailing: const Icon(Icons.chevron_right, color: Colors.black26),
      onTap: () {
        Navigator.of(sheetContext).pop();
        _showFullScreenImage(assetPath, viewerLabel);
      },
    );
  }

  Widget _infoRow({
    required IconData icon,
    required String label,
    required String value,
    bool loading = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: _kGoldLight.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _kGoldBorder.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: _kGoldColor),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(fontSize: 11, color: Colors.black45),
                ),
                const SizedBox(height: 2),
                Text(
                  loading ? '获取中…' : value,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: loading ? Colors.black26 : Colors.black87,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (!loading)
            IconButton(
              icon: const Icon(Icons.copy, size: 18, color: Colors.black45),
              tooltip: '复制$label',
              onPressed: () => _copyText(label, value),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final trialDeadline = _trialDeadlineMs;
    final trialRemaining = trialDeadline == null || trialDeadline == 0
        ? 0
        : ((trialDeadline - DateTime.now().millisecondsSinceEpoch) /
                  Duration.millisecondsPerDay)
              .ceil();
    final trialActive = trialRemaining > 0;
    final trialUsed = trialDeadline != null && trialDeadline != 0;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      elevation: 8,
      backgroundColor: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _kGoldBorder, width: 1.5),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: const BoxDecoration(
                  color: _kGoldLight,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.workspace_premium,
                  color: _kGoldColor,
                  size: 28,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                '解锁 Pro',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: Colors.blueGrey,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                _kFlowText,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: Colors.black87,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: _kGoldLight,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _kGoldBorder),
                ),
                child: const Text(
                  '授权码一机一码，换机需重新付费授权\n请试用满意后再付费',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: _kGoldColor,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 12),
              _infoRow(
                icon: Icons.phone_android,
                label: '安卓 ID（发邮件附上）',
                value: _androidId ?? '',
                loading: _androidId == null,
              ),
              const SizedBox(height: 8),
              _infoRow(
                icon: Icons.mail,
                label: '开发者邮箱',
                value: LicenseService.kSupportEmail,
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _buildPaymentThumbnail(
                    assetPath: 'assets/weixinpay.png',
                    label: '微信',
                  ),
                  const SizedBox(width: 12),
                  _buildPaymentThumbnail(
                    assetPath: 'assets/alipay.png',
                    label: '支付宝',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: _unlocked ? null : _showPayMethodSheet,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _kGoldColor,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: Colors.grey.shade300,
                    disabledForegroundColor: Colors.grey.shade600,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(
                    _unlocked ? '✓ 已解锁，感谢支持' : '扫码支付 ¥5 起解锁',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              if (!_unlocked) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: OutlinedButton(
                    onPressed: _showLicenseInputSheet,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: _kGoldLight,
                      foregroundColor: _kGoldColor,
                      side: const BorderSide(color: _kGoldBorder),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text(
                      '输入授权码解锁',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                if (!trialUsed) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    height: 40,
                    child: OutlinedButton(
                      onPressed: _startTrial,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.blueGrey,
                        side: BorderSide(color: Colors.grey.shade300),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text(
                        '先免费试用 7 天',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                  ),
                ] else if (trialActive) ...[
                  const SizedBox(height: 8),
                  Text(
                    '试用中 · 剩余 $trialRemaining 天',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                  ),
                ],
              ],
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text(
                  '关闭',
                  style: TextStyle(color: Colors.black54, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPaymentThumbnail({
    required String assetPath,
    required String label,
  }) {
    return InkWell(
      onTap: () => _showFullScreenImage(assetPath, label),
      onLongPress: () => _savePaymentToGallery(assetPath, context),
      borderRadius: BorderRadius.circular(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 90,
            height: 90,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _kGoldBorder, width: 1),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: Image.asset(
                assetPath,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => Container(
                  color: _kGoldLight,
                  child: const Icon(
                    Icons.broken_image,
                    color: _kGoldColor,
                    size: 28,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: Colors.black54),
          ),
        ],
      ),
    );
  }

  void _showFullScreenImage(String assetPath, String label) {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.black87,
        pageBuilder: (context, animation, secondaryAnimation) =>
            _FullScreenImageViewer(assetPath: assetPath, label: label),
        transitionsBuilder: (context, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }
}

class _LicenseInputSheet extends StatefulWidget {
  const _LicenseInputSheet();

  @override
  State<_LicenseInputSheet> createState() => _LicenseInputSheetState();
}

class _LicenseInputSheetState extends State<_LicenseInputSheet> {
  final _controller = TextEditingController();
  bool _verifying = false;
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData('text/plain');
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) {
      if (!mounted) return;
      _showFloatingTip(context, '剪贴板是空的');
      return;
    }
    _controller.text = text;
    _controller.selection = TextSelection.fromPosition(
      TextPosition(offset: text.length),
    );
    if (mounted) setState(() => _errorText = null);
  }

  Future<void> _verify() async {
    final raw = _controller.text;
    if (!looksLikeLicenseCode(raw)) {
      setState(() => _errorText = '授权码格式不对（16 位字母数字，可含 - 分隔）');
      return;
    }
    setState(() {
      _verifying = true;
      _errorText = null;
    });
    final ok = await LicenseService.verifyLicense(raw);
    log('授权码校验结果：$ok');
    if (!mounted) return;
    if (ok) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(ProGate.kKeyLicenseCode, normalizeLicenseCode(raw));
      await prefs.setBool(ProGate.kKeyIsProUnlocked, true);
      if (!mounted) return;
      _showFloatingTip(context, '授权码验证通过，已永久解锁，感谢支持 ❤️');
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _verifying = false;
        _errorText = '授权码与设备不匹配，请核对邮件里的授权码与本机安卓 ID';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '输入授权码',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: Colors.blueGrey,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '授权码与设备绑定，请使用回复邮件中的授权码',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _controller,
                textCapitalization: TextCapitalization.characters,
                autofocus: true,
                style: const TextStyle(
                  fontSize: 16,
                  letterSpacing: 1.5,
                  fontWeight: FontWeight.bold,
                ),
                decoration: InputDecoration(
                  hintText: 'XXXX-XXXX-XXXX-XXXX',
                  hintStyle: TextStyle(color: Colors.grey.shade300),
                  errorText: _errorText,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: _kGoldColor),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                ),
                onSubmitted: (_) => _verifying ? null : _verify(),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _verifying ? null : _pasteFromClipboard,
                    icon: const Icon(Icons.content_paste, size: 18),
                    label: const Text('粘贴'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.blueGrey,
                      side: BorderSide(color: Colors.grey.shade300),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 44,
                      child: ElevatedButton(
                        onPressed: _verifying ? null : _verify,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _kGoldColor,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor: Colors.grey.shade300,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: _verifying
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text(
                                '验证并解锁',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                      ),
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
}

Future<void> _savePaymentToGallery(
  String assetPath,
  BuildContext context,
) async {
  try {
    if (!await Gal.hasAccess()) {
      final granted = await Gal.requestAccess();
      if (!granted) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('未授权存储权限，无法保存')));
        return;
      }
    }
    final bytes = await rootBundle.load(assetPath);
    final tempDir = await getTemporaryDirectory();
    final fileName = path.basename(assetPath);
    final tempFile = File('${tempDir.path}/$fileName');
    await tempFile.writeAsBytes(bytes.buffer.asUint8List());
    await Gal.putImage(tempFile.path);
    await tempFile.delete();
    log('✓ 付款码已保存到相册：$assetPath');
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已保存到相册，可用微信/支付宝扫一扫识别')));
  } on GalException catch (e) {
    log('✗ Gal 保存失败：${e.type.message}');
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('保存失败：${e.type.message}')));
  }
}

class _FullScreenImageViewer extends StatelessWidget {
  final String assetPath;
  final String label;

  const _FullScreenImageViewer({required this.assetPath, required this.label});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: 0.9),
      body: Stack(
        children: [
          Center(
            child: InteractiveViewer(
              maxScale: 4.0,
              child: GestureDetector(
                onTap: () => Navigator.of(context).pop(),
                onLongPress: () => _savePaymentToGallery(assetPath, context),
                child: Image.asset(
                  assetPath,
                  width: MediaQuery.of(context).size.width * 0.85,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + 12,
            left: 0,
            right: 0,
            child: Text(
              '$label · 点击关闭 · 长按保存',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            right: 12,
            child: IconButton(
              icon: const Icon(Icons.close, color: Colors.white, size: 28),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
    );
  }
}
