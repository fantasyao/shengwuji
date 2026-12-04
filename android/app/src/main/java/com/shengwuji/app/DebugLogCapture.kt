package com.shengwuji.app

import android.content.Context
import android.os.Build
import android.os.Process
import java.io.BufferedReader
import java.io.BufferedWriter
import java.io.File
import java.io.FileWriter
import java.io.InputStreamReader
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * 调试模式 logcat 全量抓取（2026-11-08 用户设想落地）。
 *
 * 背景：现有日志体系是「各处主动调 log()/NativeRuntimeLog 精挑细选」，每加
 * 功能要手动补日志代码，且 Dart zone 拦截对 async 回调里的 print 有已知遗漏
 * （app_logger.dart 头注释）。而电脑上 adb 能看到的本应用日志（Flutter 引擎的
 * Dart print、Kotlin println、sherpa_onnx 等 native 库日志）全部经过 logcat——
 * 本类在 App 进程内起 `logcat` 子进程流式读取**本进程**日志，全量落盘。
 * release 包同样有效（Dart print 在 release 也进 logcat，tag=flutter）；主 App /
 * 悬浮窗 / 语音 Provider 各 engine 同进程同 pid，一并抓到。
 *
 * 权限边界：Android 4.1 起第三方 App 无 READ_LOGS，只能读到**自己 UID** 的日志
 * ——`--pid=<myPid>` 过滤（minSdk 24 > 该参数要求的 API 24），恰好就是要的范围。
 * 与 adb 的差距：① 原生 crash 瞬间抓取进程一起死，crash 现场拿不到；② 进程被
 * 系统杀死时抓取中断，已落盘内容不丢，下次进程启动经 resumeIfEnabled 自动续抓。
 *
 * 落盘 cacheDir/debug_logcat.txt（与 AppLogger 同目录，导出时由
 * AppLogger.exportAndShare 合进单个快照）。按大小轮转（区别于 Dart/Native 侧
 * 按行数压缩——logcat 行数不可控且无需保诊断置顶，全量原始行不该被重写）：
 * 超过 ROTATE_BYTES 时滚成 .old（旧 .old 直接删），导出两段都读。
 *
 * 开关真值源 = SharedPreferences「flutter.debug_log_capture」（Dart 侧
 * utils/debug_log_capture.dart 写入），本类只执行不落盘开关——进程随时可能被
 * 杀，Application.onCreate 的 resumeIfEnabled 每次冷启按落盘值重放。
 *
 * 铁律：任何失败只吞掉，绝不抛——resumeIfEnabled 跑在 Application.onCreate，
 * 抛异常会连带 App 无法启动。
 */
object DebugLogCapture {

    private const val FILE_NAME = "debug_logcat.txt"
    private const val PREF_KEY = "flutter.debug_log_capture"

    /** 单文件上限：全量 logcat 体积不可控（Flutter engine 帧日志很吵），滚 .old 保底 */
    private const val ROTATE_BYTES = 8L * 1024 * 1024

    private val lock = Any()
    // ⚠️ 必须写全限定 java.lang.Process：文件已 import android.os.Process
    //（myPid 用），裸 Process 会指到 android.os.Process，与 ProcessBuilder
    // .start() 返回的 java.lang.Process 类型冲突
    private var proc: java.lang.Process? = null
    private var readerThread: Thread? = null
    private var writer: BufferedWriter? = null
    private var outFile: File? = null
    private var outBytes = 0L

    @Volatile
    private var running = false

    private val timeFormat = SimpleDateFormat("yyyy-MM-dd HH:mm:ss.SSS", Locale.US)

    /** 进程入口重放：开关开着则续抓（Application.onCreate 调用） */
    fun resumeIfEnabled(context: Context) {
        try {
            val on = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .getBoolean(PREF_KEY, false)
            if (on) setEnabled(context, true)
        } catch (_: Exception) {
        }
    }

    /** 开关执行（不写 prefs）。失败返回 false，Dart 侧据此回滚开关状态。 */
    fun setEnabled(context: Context, enable: Boolean): Boolean = synchronized(lock) {
        return try {
            if (enable) {
                if (running) return true
                startLocked(context)
            } else {
                stopLocked()
            }
            true
        } catch (e: Exception) {
            println("⚠️ [DebugLogCapture] setEnabled($enable) 失败: ${e.message}")
            false
        }
    }

    /** 当前是否在抓（Dart 侧不依赖此值做状态，仅诊断用） */
    fun isRunning(): Boolean = synchronized(lock) { running }

    // ==================== 内部实现（调用方已持 lock） ====================

    private fun startLocked(context: Context) {
        val dir = context.cacheDir
        val file = File(dir, FILE_NAME)
        if (file.exists() && file.length() > ROTATE_BYTES) rotateToOld(file)

        outFile = file
        outBytes = if (file.exists()) file.length() else 0L
        writer = BufferedWriter(FileWriter(file, true))

        writeHeaderLine(
            "=== 调试模式 logcat 抓取开始 ${timeFormat.format(Date())} | " +
                "${Build.MANUFACTURER} ${Build.MODEL} | SDK ${Build.VERSION.SDK_INT} | pid=${Process.myPid()} ==="
        )

        // 环形缓冲回填：开启瞬间 dump 一次已有日志（上限取决于缓冲大小，几百 KB 级），
        // 让「复现前刚发生的操作」也进文件；之后起实时流
        backfillLocked()

        val p = try {
            ProcessBuilder("logcat", "-v", "time", "--pid=${Process.myPid()}")
                .redirectErrorStream(true)
                .start()
        } catch (e: Exception) {
            writeHeaderLine("=== logcat 子进程启动失败: ${e.message}，抓取未开启 ===")
            closeWriterLocked()
            throw e
        }
        proc = p
        running = true
        readerThread = Thread {
            readLoop(p)
        }.apply {
            name = "debug-logcat-capture"
            isDaemon = true
            start()
        }
        println("🐛 [DebugLogCapture] 调试模式日志抓取已开启 → $file")
    }

    /** `logcat -d` 回填环形缓冲（-d = dump 后退出，不清缓冲） */
    private fun backfillLocked() {
        var p: java.lang.Process? = null
        try {
            p = ProcessBuilder("logcat", "-d", "-v", "time", "--pid=${Process.myPid()}")
                .redirectErrorStream(true)
                .start()
            val reader = BufferedReader(InputStreamReader(p.inputStream, Charsets.UTF_8))
            writeHeaderLine("=== 以下为开启瞬间 ring buffer 回填（最近历史，量有限） ===")
            while (true) {
                val line = reader.readLine() ?: break
                writeLine(line)
            }
            writeHeaderLine("=== 回填结束，以下为实时流 ===")
        } catch (_: Exception) {
            writeHeaderLine("=== ring buffer 回填失败（不影响实时流） ===")
        } finally {
            try { p?.destroy() } catch (_: Exception) {}
        }
    }

    /** 实时流读取循环（子线程）。EOF/异常只写中断标记，不重试不抛。 */
    private fun readLoop(p: java.lang.Process) {
        try {
            val reader = BufferedReader(InputStreamReader(p.inputStream, Charsets.UTF_8))
            while (true) {
                val line = reader.readLine() ?: break
                if (!synchronized(lock) { running }) break
                synchronized(lock) { writeLine(line) }
            }
        } catch (_: Exception) {
        } finally {
            synchronized(lock) {
                if (running) {
                    running = false
                    writeHeaderLine("=== logcat 流中断（进程被杀或子进程退出） ===")
                    closeWriterLocked()
                }
            }
        }
    }

    private fun stopLocked() {
        if (!running && proc == null) {
            closeWriterLocked()
            return
        }
        running = false
        val p = proc
        proc = null
        try { p?.destroy() } catch (_: Exception) {}
        try { readerThread?.join(1000) } catch (_: Exception) {}
        synchronizedWrite("=== 调试模式 logcat 抓取结束 ${timeFormat.format(Date())} ===")
        closeWriterLocked()
        println("🐛 [DebugLogCapture] 调试模式日志抓取已关闭")
    }

    /** 追加一行（含大小轮转检查）。调用方必须持 lock。 */
    private fun writeLine(line: String) {
        val w = writer ?: return
        try {
            w.write(line)
            w.write("\n")
            outBytes += line.length + 1
            if (outBytes > ROTATE_BYTES) {
                val f = outFile ?: return
                w.flush()
                w.close()
                rotateToOld(f)
                outFile = f
                writer = BufferedWriter(FileWriter(f, true))
                outBytes = 0L
            }
        } catch (_: Exception) {
        }
    }

    /** 带会话语义的头行（空行分隔，便于肉眼分段） */
    private fun writeHeaderLine(line: String) {
        synchronizedWrite("")
        synchronizedWrite(line)
    }

    private fun synchronizedWrite(line: String) {
        synchronized(lock) { writeLine(line) }
    }

    private fun closeWriterLocked() {
        try { writer?.flush() } catch (_: Exception) {}
        try { writer?.close() } catch (_: Exception) {}
        writer = null
    }

    /** 当前文件滚成 .old（旧 .old 直接删——只保一代，导出合并两段足够排查用） */
    private fun rotateToOld(file: File) {
        try {
            val old = File(file.parentFile, file.name + ".old")
            if (old.exists()) old.delete()
            if (!file.renameTo(old)) {
                file.delete()
            }
        } catch (_: Exception) {
        }
    }
}
