import 'app_logger.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'db_helper.dart';
import 'recognizer_singleton.dart';
import 'startup_logger.dart';
import 'theme/app_theme_extension.dart';

class SplashShell extends StatelessWidget {
  final Widget child;

  const SplashShell({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    final glow = ext.splashGlow;
    return Scaffold(
      backgroundColor: ext.splashBackground,
      body: Stack(
        children: [
          if (ext.splashGradient != null)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: ext.splashGradient!,
                  ),
                ),
              ),
            ),
          if (glow != null)
            Align(
              alignment: const Alignment(0, -0.5),
              child: FractionallySizedBox(
                widthFactor: 0.95,
                heightFactor: 0.42,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      radius: 1.0,
                      colors: [glow, glow.withValues(alpha: 0)],
                    ),
                  ),
                ),
              ),
            ),
          child,
        ],
      ),
    );
  }
}

class SplashScreen extends StatefulWidget {
  final Widget child;

  const SplashScreen({super.key, required this.child});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  bool _isInitializing = true;
  String _statusMessage = '正在准备...';
  double _progress = 0.0;

  bool _waitingForPermission = false;

  bool _permissionDenied = false;

  @override
  void initState() {
    super.initState();
    _doInit();
  }

  Future<void> _doInit() async {
    StartupLogger.markAppStart();
    try {
      setState(() {
        _statusMessage = '正在准备语音模型...';
        _progress = 0.0;
      });
      final sw1 = Stopwatch()..start();
      await RecognizerSingleton.preloadModelPath();
      sw1.stop();
      log("⏱️ [Splash] preloadModelPath 耗时: ${sw1.elapsedMilliseconds}ms");
      StartupLogger.log("preloadModelPath", sw1.elapsedMilliseconds);

      try {
        await DbHelper().seedVersionedTutorials();
      } catch (e) {
        log("🌱 [Splash] 说明卡片增量插入失败: $e");
      }

      final status = await Permission.microphone.status;
      log("🎤 [Splash] 麦克风权限状态: $status");
      if (status.isGranted) {
        await _finishInit();
      } else {
        if (mounted) {
          setState(() {
            _waitingForPermission = true;
            _progress = 0.5;
          });
        }
      }
    } catch (e) {
      debugPrint('启动页初始化出错: $e');
      StartupLogger.logRaw("初始化出错: $e");
      if (mounted) {
        setState(() {
          _waitingForPermission = true;
        });
      }
    }
  }

  Future<void> _onGrantPermission() async {
    setState(() {
      _waitingForPermission = false;
      _statusMessage = '请求麦克风权限...';
    });

    final sw2 = Stopwatch()..start();
    final status = await Permission.microphone.request();
    sw2.stop();
    log("⏱️ [Splash] 请求权限 耗时: ${sw2.elapsedMilliseconds}ms");
    StartupLogger.log("请求权限", sw2.elapsedMilliseconds);
    log("🎤 [Splash] 权限请求结果: $status");

    if (status.isGranted) {
      await _finishInit();
    } else {
      if (mounted) {
        setState(() {
          _permissionDenied = true;
          _waitingForPermission = true;
        });
      }
    }
  }

  Future<void> _finishInit() async {
    if (mounted) {
      setState(() {
        _progress = 1.0;
        _isInitializing = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ext = AppThemeExtension.of(context);
    if (!_isInitializing) {
      return widget.child;
    }

    if (_waitingForPermission) {
      return SplashShell(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: Image.asset(
                      'assets/icon/icon2.png',
                      width: 120,
                      height: 120,
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  '声物记',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  '一款完全离线的快捷语音日记',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xCCFFFFFF), fontSize: 14),
                ),
                const SizedBox(height: 6),
                const Text(
                  '一键记存，快捷好用。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0x99FFFFFF), fontSize: 13),
                ),
                const Text(
                  '离线识别，隐私放心。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0x99FFFFFF), fontSize: 13),
                ),
                const SizedBox(height: 48),
                const Text(
                  '使用离线语音模型在本地完成识别，不上传任何数据',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xCCFFFFFF),
                    fontSize: 15,
                    height: 1.8,
                  ),
                ),
                const Text(
                  '需要麦克风权限才能开始使用',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xCCFFFFFF),
                    fontSize: 15,
                    height: 1.8,
                  ),
                ),
                const SizedBox(height: 32),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _onGrantPermission,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: ext.splashBackground,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 0,
                    ),
                    child: const Text(
                      '授权并开始',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                if (_permissionDenied) ...[
                  const SizedBox(height: 24),
                  const Text(
                    '麦克风权限被拒绝，语音功能将无法使用',
                    style: TextStyle(color: Color(0xFFFF8A80), fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () async {
                      await openAppSettings();
                    },
                    child: const Text(
                      '前往设置开启权限',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      _finishInit();
                    },
                    child: const Text(
                      '暂时跳过',
                      style: TextStyle(color: Color(0x99FFFFFF), fontSize: 13),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return SplashShell(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Image.asset(
                  'assets/icon/icon2.png',
                  width: 120,
                  height: 120,
                ),
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              '声物记',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              '一款完全离线的快捷语音日记',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xCCFFFFFF), fontSize: 14),
            ),
            const SizedBox(height: 6),
            const Text(
              '一键记存，快捷好用。',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0x99FFFFFF), fontSize: 13),
            ),
            const Text(
              '离线识别，隐私放心。',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0x99FFFFFF), fontSize: 13),
            ),
            const SizedBox(height: 40),
            Center(
              child: SizedBox(
                width: 200,
                child: LinearProgressIndicator(
                  value: _progress,
                  backgroundColor: Colors.white24,
                  valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              _statusMessage,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}
