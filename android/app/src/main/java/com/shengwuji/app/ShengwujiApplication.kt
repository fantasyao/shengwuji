package com.shengwuji.app

import android.app.Application

/// 进程入口兜底：进程启动时清 is_recording 录音互斥标志。
/// 该标志由本进程内 Flutter（主 App 或 overlay engine）写入、无障碍服务读取；
/// 进程死亡（崩溃/被杀）时 true 会永久残留，导致下次语音速记被误判
/// “主 APP 录音中”让位（2026-08-29 SIGABRT 崩溃后真实发生）。
/// 进程刚启动时本进程绝无录音在进行，清零无竞态。
class ShengwujiApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
            .edit()
            .putBoolean("flutter.is_recording", false)
            .apply()
        // 调试模式 logcat 抓取续跑（开关真值源 = Dart 侧 prefs）。放在进程入口
        // 而非 MainActivity.onCreate：无障碍服务单独拉起进程（不开 App）时
        // 音量键链路的日志也要抓得到。内部全吞异常，绝不让启动挂掉。
        DebugLogCapture.resumeIfEnabled(this)
        // 录音输入「自动」档的距离传感器常驻监听（缓存状态，录音时零等待）。
        // 放进程入口而非 Activity：无障碍服务单独拉起进程时也要生效。
        ProximitySensor.ensureStarted(this)
    }
}
