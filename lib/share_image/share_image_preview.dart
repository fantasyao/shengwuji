import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';

import '../utils/share_image_settings.dart';
import 'share_image_card.dart';
import 'share_image_data.dart';

class ShareImagePreviewLayer extends StatefulWidget {
  const ShareImagePreviewLayer({
    super.key,
    required this.data,
    required this.initialTemplate,
    required this.onClose,
  });

  final ShareImageData data;
  final ShareImageTemplate initialTemplate;
  final VoidCallback onClose;

  @visibleForTesting
  static Future<Uint8List> Function()? debugCaptureOverride;

  @visibleForTesting
  static Future<void> Function(Uint8List pngBytes)? debugSaveOverride;

  @override
  State<ShareImagePreviewLayer> createState() => _ShareImagePreviewLayerState();
}

class _ShareImagePreviewLayerState extends State<ShareImagePreviewLayer> {
  late ShareImageTemplate _template;
  final GlobalKey _cardKey = GlobalKey();

  bool _saving = false;

  String? _feedback;
  Timer? _feedbackTimer;

  @override
  void initState() {
    super.initState();
    _template = widget.initialTemplate;
  }

  @override
  void dispose() {
    _feedbackTimer?.cancel();
    super.dispose();
  }

  void _switchTemplate(ShareImageTemplate t) {
    if (t == _template) return;
    setState(() => _template = t);
    ShareImageSettings.setTemplateId(t.id);
  }

  Future<Uint8List> _capturePngBytes() async {
    final boundary =
        _cardKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(
      pixelRatio: kShareImageExportPixelRatio,
    );
    final byteData = await image.toByteData(format: ImageByteFormat.png);
    image.dispose();
    if (byteData == null) {
      throw StateError('分享图 PNG 编码失败（toByteData 返回 null）');
    }
    return byteData.buffer.asUint8List();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final captureOverride = ShareImagePreviewLayer.debugCaptureOverride;
      final bytes = captureOverride != null
          ? await captureOverride()
          : await _capturePngBytes();
      final override = ShareImagePreviewLayer.debugSaveOverride;
      if (override != null) {
        await override(bytes);
      } else {
        final dir = await getTemporaryDirectory();
        final now = DateTime.now();
        final file = File(
          '${dir.path}'
          '/share_image_${now.year}${_pad2(now.month)}${_pad2(now.day)}'
          '_${_pad2(now.hour)}${_pad2(now.minute)}${_pad2(now.second)}.png',
        );
        await file.writeAsBytes(bytes);
        if (await Gal.hasAccess() || await Gal.requestAccess()) {
          await Gal.putImage(file.path);
        } else {
          print('❌ [ShareImagePreview] 保存分享图被拒：未授权存储权限');
          _showFeedback('未授权存储权限，无法保存');
          return;
        }
      }
      print('✓ [ShareImagePreview] 分享图已保存到相册 (${bytes.length} bytes)');
      _showFeedback('已保存到相册');
    } catch (e) {
      print('❌ [ShareImagePreview] 保存分享图失败: $e');
      _showFeedback('保存失败，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showFeedback(String text) {
    _feedbackTimer?.cancel();
    setState(() => _feedback = text);
    _feedbackTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _feedback = null);
    });
  }

  String _pad2(int v) => v.toString().padLeft(2, '0');

  Widget _buildTopButton(IconData icon, VoidCallback? onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 48,
        height: 48,
        child: Center(child: Icon(icon, size: 26, color: Colors.white)),
      ),
    );
  }

  Widget _buildTemplateChips() {
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        shrinkWrap: true,
        children: [
          for (final t in availableShareImageTemplates())
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: GestureDetector(
                key: Key('shareTemplateChip_${t.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => _switchTemplate(t),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: t == _template
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Text(
                    t.label,
                    style: TextStyle(
                      fontSize: 13,
                      color: t == _template
                          ? Colors.black
                          : Colors.white.withValues(alpha: 0.9),
                      fontWeight: t == _template
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSaveBar() {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 20,
            child: _feedback == null
                ? null
                : Text(
                    _feedback!,
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.white.withValues(alpha: 0.95),
                    ),
                  ),
          ),
          GestureDetector(
            key: const Key('shareImageSaveButton'),
            behavior: HitTestBehavior.opaque,
            onTap: _saving ? null : _save,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.save_alt,
                    size: 18,
                    color: Colors.white.withValues(alpha: _saving ? 0.5 : 1),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _saving ? '正在保存…' : '保存图片',
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.white.withValues(alpha: _saving ? 0.5 : 1),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onClose,
      behavior: HitTestBehavior.opaque,
      child: Container(
        color: const Color(0xFF161616),
        child: SafeArea(
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: _buildTopButton(Icons.close, widget.onClose),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.contain,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {},
                        child: RepaintBoundary(
                          key: _cardKey,
                          child: SizedBox(
                            width: kShareImageCardWidth,
                            child: buildShareImageCard(_template, widget.data),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              _buildTemplateChips(),
              _buildSaveBar(),
            ],
          ),
        ),
      ),
    );
  }
}

class ShareImagePreviewPage extends StatelessWidget {
  const ShareImagePreviewPage({
    super.key,
    required this.data,
    required this.initialTemplate,
  });

  final ShareImageData data;
  final ShareImageTemplate initialTemplate;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF161616),
      body: ShareImagePreviewLayer(
        data: data,
        initialTemplate: initialTemplate,
        onClose: () => Navigator.of(context).pop(),
      ),
    );
  }
}
