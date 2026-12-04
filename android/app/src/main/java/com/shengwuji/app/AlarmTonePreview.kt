package com.shengwuji.app

import android.content.Context
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper

/**
 * 铃声试听器（铃声选择 sheet 的预览，2026-11-08）。
 *
 * 与真实响铃同走 STREAM_ALARM（试听音量 = 闹钟音量，与实际体验一致）；
 * 播完一段自动停（内置铃声 4~5 秒一曲，系统铃声超 10s 兜底掐断），切换
 * 试听项时先停上一个防重叠。独立于 AlarmReceiver 的响铃 MediaPlayer——
 * 试听期间若闹钟恰好触发，两路各自播放互不干扰（响铃自身会先 stopRingtone）。
 */
object AlarmTonePreview {

    private const val PREVIEW_TIMEOUT_MS = 10_000L

    private var player: MediaPlayer? = null
    private var timeoutHandler: Handler? = null
    private var timeoutRunnable: Runnable? = null

    /** 试听 source：空 = 系统默认闹钟声；builtin:/content:/file: 同响铃解析规则 */
    fun start(context: Context, source: String) {
        stop()
        try {
            val p = MediaPlayer()
            p.setAudioStreamType(AudioManager.STREAM_ALARM)
            val ok = if (source.isEmpty()) {
                p.setDataSource(context, AlarmToneSource.defaultAlarmUri())
                true
            } else {
                AlarmToneSource.setDataSource(p, context, source)
            }
            if (!ok) {
                p.release()
                println("⚠️ [AlarmTonePreview] 试听源不可用（source=$source）")
                return
            }
            p.prepare()
            p.start()
            player = p
            // 一曲播完自动停；系统铃声可能超长，10s 兜底掐断
            p.setOnCompletionListener {
                stop()
            }
            val handler = Handler(Looper.getMainLooper())
            timeoutHandler = handler
            val runnable = Runnable { stop() }
            timeoutRunnable = runnable
            handler.postDelayed(runnable, PREVIEW_TIMEOUT_MS)
            println("🔊 [AlarmTonePreview] 试听开始（source=$source）")
        } catch (e: Exception) {
            println("⚠️ [AlarmTonePreview] 试听失败（source=$source）: ${e.message}")
            stop()
        }
    }

    fun stop() {
        timeoutRunnable?.let { timeoutHandler?.removeCallbacks(it) }
        timeoutHandler = null
        timeoutRunnable = null
        player?.let {
            try {
                if (it.isPlaying) it.stop()
            } catch (_: IllegalStateException) {
                // 已停止/未就绪，直接释放
            }
            it.release()
        }
        player = null
    }
}
