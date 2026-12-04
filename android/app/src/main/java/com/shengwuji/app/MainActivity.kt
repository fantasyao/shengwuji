package com.shengwuji.app

import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.app.AlarmManager
import android.app.ActivityManager
import android.app.KeyguardManager
import android.app.PendingIntent
import android.content.pm.PackageManager
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.VibrationEffect
import android.os.Vibrator
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.provider.AlarmClock
import android.provider.CalendarContract
import android.provider.Settings
import android.view.WindowManager
import java.security.MessageDigest
import java.util.Calendar
import java.util.TimeZone

class MainActivity: FlutterActivity() {
    private val CHANNEL = "com.shengwuji.app/app"
    private var flutterEngine: FlutterEngine? = null
    // 锁屏隐私保护：监听屏幕熄灭，清除 sticky 锁屏 flag + 退到后台
    private var screenOffReceiver: BroadcastReceiver? = null

    companion object {
        // 常驻 Flutter 通道引用：闹钟广播接收器（AlarmReceiver 等）没有 Activity 上下文，
        // 响铃开始/停止时经此向 Flutter 推事件（onAlarmRinging / onAlarmStopped），
        // 替代 Dart 侧 2 秒轮询 SharedPreferences（性能审查 Top5）。
        // Receiver 与本 Activity 同进程（Manifest 未声明 android:process），静态可达；
        // ⚠️ invokeMethod 必须在主线程调用（Receiver.onReceive / 超时 Handler 回调均在主线程）。
        @Volatile
        var flutterChannel: MethodChannel? = null

        fun notifyFlutterAlarm(ringing: Boolean, alarmId: Int) {
            flutterChannel?.invokeMethod(
                if (ringing) "onAlarmRinging" else "onAlarmStopped",
                mapOf("alarm_id" to alarmId)
            )
        }

        // ===== Pro 授权码校验（藏盐哈希短码）=====
        // 由 tools/license/gen_license.py kotlinc 生成（勿手改）；secret 明文仅存本地 secret.txt（gitignore）。
        // ⚠️ 防伪边界：secret 随 APK 分发（掩码存储、仓库开源），防伪强度为逆向门槛——挡普通用户
        // 乱输码/改布尔，不挡认真逆向；用户拍板接受（¥5 起的小额付费应用）。生成/校验工具见 tools/license/gen_license.py。
        private const val LICENSE_SECRET_MASK = 0x5A
        private const val LICENSE_SECRET_PART_A = "ODg4Ozlqbj9oaTxrbW9iO2I5az9saW0+bT4+amJoPGpt"
        private const val LICENSE_SECRET_PART_B = "OGJtbD9pbmg8Y2M5PD45aztjbm9sbjxiPGNjPmltPg=="

        private fun decodeLicenseSecret(): String {
            // XOR 自反：编码侧每字节 ^MASK，解码同 ^MASK 还原。
            // 注意 String(bytes, Charset) 构造不收 lambda——逐字节还原用 ByteArray 构造器
            val maskedBytes = android.util.Base64.decode(LICENSE_SECRET_PART_A, android.util.Base64.DEFAULT) +
                android.util.Base64.decode(LICENSE_SECRET_PART_B, android.util.Base64.DEFAULT)
            val bytes = ByteArray(maskedBytes.size) { i ->
                // toByte 截取低 8 位即还原值（sign-extend 的高位被截掉，与 and 0xFF 等价）
                (maskedBytes[i].toInt() xor LICENSE_SECRET_MASK).toByte()
            }
            return String(bytes, Charsets.UTF_8)
        }

        // 闹钟铃声系统选择器请求码（openAlarmRingtonePicker，2026-11-08）
        private const val REQUEST_PICK_ALARM_RINGTONE = 47001
    }

    /// 铃声选择器进行中的通道回执（startActivityForResult 异步，onActivityResult
    /// 落回；选中 URI 字符串或 null=用户取消/选「默认」）
    private var pendingRingtonePickerResult: MethodChannel.Result? = null

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_PICK_ALARM_RINGTONE) {
            val pending = pendingRingtonePickerResult
            pendingRingtonePickerResult = null
            if (pending == null) return
            if (resultCode != RESULT_OK) {
                println("🔕 [MainActivity] 铃声选择器取消")
                pending.success(null)
                return
            }
            // EXTRA_RINGTONE_PICKED_URI 为 null = 用户在选择器里勾了「默认声音」
            val picked = data?.getParcelableExtra<Uri>(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
            val pickedStr = picked?.toString() ?: ""
            println("🎵 [MainActivity] 铃声选择器回执: $pickedStr")
            pending.success(pickedStr)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // 处理从闹钟通知点击返回的情况（停止响铃）
        if (intent?.getStringExtra("action") == "stop_alarm") {
            val alarmId = intent?.getIntExtra("alarm_id", 0) ?: 0
            AlarmReceiver.stopAlarmCompletely(this, alarmId)
            println("🔔 [MainActivity] onCreate: 停止闹钟响铃")
        }

        // 🔥 锁屏快捷录音：若是快捷方式触发的冷启动，确认锁屏之上显示能力
        // （动态设置 setShowWhenLocked + setTurnScreenOn；
        //  不再用 Manifest 静态属性——会让用户主动打开 APP 时也绕过锁屏界面，暴露隐私）
        applyLockScreenFlagsIfNeeded(intent)

        // 处理冷启动时的快捷方式 Intent
        // 延迟执行，确保 Flutter 引擎已初始化
        savedInstanceState ?: handleShortcutIntentOnColdStart(intent)

        // 处理冷启动时的系统分享文本
        savedInstanceState ?: handleShareIntentOnColdStart(intent)

        // 🔒 锁屏隐私保护：监听屏幕熄灭，清除 sticky 锁屏 flag
        // 覆盖场景 D（录音中直接按电源键锁屏），避免点亮屏幕后绕过锁屏界面
        //
        // ⚠️ 只调用 clearLockScreenFlags()，不调用 moveTaskToBack(true)：
        //   moveTaskToBack 对"用户主动打开 APP 后息屏"的场景会造成 task 状态异常，
        //   下次点图标时 APP 短暂显示又退出（需点第二次才能正常进入）。
        //   clearLockScreenFlags() 调用 setShowWhenLocked(false) 足以保护隐私——
        //   下次点亮屏幕时 Android 会正常显示锁屏界面，不会绕过。
        //   clearLockScreenFlags() 对未设置过锁屏 flag 的 APP 是 no-op（幂等）。
        screenOffReceiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                if (intent?.action == Intent.ACTION_SCREEN_OFF) {
                    println("🔒 [MainActivity] 屏幕熄灭，清除锁屏 flag（不 moveTaskToBack，避免 task 状态异常）")
                    clearLockScreenFlags()
                }
            }
        }
        registerReceiver(screenOffReceiver, IntentFilter(Intent.ACTION_SCREEN_OFF))

        // 🙈 后台隐藏（防误杀）：设置页开关开启时，本任务不出现在多任务页
        // （prefs 即真值源——每次冷启动按落盘值重放；运行期热切换走
        //  setExcludeFromRecents 通道方法）
        applyExcludeFromRecentsIfEnabled()
    }

    /// 后台隐藏：读落盘 prefs「flutter.exclude_from_recents」，开启则应用
    private fun applyExcludeFromRecentsIfEnabled() {
        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        if (prefs.getBoolean("flutter.exclude_from_recents", false)) {
            setExcludeFromRecents(true)
            println("🙈 [MainActivity] 后台隐藏已开启：本任务不出现在多任务页")
        }
    }

    /// GKD 同款方案：对本进程全部任务设置 excludeFromRecents（Android 标准 API，无需权限）
    private fun setExcludeFromRecents(enable: Boolean) {
        val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        am.appTasks.forEach { it.setExcludeFromRecents(enable) }
    }

    override fun onDestroy() {
        // 引擎随 Activity 销毁，置空防悬挂引用（重建时 configureFlutterEngine 重新注册）
        flutterChannel = null
        screenOffReceiver?.let {
            unregisterReceiver(it)
            screenOffReceiver = null
        }
        super.onDestroy()
    }

    /**
     * 锁屏快捷录音：当 Intent 是 quick_record / quick_text_note 时，
     * 调用 setShowWhenLocked + setTurnScreenOn，确保 MainActivity 显示在锁屏界面之上。
     * - API 27+ (O_MR1)：用 Activity.setShowWhenLocked / setTurnScreenOn（官方推荐）
     * - API 26 及以下：用 Window.FLAG_SHOW_WHEN_LOCKED / FLAG_TURN_SCREEN_ON（已 deprecated 但仍工作）
     *
     * 注意：singleTop 模式下，第二次快捷方式触发走 onNewIntent，不会重新走 onCreate。
     * 所以 onNewIntent 中也要调用本方法（MainActivity 可能首次正常启动未走快捷方式路径）。
     */
    private fun applyLockScreenFlagsIfNeeded(intent: Intent?) {
        val shortcutType = extractShortcutType(intent)
        // open_diary（悬浮窗「打开随手记」按钮拉起，VolumeKeyAccessibilityService
        // openDiaryPage）不是锁屏场景，排除在 sticky 锁屏 flag 之外——setShowWhenLocked
        // 是 sticky 的，会保留到下次息屏被 ACTION_SCREEN_OFF 清除；grant_calendar
        // 沿用既有放行行为不动
        if (shortcutType == null || shortcutType == "open_diary") return

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
            println("🔒 [MainActivity] 已启用锁屏显示 (API 27+): $shortcutType")
        } else {
            @Suppress("DEPRECATION")
            window.setFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON,
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
            println("🔒 [MainActivity] 已启用锁屏显示 (API 26-): $shortcutType")
        }
    }

    /**
     * 锁屏隐私保护：清除锁屏显示 flag。
     * 仅由 ACTION_SCREEN_OFF 接收器调用（用户主动锁屏时），
     * 确保 setShowWhenLocked(true) 的 sticky 效果被移除，
     * 避免下次点亮屏幕时绕过锁屏界面。
     *
     * ⚠️ 注意：录音停止/编辑面板关闭时**不要**调用本方法——
     * 会让 APP 在锁屏之上录音后立即失去锁屏显示能力，用户看不到转写结果。
     * 实测教训：在 stopListening 中清 flag 会导致录音结束后 APP 被锁屏遮挡。
     */
    private fun clearLockScreenFlags() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(false)
            setTurnScreenOn(false)
            println("🔒 [MainActivity] 已清除锁屏显示 flag (API 27+)")
        } else {
            @Suppress("DEPRECATION")
            window.clearFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
            println("🔒 [MainActivity] 已清除锁屏显示 flag (API 26-)")
        }
    }

    private fun handleShortcutIntentOnColdStart(intent: Intent?) {
        val shortcutType = extractShortcutType(intent)
        println("🔑 [MainActivity] 冷启动快捷方式: type=$shortcutType")
        if (shortcutType == "show_overlay") {
            android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
                notifyFlutterShowOverlay()
            }, 100)
        } else if (shortcutType != null) {
            android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
                notifyFlutterShortcut(shortcutType)
            }, 100)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        this.flutterEngine = flutterEngine

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "moveTaskToBack" -> {
                    moveTaskToBack(true)
                    result.success(true)
                }
                "openAlarmApp" -> {
                    val timestamp = call.argument<Long>("timestamp") ?: 0L
                    val message = call.argument<String>("message") ?: ""
                    val success = openAlarmApp(timestamp, message)
                    result.success(success)
                }
                // 铃声试听（铃声选择 sheet 预览，STREAM_ALARM 与真实响铃同音量）
                "previewAlarmTone" -> {
                    val source = call.argument<String>("source") ?: ""
                    AlarmTonePreview.start(this, source)
                    result.success(true)
                }
                "stopAlarmTonePreview" -> {
                    AlarmTonePreview.stop()
                    result.success(true)
                }
                // 自定义铃声的真名（铃声选择 sheet 副标题 + 设置页「当前：」用）。
                // 系统铃声返回媒体标题，文件返回文件名/元数据标题；URI 已失效
                // （文件被删）或解析异常返回 null，Dart 侧兜底展示「自定义铃声」
                "getRingtoneTitle" -> {
                    val uriStr = call.argument<String>("uri") ?: ""
                    val title = try {
                        if (uriStr.isEmpty()) null
                        else RingtoneManager.getRingtone(this, Uri.parse(uriStr))?.getTitle(this)
                    } catch (e: Exception) {
                        println("⚠️ [MainActivity] 取铃声标题失败: ${e.message}")
                        null
                    }
                    println("🎵 [MainActivity] 铃声标题($uriStr) = $title")
                    result.success(title)
                }
                // 闹钟铃声设置：弹系统铃声选择器（悬浮窗无 Activity 够不着，
                // 入口统一放主 App）。选中值随回执返回 Dart（null=用户取消/选了
                // 「默认」，Dart 据此写 prefs flutter.alarm_ringtone_uri）
                "openAlarmRingtonePicker" -> {
                    val source = AlarmToneSource.selectedSource(this)
                    val intent = Intent(RingtoneManager.ACTION_RINGTONE_PICKER).apply {
                        putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_ALARM)
                        putExtra(RingtoneManager.EXTRA_RINGTONE_TITLE, "选择闹钟铃声")
                        putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, true)
                        putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, false)
                        // 预选中当前值（仅系统铃声 URI 可预选；builtin: 源跳过）
                        if (source.isNotEmpty() && !source.startsWith(AlarmToneSource.BUILTIN_SCHEME)) {
                            runCatching {
                                putExtra(RingtoneManager.EXTRA_RINGTONE_EXISTING_URI, Uri.parse(source))
                            }
                        }
                    }
                    pendingRingtonePickerResult = result
                    try {
                        startActivityForResult(intent, REQUEST_PICK_ALARM_RINGTONE)
                    } catch (e: Exception) {
                        pendingRingtonePickerResult = null
                        println("❌ [MainActivity] 拉起铃声选择器失败: ${e.message}")
                        result.success(null)
                    }
                }
                // Markdown 导出 SAF 扩展（2026-11-09）：读 .obsidian/app.json
                // （跟随 Obsidian 附件目录设置）+ 往子目录写录音附件。插件
                // persistent_user_dir_access_android 只有「选目录+写根部文件」，
                // 执行体在 SafAccessHelper；只在主 App engine 注册，悬浮窗
                // engine 调不到（悬浮窗笔记等开 App 补漏导出）
                // ⚠️ 四个 SAF 方法都走 runAsync：ContentResolver 的枚举/读写
                // 跑在主线程会堵住触摸事件分发（归档后切 tab 卡一秒的根因，
                // 见 SafAccessHelper.runAsync 注释）。结果由它回主线程回调
                "safReadText" -> {
                    val dir = call.argument<String>("dir") ?: ""
                    val path = call.argument<String>("path") ?: ""
                    SafAccessHelper.runAsync(result) {
                        SafAccessHelper.readText(this@MainActivity, dir, path)
                    }
                }
                "safWrite" -> {
                    val dir = call.argument<String>("dir") ?: ""
                    val path = call.argument<String>("path") ?: ""
                    val mime = call.argument<String>("mime") ?: "application/octet-stream"
                    val data = call.argument<ByteArray>("data") ?: ByteArray(0)
                    SafAccessHelper.runAsync(result) {
                        SafAccessHelper.write(this@MainActivity, dir, path, mime, data)
                    }
                }
                // 删 Obsidian 内文件（2026-11-09 退场移入归档夹方案：删原位置
                // 的 md/wav、取消归档时清夹内副本。Dart 侧 DiaryMarkdownExporter 把关）
                "safDelete" -> {
                    val dir = call.argument<String>("dir") ?: ""
                    val path = call.argument<String>("path") ?: ""
                    SafAccessHelper.runAsync(result) {
                        SafAccessHelper.delete(this@MainActivity, dir, path)
                    }
                }
                // 退场移入归档夹（2026-11-09）：搬 wav 读导出位置的原始字节
                //（本地源文件会被删除流程并发清掉，读导出位置才是无竞态真相源）
                "safReadBinary" -> {
                    val dir = call.argument<String>("dir") ?: ""
                    val path = call.argument<String>("path") ?: ""
                    SafAccessHelper.runAsync(result) {
                        SafAccessHelper.readBinary(this@MainActivity, dir, path)
                    }
                }
                "addCalendarEvent" -> {
                    val timestamp = call.argument<Long>("timestamp") ?: 0L
                    val title = call.argument<String>("title") ?: "提醒"
                    val enableAlarm = call.argument<Boolean>("enableAlarm") ?: true
                    // 日历逻辑在 CalendarEventHelper（与无障碍 Service 侧悬浮窗
                    // 闹钟共用，见该文件头注释——两个 FlutterEngine 通道不通）。
                    // 返回 {code, eventId}，Dart 侧按码出提示、eventId 存
                    // diary.calendar_event_id（v22）供删除/归档联动回收
                    val (code, eventId) = CalendarEventHelper.addCalendarEvent(this, timestamp, title, enableAlarm)
                    result.success(mapOf("code" to code, "eventId" to eventId))
                }
                // 便签删除联动：删日历事件 + 取消响铃闹钟（CalendarEventHelper，
                // 与 Service 侧共用；事件已不在时静默返回 false 不报错）
                "deleteCalendarEvent" -> {
                    val eventId = (call.argument<Number>("eventId") ?: 0L).toLong()
                    result.success(CalendarEventHelper.deleteCalendarEvent(this, eventId))
                }
                // 便签归档联动：事件保留，取消闹钟 + 删日历提醒 + 标题加 ✅ 前缀
                "completeCalendarEvent" -> {
                    val eventId = (call.argument<Number>("eventId") ?: 0L).toLong()
                    result.success(CalendarEventHelper.completeCalendarEvent(this, eventId))
                }
                "isAccessibilityServiceEnabled" -> {
                    val enabled = isAccessibilityServiceEnabled()
                    result.success(enabled)
                }
                // 设备诊断信息（品牌/型号/屏幕/导航模式/权限/已启用无障碍服务），
                // 悬浮窗把手不出现的问题定位用；采集口径见 DeviceDiagnostics 头注释
                "getDeviceDiagnostics" -> {
                    result.success(DeviceDiagnostics.collect(this))
                }
                // 录音输入「自动」档：距离传感器缓存状态（2026-11-24 用户要求）。
                // 只读缓存，不现场采样——采样要等回调，会把延迟加在开麦前
                "getProximityState" -> {
                    result.success(ProximitySensor.snapshot())
                }
                "openAccessibilitySettings" -> {
                    val intent = Intent(android.provider.Settings.ACTION_ACCESSIBILITY_SETTINGS)
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(intent)
                    result.success(true)
                }
                // 音量键调音量被 ROM 静默拦截时的引导跳转（2026-11-13 vivo X200 Pro
                // 排查）：厂商管控（i管家权限/媒体音量控制等）没有可编程入口，只能
                // 跳到本 App 的系统详情页，用户在「权限/电池」里找对应开关
                "openAppDetailsSettings" -> {
                    val intent = Intent(
                        android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", packageName, null)
                    )
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(intent)
                    result.success(true)
                }
                "performHaptic" -> {
                    val type = call.argument<String>("type") ?: "click"
                    performHaptic(type)
                    result.success(true)
                }
                // 快捷录音"退出即停"判定用：区分"用户离开 App"（亮屏）与
                // "锁屏快捷录音中按电源键息屏"（灭屏，录音须继续，见 DiaryTab 生命周期钩子）
                "isScreenOn" -> {
                    val pm = getSystemService(Context.POWER_SERVICE) as android.os.PowerManager
                    result.success(pm.isInteractive)
                }
                // 静音逻辑在 MediaMuteHelper（悬浮窗录音共用同一份，见该文件头注释）
                "muteMedia" -> {
                    MediaMuteHelper.mute(this)
                    result.success(true)
                }
                "restoreMedia" -> {
                    MediaMuteHelper.restore(this)
                    result.success(true)
                }
                "stopAlarmRingtone" -> {
                    // 供 Flutter 层调用：停止闹钟响铃
                    val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                    val alarmId = prefs.getInt("flutter.current_alarm_id", 0)
                    AlarmReceiver.stopAlarmCompletely(this, alarmId)
                    result.success(true)
                }
                "setIconPack" -> {
                    val packId = call.argument<String>("packId") ?: "default"
                    result.success(setIconPack(packId))
                }
                "getCurrentIconPack" -> {
                    result.success(getCurrentIconPack())
                }
                // 电脑访问服务：前台保活服务的拉起/停止（HTTP 本体在 Dart 侧
                // web_server/diary_web_server.dart，本服务只管进程优先级）
                "startDiaryServerService" -> {
                    DiaryServerService.start(this)
                    result.success(true)
                }
                "stopDiaryServerService" -> {
                    DiaryServerService.stop(this)
                    result.success(true)
                }
                // Pro 授权：取安卓 ID（用户发邮件附上，开发者据此生成授权码）
                "getAndroidId" -> {
                    result.success(getAndroidId())
                }
                // Pro 授权：校验授权码（格式预校验在 Dart 侧，这里是最终哈希比对）
                "verifyLicense" -> {
                    val code = call.argument<String>("code") ?: ""
                    result.success(verifyLicenseCode(code))
                }
                // AI 应用分享：列出桌面应用供二级页 + 号添加自定义应用（上限在 Dart 侧管）
                "getInstalledApps" -> {
                    result.success(getInstalledApps())
                }
                // 大爆炸分词层「搜索」按钮：用指定浏览器打开 URL（url_launcher 无法
                // 指定包名）。packageName 空 = 系统默认；指定包失败回退系统默认再试一次
                "openUrl" -> {
                    val url = call.argument<String>("url") ?: ""
                    val packageName = call.argument<String>("packageName") ?: ""
                    result.success(openUrl(url, packageName))
                }
                // 大爆炸分词层浏览器选择器：列出能打开网页的应用（名称+包名）
                "getInstalledBrowsers" -> {
                    result.success(getInstalledBrowsers())
                }
                // 笔记锁定：主 App（DiaryTab）发起系统认证。与悬浮窗同一条
                // NoteUnlockCoordinator 链路（锁屏中 requestDismissKeyguard /
                // 未锁屏 BiometricPrompt），结果经 flutterChannel 推 noteUnlockResult
                "requestUnlockAuth" -> {
                    result.success(NoteUnlockCoordinator.launch(this, fromOverlay = false))
                }
                // 笔记加锁前置检查：设备是否已设锁屏凭据（PIN/图案/密码）。
                // 未设置时不允许锁定笔记——锁定后没有任何认证手段能看回内容，
                // 锁定形同虚设反而误导用户（Dart 侧弹引导对话框）
                "isDeviceSecure" -> {
                    val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
                    result.success(km.isDeviceSecure)
                }
                // 引导用户去系统「安全」设置页设锁屏密码（加锁引导对话框「去设置」）
                "openSecuritySettings" -> {
                    result.success(openSecuritySettings())
                }
                // 后台隐藏（防误杀）：设置页开关切换时实时生效
                // （冷启动按 prefs 重放在 onCreate 的 applyExcludeFromRecentsIfEnabled）
                "setExcludeFromRecents" -> {
                    val enable = call.argument<Boolean>("enable") ?: false
                    setExcludeFromRecents(enable)
                    println("🙈 [MainActivity] setExcludeFromRecents: $enable")
                    result.success(true)
                }
                // 调试模式 logcat 全量抓取开关（2026-11-08）：执行体在
                // DebugLogCapture（本方法只转发）；开关持久化在 Dart 侧 prefs，
                // 进程冷启由 ShengwujiApplication.resumeIfEnabled 重放
                "setDebugLogCapture" -> {
                    val enable = call.argument<Boolean>("enable") ?: false
                    result.success(DebugLogCapture.setEnabled(this, enable))
                }
                // 设置页「立即启动悬浮窗」（2026-10-19）：经无障碍服务同进程静态实例
                // 转发（ShortcutDispatchActivity 同款链路），服务未运行返回 false
                "showOverlay" -> {
                    val service = VolumeKeyAccessibilityService.instance
                    if (service == null) {
                        result.success(false)
                    } else {
                        result.success(service.showOverlayFromSettings())
                    }
                }
                // 设置页把「调音量方式」切回自动后立即复检（2026-11-14）：经无障碍
                // 服务同进程静态实例转发；服务未运行返回 false（下次连接自检兜底）
                "reprobeVolumeAdjust" -> {
                    val service = VolumeKeyAccessibilityService.instance
                    service?.reprobeVolumeAdjustCapability()
                    result.success(service != null)
                }
                // 图标按需懒加载（列表接口不带图标，避免一次性传几百张图）
                "getAppIcon" -> {
                    val packageName = call.argument<String>("packageName") ?: ""
                    result.success(loadAppIconPng(packageName))
                }
                else -> result.notImplemented()
            }
        }
        // 注册进静态引用：供 AlarmReceiver 等无 Activity 上下文的组件推事件
        flutterChannel = channel
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)

        // 处理闹钟通知点击（singleTop 模式下 Activity 不重建，走 onNewIntent）
        if (intent.getStringExtra("action") == "stop_alarm") {
            val alarmId = intent.getIntExtra("alarm_id", 0)
            AlarmReceiver.stopAlarmCompletely(this, alarmId)
            println("🔔 [MainActivity] onNewIntent: 停止闹钟响铃")
        }

        // 🔥 锁屏快捷录音：热启动场景下确认锁屏显示能力
        // （若上次是非快捷方式启动，onCreate 未应用锁屏 flag，这里补上）
        applyLockScreenFlagsIfNeeded(intent)

        handleShortcutIntent(intent)
        handleShareIntent(intent)
    }

    private fun handleShortcutIntent(intent: Intent?) {
        val shortcutType = extractShortcutType(intent)
        println("🔑 [MainActivity] 热启动快捷方式: type=$shortcutType")
        when (shortcutType) {
            "show_overlay" -> notifyFlutterShowOverlay()
            null -> Unit
            else -> notifyFlutterShortcut(shortcutType)
        }
    }

    private fun extractShortcutType(intent: Intent?): String? {
        if (intent == null) return null

        // 新格式：自定义 action（shortcut intent，支持图标包切换后 alias 路由）
        when (intent.action) {
            "com.shengwuji.app.ACTION_QUICK_RECORD" -> return "quick_record"
            "com.shengwuji.app.ACTION_QUICK_TEXT_NOTE" -> return "quick_text_note"
        }

        // 老格式：无障碍服务发的 ACTION_VIEW + data（保持兼容）
        if (intent.dataString == "quick_record") {
            return "quick_record"
        }

        // 双击音量键触发的文本笔记快捷方式
        if (intent.dataString == "quick_text_note") {
            return "quick_text_note"
        }

        // 长按音量上键触发的悬浮窗快捷方式
        if (intent.dataString == "show_overlay") {
            return "show_overlay"
        }

        // 动态快捷方式（quick_actions 插件）
        val extras = intent.extras
        if (extras != null) {
            val type = extras.getString("type")
            if (type == "action_quick_record") return "quick_record"
            // 悬浮窗闹钟缺日历权限：无障碍 Service 拉起主 App 时携带
            // （VolumeKeyAccessibilityService requestCalendarPermission），
            // Dart 侧收到后自动弹系统授权框
            if (type == "grant_calendar") return "grant_calendar"
            // 悬浮窗「打开随手记」按钮：无障碍 Service 拉起主 App 时携带
            // （VolumeKeyAccessibilityService openDiaryPage），Dart 侧收到后
            // 切到日记页（main.dart _handleOpenDiaryPage）
            if (type == "open_diary") return "open_diary"

            val shortcutType = extras.getString("shortcutType")
            if (shortcutType == "action_quick_record") return "quick_record"
        }

        return null
    }

    private fun notifyFlutterShortcut(shortcutType: String) {
        flutterEngine?.let { engine ->
            MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
                .invokeMethod("onShortcutLaunch", shortcutType)
        }
    }

    private fun notifyFlutterShowOverlay() {
        flutterEngine?.let { engine ->
            println("🪟 [MainActivity] 通知 Flutter 显示悬浮窗")
            MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
                .invokeMethod("showOverlay", null)
        }
    }

    // ==================== 接收系统分享文本 ====================

    private fun handleShareIntentOnColdStart(intent: Intent?) {
        if (intent?.action == Intent.ACTION_SEND && intent.type == "text/plain") {
            android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
                handleShareIntent(intent)
            }, 100)
        }
    }

    private fun handleShareIntent(intent: Intent?) {
        if (intent?.action != Intent.ACTION_SEND || intent.type != "text/plain") return

        val sharedText = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim() ?: return
        if (sharedText.isEmpty()) return

        val source = getShareSource(intent)
        println("📝 [MainActivity] 接收到分享文本: ${sharedText.take(100)}, source=$source")

        // 静默直接存（2026-11-09 用户需求：分享不再打开主 App 界面）——无障碍服务
        // 在场时经临时隐藏窗落库并退后台，用户留在来源 App；服务未启用/未连接/
        // 录音中/建窗失败回退老路径（打开主 App 由 diary_tab 保存）
        if (trySaveSharedTextSilently(sharedText)) {
            intent.action = Intent.ACTION_MAIN
            intent.removeExtra(Intent.EXTRA_TEXT)
            return
        }

        notifyFlutterSharedText(sharedText, source)

        // 防止重建时重复处理
        intent.action = Intent.ACTION_MAIN
        intent.removeExtra(Intent.EXTRA_TEXT)
    }

    /**
     * 分享文本交无障碍服务静默落库（saveSharedTextSilently，机制与音量键剪贴板
     * 笔记的临时隐藏窗同款）。受理成功后立即 moveTaskToBack——MainActivity 只是
     * 分享动作的载体，不该把主 App 界面推到用户面前；悬浮窗 engine 由无障碍服务
     * 持有，退后台不影响落库。这里是分享意图触发的全新启动/前台切换，不踩
     * 「用户主动打开后息屏 moveTaskToBack」的 task 状态坑（见 screenOffReceiver 注释）。
     */
    private fun trySaveSharedTextSilently(text: String): Boolean {
        val service = VolumeKeyAccessibilityService.instance ?: return false
        if (!service.saveSharedTextSilently(text)) return false
        try {
            moveTaskToBack(true)
        } catch (e: Exception) {
            println("⚠️ [MainActivity] 分享静默落库后 moveTaskToBack 失败: $e")
        }
        return true
    }

    private fun getShareSource(intent: Intent?): String? {
        return try {
            var packageName: String? = null

            // 1. 优先 EXTRA_PACKAGE_NAME
            packageName = intent?.getStringExtra(Intent.EXTRA_PACKAGE_NAME)
            println("📝 [MainActivity] EXTRA_PACKAGE_NAME: $packageName")

            // 2. 其次 getReferrer()
            if (packageName == null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP_MR1) {
                packageName = getReferrer()?.authority
                println("📝 [MainActivity] getReferrer(): $packageName")
            }

            // 3. 最后 getCallingPackage()
            if (packageName == null) {
                packageName = getCallingPackage()
                println("📝 [MainActivity] getCallingPackage(): $packageName")
            }

            // 4. 包名转应用名
            if (packageName != null) {
                try {
                    val appInfo = packageManager.getApplicationInfo(packageName, 0)
                    packageManager.getApplicationLabel(appInfo).toString()
                } catch (e: PackageManager.NameNotFoundException) {
                    println("📝 [MainActivity] 包名解析失败: $packageName, ${e.message}")
                    null
                }
            } else {
                null
            }
        } catch (e: Exception) {
            println("📝 [MainActivity] 获取分享来源失败: ${e.message}")
            null
        }
    }

    private fun notifyFlutterSharedText(text: String, source: String?) {
        flutterEngine?.let { engine ->
            val args = mapOf("text" to text, "source" to source)
            MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
                .invokeMethod("onReceiveSharedText", args)
        }
    }

    private fun isAccessibilityServiceEnabled(): Boolean {
        // ⚠️ ENABLED_ACCESSIBILITY_SERVICES 存储格式无跨写入方保证：系统设置 UI 手动开关
        // 写全名（三星如此：pkg/pkg.Class，旧实现据此 contains 硬匹配），但覆盖安装后框架
        // 恢复配置/adb 授权等写入方可能写短格式（pkg/.Class）——框架 unflattenFromString
        // 两种都解析所以服务照常运行，硬匹配只认一种写法就误报「未开启」（2026-09 用户
        // 小米15 真机：安装后偶发设置页显示未开启但音量键功能正常，去无障碍关开一次即恢复）。
        // 对齐框架同样的解析方式：逐条 unflattenFromString 后与目标 ComponentName 比较
        val target = ComponentName(packageName, "$packageName.VolumeKeyAccessibilityService")
        val enabledServices = android.provider.Settings.Secure.getString(
            contentResolver,
            android.provider.Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
        ) ?: return false
        println("🔍 [MainActivity] 已启用的无障碍服务: $enabledServices")
        println("🔍 [MainActivity] 查找服务名: $target")
        return enabledServices.split(':').any {
            ComponentName.unflattenFromString(it) == target
        }
    }

    private fun performHaptic(type: String) {
        val vibrator = getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        if (!vibrator.hasVibrator()) return

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val effect = when (type) {
                "click" -> VibrationEffect.createPredefined(VibrationEffect.EFFECT_CLICK)
                "heavy" -> VibrationEffect.createPredefined(VibrationEffect.EFFECT_HEAVY_CLICK)
                "double" -> VibrationEffect.createPredefined(VibrationEffect.EFFECT_DOUBLE_CLICK)
                "tick" -> VibrationEffect.createPredefined(VibrationEffect.EFFECT_TICK)
                else -> VibrationEffect.createPredefined(VibrationEffect.EFFECT_CLICK)
            }
            vibrator.vibrate(effect)
        } else {
            // Android 7.x 及以下回退
            @Suppress("DEPRECATION")
            vibrator.vibrate(when (type) {
                "heavy" -> 30L
                "double" -> 30L
                else -> 15L
            })
        }
    }

    private fun openAlarmApp(timestamp: Long, message: String): Boolean {
        val calendar = Calendar.getInstance().apply {
            timeInMillis = timestamp
        }
        val hour = calendar.get(Calendar.HOUR_OF_DAY)
        val minute = calendar.get(Calendar.MINUTE)

        // 方案1：尝试使用 ACTION_SET_ALARM（三星设备可能被拒绝）
        val intent = Intent(AlarmClock.ACTION_SET_ALARM).apply {
            putExtra(AlarmClock.EXTRA_HOUR, hour)
            putExtra(AlarmClock.EXTRA_MINUTES, minute)
            putExtra(AlarmClock.EXTRA_MESSAGE, message)
            putExtra(AlarmClock.EXTRA_SKIP_UI, false)
        }

        try {
            if (intent.resolveActivity(packageManager) != null) {
                startActivity(intent)
                println("✅ 使用 ACTION_SET_ALARM 成功")
                return true
            }
        } catch (e: SecurityException) {
            println("⚠️ ACTION_SET_ALARM 被拒绝: ${e.message}")
        }

        // 方案2：降级到 ACTION_SHOW_ALARMS（显示闹钟列表）
        try {
            val showAlarmsIntent = Intent(AlarmClock.ACTION_SHOW_ALARMS)
            if (showAlarmsIntent.resolveActivity(packageManager) != null) {
                startActivity(showAlarmsIntent)
                println("✅ 降级到 ACTION_SHOW_ALARMS 成功")
                return true
            }
        } catch (e: Exception) {
            println("⚠️ ACTION_SHOW_ALARMS 失败: ${e.message}")
        }

        // 方案3：降级到启动三星时钟应用
        try {
            val launchIntent = packageManager.getLaunchIntentForPackage("com.sec.android.app.clockpackage")
            if (launchIntent != null) {
                startActivity(launchIntent)
                println("✅ 降级到启动三星时钟成功")
                return true
            }
        } catch (e: Exception) {
            println("⚠️ 启动三星时钟失败: ${e.message}")
        }

        // 方案4：降级到启动标准时钟
        try {
            val launchIntent = packageManager.getLaunchIntentForPackage("com.android.deskclock")
            if (launchIntent != null) {
                startActivity(launchIntent)
                println("✅ 降级到启动标准时钟成功")
                return true
            }
        } catch (e: Exception) {
            println("⚠️ 启动标准时钟失败: ${e.message}")
        }

        println("❌ 所有方案都失败")
        return false
    }

    // 日历写入逻辑（addCalendarEvent/scheduleAlarm/getAvailableCalendarId）已抽至
    // CalendarEventHelper——与无障碍 Service 侧悬浮窗闹钟共用；悬浮窗是独立
    // FlutterEngine，其通道调不到本 Activity 的处理器，Service 直接调同一份实现
    // ==================== Phase 4：图标包切换 ====================

    /**
     * 切换图标包：通过 setComponentEnabledSetting 启用目标组件、禁用其他。
     * ⚠️ 副作用：1-3 秒内 APP 进程会被系统杀死（Android 已知行为）。
     */
    private fun setIconPack(packId: String): Boolean {
        return try {
            val pkg = packageName
            val components = mapOf(
                "default" to ComponentName(pkg, "$pkg.MainActivity"),
                "warm"    to ComponentName(pkg, "$pkg.IconWarm"),
                "festive" to ComponentName(pkg, "$pkg.IconFestive"),
                "minimal" to ComponentName(pkg, "$pkg.IconMinimal"),
            )
            val target = components[packId] ?: run {
                println("❌ [IconPack] 未知 packId: $packId")
                return false
            }
            for ((id, comp) in components) {
                val state = if (id == packId) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                            else PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                // DONT_KILL_APP：让系统延迟杀进程，给 Flutter UI 时间显示"切换中"
                packageManager.setComponentEnabledSetting(comp, state, PackageManager.DONT_KILL_APP)
            }
            println("✅ [IconPack] 已切换到: $packId")
            true
        } catch (e: Exception) {
            println("❌ [IconPack] 切换失败: ${e.message}")
            false
        }
    }

    /**
     * 查询当前启用的图标包。
     * 检查 4 个组件的 enabled 状态。MainActivity 默认 enabled=true（DEFAULT 状态），
     * alias 默认 enabled=false（DEFAULT 状态）。
     */
    private fun getCurrentIconPack(): String {
        return try {
            val pkg = packageName
            val components = mapOf(
                "default" to ComponentName(pkg, "$pkg.MainActivity"),
                "warm"    to ComponentName(pkg, "$pkg.IconWarm"),
                "festive" to ComponentName(pkg, "$pkg.IconFestive"),
                "minimal" to ComponentName(pkg, "$pkg.IconMinimal"),
            )
            for ((id, comp) in components) {
                val state = packageManager.getComponentEnabledSetting(comp)
                val isEnabled = state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED ||
                    (state == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT && id == "default")
                if (isEnabled) return id
            }
            "default"
        } catch (e: Exception) {
            "default"
        }
    }

    // ===== Pro 授权码校验（算法与 tools/license/gen_license.py 严格一致，改动必须双侧同步）=====
    // 授权码 = base32( salt(2B随机) + SHA256("{secret}:{androidId}:{salt_hex}")[0..8] )，16 字符分组显示。
    // salt 每次随机 => 同一设备每次生成的码都不同；验证端取码内 salt 重算哈希恒时比较。

    /** 安卓 ID（恢复出厂/部分换机场景会变，授权码仅在输入瞬间与本机 ID 校验） */
    private fun getAndroidId(): String? =
        Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID)

    private fun verifyLicenseCode(rawCode: String): Boolean {
        val androidId = getAndroidId()
        if (androidId.isNullOrEmpty()) {
            println("✗ [License] 取不到安卓 ID，无法校验授权码")
            return false
        }
        // 与 Dart 侧 normalizeLicenseCode 同规则：大写、去横线/空格
        val normalized = rawCode.uppercase().replace("-", "").replace(" ", "")
        val payload = base32Decode16OrNull(normalized)
        if (payload == null) {
            println("✗ [License] 授权码格式非法（应 16 位 base32 A-Z2-7）")
            return false
        }
        val secret = decodeLicenseSecret()
        val digest = MessageDigest.getInstance("SHA-256")
            .digest("$secret:$androidId:${payload[0].toUByte().toString(16).padStart(2, '0')}${payload[1].toUByte().toString(16).padStart(2, '0')}"
                .toByteArray(Charsets.UTF_8))
        // MessageDigest.isEqual 为恒时比较，防时序侧信道
        val ok = MessageDigest.isEqual(payload.copyOfRange(2, 10), digest.copyOfRange(0, 8))
        println(if (ok) "✓ [License] 授权码校验通过" else "✗ [License] 授权码与设备不匹配")
        return ok
    }

    /** base32（RFC4648 A-Z2-7）解码恰好 16 字符 → 10 字节；含非法字符或长度不符返回 null */
    private fun base32Decode16OrNull(input: String): ByteArray? {
        if (input.length != 16) return null
        val alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"
        var buffer = 0
        var bits = 0
        val out = ByteArray(10)
        var outIdx = 0
        for (c in input) {
            val v = alphabet.indexOf(c)
            if (v < 0) return null
            buffer = (buffer shl 5) or v
            bits += 5
            if (bits >= 8) {
                out[outIdx++] = ((buffer shr (bits - 8)) and 0xFF).toByte()
                bits -= 8
            }
        }
        return out // 80 bits 整除 10 字节，无余位
    }

    // --- AI 应用分享：已安装应用枚举（Dart 侧 settings/ai_app_page.dart 调用）---
    // Android 11+ 包可见性靠 manifest 的 QUERY_ALL_PACKAGES 权限（个人分发应用，无商店政策约束）

    /** 有桌面入口的已安装应用（名称+包名），按名称排序；排除本 APP（自己跳自己无意义） */
    private fun getInstalledApps(): List<Map<String, String>> {
        val pm = packageManager
        val apps = mutableListOf<Map<String, String>>()
        val self = packageName
        for (info in pm.getInstalledApplications(PackageManager.GET_META_DATA)) {
            if (info.packageName == self) continue
            val label = info.loadLabel(pm)?.toString()?.trim() ?: continue
            if (label.isEmpty()) continue
            // 只要有桌面入口的应用——用户在桌面上找得到，跳过去才符合直觉
            if (pm.getLaunchIntentForPackage(info.packageName) == null) continue
            apps.add(mapOf("appName" to label, "packageName" to info.packageName))
        }
        val collator = java.text.Collator.getInstance(java.util.Locale.CHINA)
        apps.sortWith(compareBy(collator) { it["appName"] ?: "" })
        println("📱 [MainActivity] getInstalledApps: ${apps.size} 个桌面应用")
        return apps
    }

    // --- 大爆炸分词层「搜索」按钮：浏览器打开 URL / 浏览器枚举 ---

    /** 打开 URL；packageName 非空时锁定该应用（指定浏览器），失败回退系统默认重试一次 */
    private fun openUrl(url: String, packageName: String): Boolean {
        if (url.isEmpty()) return false
        if (packageName.isNotEmpty()) {
            try {
                startActivity(
                    Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url))
                        .setPackage(packageName)
                )
                println("🌐 [MainActivity] openUrl 指定浏览器: $packageName $url")
                return true
            } catch (e: android.content.ActivityNotFoundException) {
                println("⚠️ [MainActivity] 指定浏览器不可用 $packageName，回退系统默认: $e")
            }
        }
        return try {
            startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url)))
            println("🌐 [MainActivity] openUrl 系统默认: $url")
            true
        } catch (e: android.content.ActivityNotFoundException) {
            println("❌ [MainActivity] openUrl 失败: $e")
            false
        }
    }

    /** 拉起系统「安全」设置页（引导用户设置锁屏密码），返回是否成功拉起 */
    private fun openSecuritySettings(): Boolean {
        return try {
            startActivity(Intent(Settings.ACTION_SECURITY_SETTINGS))
            println("🔒 [MainActivity] 已拉起系统安全设置页")
            true
        } catch (e: Exception) {
            println("❌ [MainActivity] 拉起安全设置页失败: $e")
            false
        }
    }

    /** 能打开网页的应用（浏览器选择器用）：按包名去重、排除自身、名称中文排序 */
    private fun getInstalledBrowsers(): List<Map<String, String>> {
        val pm = packageManager
        val browsers = mutableListOf<Map<String, String>>()
        val seen = mutableSetOf<String>()
        val self = packageName
        val intent = Intent(Intent.ACTION_VIEW, android.net.Uri.parse("https://example.com"))
        for (info in pm.queryIntentActivities(intent, 0)) {
            val pkg = info.activityInfo.packageName
            if (pkg == self || !seen.add(pkg)) continue
            val label = info.loadLabel(pm)?.toString()?.trim() ?: continue
            if (label.isEmpty()) continue
            browsers.add(mapOf("appName" to label, "packageName" to pkg))
        }
        val collator = java.text.Collator.getInstance(java.util.Locale.CHINA)
        browsers.sortWith(compareBy(collator) { it["appName"] ?: "" })
        println("🌐 [MainActivity] getInstalledBrowsers: ${browsers.size} 个浏览器")
        return browsers
    }

    /** 应用图标转 PNG 字节（缩到 96px 控制传输体积）；查不到/转换失败返回 null，Dart 侧兜底占位图标 */
    private fun loadAppIconPng(packageName: String): ByteArray? {
        return try {
            val drawable = packageManager.getApplicationIcon(packageName)
            val bitmap = when (drawable) {
                is android.graphics.drawable.BitmapDrawable -> drawable.bitmap
                else -> {
                    val size = maxOf(drawable.intrinsicWidth, drawable.intrinsicHeight)
                        .coerceAtLeast(1)
                    android.graphics.Bitmap.createBitmap(
                        size, size, android.graphics.Bitmap.Config.ARGB_8888
                    ).also { bmp ->
                        val canvas = android.graphics.Canvas(bmp)
                        drawable.setBounds(0, 0, canvas.width, canvas.height)
                        drawable.draw(canvas)
                    }
                }
            }
            val scaled = if (bitmap.width <= 96 && bitmap.height <= 96) bitmap
            else android.graphics.Bitmap.createScaledBitmap(bitmap, 96, 96, true)
            val out = java.io.ByteArrayOutputStream()
            scaled.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, out)
            out.toByteArray()
        } catch (e: Exception) {
            println("⚠️ [MainActivity] 加载应用图标失败 $packageName: $e")
            null
        }
    }
}
