import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

class BlurLoadingOverlay extends StatelessWidget {
  final String? message;

  const BlurLoadingOverlay({super.key, this.message});

  static const List<String> _loadingMessages = [
    "初始化识别引擎...",
    "日记引擎准备中...",
    "正在唤醒 SenseVoice...",
    "初始化语音识别...",
    "加载离线语音模型（约 2 秒）",
    "加载AI模型中...",
    "优化识别参数...",
  ];

  static String getRandomMessage() {
    final random = Random();
    return _loadingMessages[random.nextInt(_loadingMessages.length)];
  }

  @override
  Widget build(BuildContext context) {
    final displayMessage = message ?? getRandomMessage();

    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      bottom: 0,
      child: Material(
        color: Colors.transparent,
        child: Stack(
          children: [
            BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 15, sigmaY: 15),
              child: Container(color: Colors.white.withValues(alpha: 0.3)),
            ),

            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Opacity(
                    opacity: 0.6,
                    child: Image.asset(
                      'assets/icon/app_icon.png',
                      width: 120,
                      height: 120,
                      errorBuilder: (context, error, stackTrace) {
                        return const Icon(
                          Icons.apps,
                          size: 120,
                          color: Colors.blueGrey,
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 32),

                  Text(
                    displayMessage,
                    style: const TextStyle(
                      fontSize: 16,
                      color: Colors.black87,
                      fontWeight: FontWeight.w500,
                    ),
                  ),

                  const SizedBox(height: 16),

                  Icon(
                    Icons.hourglass_empty,
                    size: 32,
                    color: Colors.blueGrey.withValues(alpha: 0.6),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
