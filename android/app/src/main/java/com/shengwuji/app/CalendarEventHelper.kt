package com.shengwuji.app

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.CalendarContract
import java.util.TimeZone

/**
 * 写系统日历 + AlarmManager 精确响铃的伴生工具（2026-09-06 从 MainActivity 抽出）。
 *
 * 双 engine 共用：主 App 日记页（MainActivity 通道 com.shengwuji.app/app 的
 * addCalendarEvent）与悬浮窗闹钟（无障碍 Service 通道 com.shengwuji.app/
 * accessibility_overlay 的 addCalendarEvent）——悬浮窗是独立 FlutterEngine，
 * messenger 与主 engine 互不相通，无法调用 MainActivity 的通道处理器；
 * Service 与 MainActivity 同进程，逻辑抽到这里双方各传自己的 Context 即可。
 *
 * 逻辑与原 MainActivity 实现逐行等价（仅 this → context 参数化）：
 * - 必须查询有效 CALENDAR_ID（优先同步账户，其次本地账户）
 * - EVENT_TIMEZONE 必填；事件默认 30 分钟时长、非全天
 * - enableAlarm=true 时不插 Reminders 表——响铃由 AlarmReceiver 控制，避免日历
 *   App 弹自己的通知（双提醒）；enableAlarm=false 时插一条 minutes=0 的
 *   「开始时」提醒，系统日历到点弹通知（对齐第三方日历创建的事件形态，
 *   2026-10-18 用户反馈「无提醒」事件到点不弹通知）
 *
 * addCalendarEvent 返回 String 结果码而非 Boolean（2026-09-23）：摩托罗拉用户
 * 反馈"添加提醒后日历里没有"，根因是系统日历 app 被卸载/停用后手机上没有任何
 * 日历账户（本地"手机日历"账户由系统日历创建，Calendar Provider 无账户则写入
 * 必失败），旧 Boolean 只能统一回"请检查日历权限"误导用户。码值与 Dart 侧
 * lib/diary_tab.dart / lib/overlay/accessibility_overlay.dart 的字面量互为
 * 硬编码副本，改动必须三处同步。
 *
 * 2026-11-08 事件回收链路（用户要求：便签删除/归档联动日历）：
 * - addCalendarEvent 改回 Pair(结果码, eventId)——Dart 侧把 eventId 存进
 *   diary.calendar_event_id（v22），之后删除/归档才知道该操作日历里哪条事件。
 *   同一便签重复创建提醒时旧事件 id 被覆盖，成为无人认领的孤儿事件（仍然
 *   照常响铃）——单标题多时间实体的长文便签可能触发，接受此边界不过度设计。
 * - deleteCalendarEvent：删事件（Reminders 行由 Provider 级联清）+ 取消响铃闹钟。
 * - completeCalendarEvent（归档形态）：事件保留作记录，只取消响铃闹钟 +
 *   删 Reminders 行（日历到点不再弹通知）+ 标题加 ✅ 前缀 + HAS_ALARM 置 0。
 *   恢复归档不回填提醒（恢复后仍是已完成形态，用户需重新创建提醒）。
 * - 两个回收方法都会先判断"正响铃的是不是这条闹钟"（is_alarm_ringing +
 *   current_alarm_id 双条件），是则 stopAlarmCompletely 静音——归档/删除
 *   响铃中的便签应当场停铃；不能无条件调 stopAlarmCompletely，否则删
 *   B 事件会误停正在响的 A。
 */
object CalendarEventHelper {

    // 结果码（⚠️ 跨端副本：Dart 侧 diary_tab.dart 与 accessibility_overlay.dart 同名字面量）
    const val RESULT_OK = "ok"
    const val RESULT_INVALID_TIME = "invalid_time"
    const val RESULT_NO_CALENDAR_ACCOUNT = "no_calendar_account"
    const val RESULT_PERMISSION_DENIED = "permission_denied"
    const val RESULT_WRITE_FAILED = "write_failed"

    /** 归档完成前缀（completeCalendarEvent 写入；幂等判据 = startsWith） */
    const val COMPLETE_PREFIX = "✅ "

    /** 日历写权限是否已授予（读+写都需 granted；悬浮窗/主 App 通用检查） */
    fun hasCalendarPermission(context: Context): Boolean {
        return context.checkSelfPermission(android.Manifest.permission.READ_CALENDAR) ==
            android.content.pm.PackageManager.PERMISSION_GRANTED &&
            context.checkSelfPermission(android.Manifest.permission.WRITE_CALENDAR) ==
            android.content.pm.PackageManager.PERMISSION_GRANTED
    }

    /** 通知权限是否已授予（API 33+ 响铃通知需要 POST_NOTIFICATIONS，以下版本恒 true） */
    fun hasNotificationPermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
            android.content.pm.PackageManager.PERMISSION_GRANTED
    }

    /**
     * 写入系统日历事件，enableAlarm 时同时用 AlarmManager 设置精确闹钟
     * （持续响铃，不依赖日历通知）。返回 (结果码, eventId)：eventId 仅在
     * RESULT_OK 且事件插入成功时非空，Dart 侧存进 diary.calendar_event_id
     * （v22）供删除/归档时回收日历侧（见文件头注释 2026-11-08 节）。
     *
     * 注意事项：
     * 1. 必须获取有效的 CALENDAR_ID（不能硬编码 1）
     * 2. EVENT_TIMEZONE 是必填字段
     * 3. 提醒必须单独插入 Reminders 表：enableAlarm=true 不插（响铃走 AlarmReceiver，
     *    防日历 App 重复弹通知），enableAlarm=false 插 minutes=0 的「开始时」提醒
     */
    fun addCalendarEvent(
        context: Context,
        timestamp: Long,
        title: String,
        enableAlarm: Boolean
    ): Pair<String, Long?> {
        if (timestamp <= 0L) {
            println("❌ [Calendar] 无效的时间戳: $timestamp")
            return Pair(RESULT_INVALID_TIME, null)
        }

        try {
            // 1. 查询系统可用的日历账户
            val calendarId = getAvailableCalendarId(context)
            if (calendarId == null) {
                println("❌ [Calendar] 未找到可用的日历账户")
                return Pair(RESULT_NO_CALENDAR_ACCOUNT, null)
            }
            println("📅 [Calendar] 使用日历账户 ID: $calendarId")

            // 2. 插入日历事件
            val timeZone = TimeZone.getDefault().id
            val endTime = timestamp + 30 * 60 * 1000L // 默认 30 分钟时长

            val values = android.content.ContentValues().apply {
                put(CalendarContract.Events.DTSTART, timestamp)
                put(CalendarContract.Events.DTEND, endTime)
                put(CalendarContract.Events.TITLE, title)
                put(CalendarContract.Events.CALENDAR_ID, calendarId)
                put(CalendarContract.Events.EVENT_TIMEZONE, timeZone)
                // 全天事件为 0，非全天为 1（默认）
                put(CalendarContract.Events.ALL_DAY, 0)
                // 两种路径都会带提醒（enableAlarm 走 AlarmReceiver 响铃、否则走日历
                // 「开始时」通知），HAS_ALARM 恒 1——置 0 事件在系统日历里显示为
                // 「无提醒」，到点不弹通知
                put(CalendarContract.Events.HAS_ALARM, 1)
            }

            val eventUri = context.contentResolver.insert(CalendarContract.Events.CONTENT_URI, values)
            if (eventUri == null) {
                println("❌ [Calendar] 插入日历事件失败（返回 null）")
                return Pair(RESULT_WRITE_FAILED, null)
            }

            // 3. 从返回的 URI 中提取事件 ID
            val eventId = eventUri.lastPathSegment?.toLongOrNull()
            if (eventId == null) {
                println("⚠️ [Calendar] 无法解析事件 ID，事件已创建但无法添加提醒")
                return Pair(RESULT_OK, null) // 事件已创建，只是无法添加提醒
            }
            println("📅 [Calendar] 事件创建成功, ID: $eventId")

            println("✅ [Calendar] 日历事件写入成功: $title @ $timestamp")

            // 5. 同时用 AlarmManager 设置精确闹钟（持续响铃，不依赖日历通知）
            if (enableAlarm) {
                scheduleAlarm(context, timestamp, title, eventId.toInt())
            } else {
                // 不开响铃闹钟时插一条「开始时」日历提醒（minutes=0, METHOD_ALERT），
                // 系统日历到点弹通知——对齐第三方日历创建的事件形态；提醒写失败
                // 不影响事件本身（事件已创建成功）
                insertStartReminder(context, eventId)
            }

            return Pair(RESULT_OK, eventId)

        } catch (e: SecurityException) {
            println("❌ [Calendar] 权限不足: ${e.message}")
            return Pair(RESULT_PERMISSION_DENIED, null)
        } catch (e: Exception) {
            println("❌ [Calendar] 写入失败: ${e.message}")
            return Pair(RESULT_WRITE_FAILED, null)
        }
    }

    /**
     * 删除日历事件（便签删除联动，2026-11-08）：取消响铃闹钟 + 删事件本体
     * （Reminders 行由 Calendar Provider 级联清）。正响铃的是这条闹钟时先静音。
     * 返回是否确有事件被删（0 行 = 用户已在日历里手删/事件本就无，静默视为成功）。
     */
    fun deleteCalendarEvent(context: Context, eventId: Long): Boolean {
        cancelScheduledAlarm(context, eventId)
        stopRingingIfCurrent(context, eventId)
        return try {
            val deleted = context.contentResolver.delete(
                CalendarContract.Events.CONTENT_URI,
                "${CalendarContract.Events._ID} = ?",
                arrayOf(eventId.toString())
            )
            println("🗑️ [Calendar] 删除日历事件 eventId=$eventId，删除行数=$deleted")
            deleted > 0
        } catch (e: SecurityException) {
            println("❌ [Calendar] 删除事件失败（权限不足）: ${e.message}")
            false
        } catch (e: Exception) {
            println("❌ [Calendar] 删除事件失败: ${e.message}")
            false
        }
    }

    /**
     * 事件转「已完成」形态（便签归档联动，2026-11-08）：事件保留在日历里作
     * 记录，但到点不再提醒——取消响铃闹钟 + 删 Reminders 行（关掉「开始时」
     * 日历通知）+ 标题加 ✅ 前缀（幂等，已带前缀不再加）+ HAS_ALARM 置 0
     * （日历 UI 显示回「无提醒」，与实际行为一致）。正响铃的是这条闹钟时先静音。
     */
    fun completeCalendarEvent(context: Context, eventId: Long): Boolean {
        cancelScheduledAlarm(context, eventId)
        stopRingingIfCurrent(context, eventId)
        return try {
            // 删提醒行：enableAlarm=false 路径有「开始时」提醒；开闹钟路径本无
            // 提醒行，删 0 行也无妨（不区分路径，统一清）
            val removedReminders = context.contentResolver.delete(
                CalendarContract.Reminders.CONTENT_URI,
                "${CalendarContract.Reminders.EVENT_ID} = ?",
                arrayOf(eventId.toString())
            )

            // 读现标题决定是否加前缀（同一事件重复归档/恢复再归档不叠前缀）
            val values = android.content.ContentValues()
            val projection = arrayOf(CalendarContract.Events.TITLE)
            var cursor = context.contentResolver.query(
                CalendarContract.Events.CONTENT_URI,
                projection,
                "${CalendarContract.Events._ID} = ?",
                arrayOf(eventId.toString()),
                null
            )
            val currentTitle = if (cursor != null && cursor.moveToFirst()) {
                cursor.getString(cursor.getColumnIndexOrThrow(CalendarContract.Events.TITLE))
            } else null
            cursor?.close()

            if (currentTitle != null && !currentTitle.startsWith(COMPLETE_PREFIX)) {
                values.put(CalendarContract.Events.TITLE, COMPLETE_PREFIX + currentTitle)
            }
            // HAS_ALARM 置 0：提醒行已清，日历里不该再显示「有提醒」
            //（创建时恒置 1 的镜像操作；title 可能无改动，这里统一一并写）
            values.put(CalendarContract.Events.HAS_ALARM, 0)
            val updated = context.contentResolver.update(
                CalendarContract.Events.CONTENT_URI,
                values,
                "${CalendarContract.Events._ID} = ?",
                arrayOf(eventId.toString())
            )
            println("✅ [Calendar] 事件转已完成 eventId=$eventId（删提醒 $removedReminders 条，更新 $updated 行）")
            true
        } catch (e: SecurityException) {
            println("❌ [Calendar] 事件转已完成失败（权限不足）: ${e.message}")
            false
        } catch (e: Exception) {
            println("❌ [Calendar] 事件转已完成失败: ${e.message}")
            false
        }
    }

    /**
     * 取消 addCalendarEvent → scheduleAlarm 设置的精确闹钟。
     * PendingIntent 匹配规则：Intent filterEquals 不比对 extras，requestCode
     * 相同（= eventId.toInt()，与 scheduleAlarm 同源）即命中——这里不 putExtra
     * 也能匹配上响铃闹钟。
     */
    private fun cancelScheduledAlarm(context: Context, eventId: Long) {
        try {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                eventId.toInt(),
                Intent(context, AlarmReceiver::class.java),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            alarmManager.cancel(pendingIntent)
            println("🔕 [Calendar] 已取消响铃闹钟 (alarmId=${eventId.toInt()})")
        } catch (e: Exception) {
            println("⚠️ [Calendar] 取消响铃闹钟失败: ${e.message}")
        }
    }

    /**
     * 正响铃的是这条闹钟时立即静音（归档/删除响铃中的便签）。
     * ⚠️ 双条件判断缺一不可：只看 is_alarm_ringing 会在删 B 事件时误停正在
     * 响的 A（SharedPreferences 响铃标志是全局单值不区分 alarmId）。
     */
    private fun stopRingingIfCurrent(context: Context, eventId: Long) {
        val prefs = context.getSharedPreferences(
            "FlutterSharedPreferences", Context.MODE_PRIVATE
        )
        val alarmId = eventId.toInt()
        if (prefs.getBoolean("flutter.is_alarm_ringing", false) &&
            prefs.getInt("flutter.current_alarm_id", -1) == alarmId
        ) {
            println("🔕 [Calendar] 归档/删除的便签正在响铃，先停铃 (alarmId=$alarmId)")
            AlarmReceiver.stopAlarmCompletely(context, alarmId)
        }
    }

    /**
     * 插入「开始时」日历提醒（minutes=0, METHOD_ALERT）。
     * 系统日历把它显示为「提醒-开始时」，到点弹通知；enableAlarm=true 的路径不调用
     * （响铃走 AlarmReceiver，插了会双提醒）。
     */
    private fun insertStartReminder(context: Context, eventId: Long) {
        try {
            val values = android.content.ContentValues().apply {
                put(CalendarContract.Reminders.EVENT_ID, eventId)
                put(CalendarContract.Reminders.MINUTES, 0)
                put(CalendarContract.Reminders.METHOD, CalendarContract.Reminders.METHOD_ALERT)
            }
            context.contentResolver.insert(CalendarContract.Reminders.CONTENT_URI, values)
            println("📅 [Calendar] 「开始时」提醒已写入 (eventId=$eventId, minutes=0)")
        } catch (e: Exception) {
            println("⚠️ [Calendar] 写入「开始时」提醒失败: ${e.message}")
        }
    }

    /**
     * 使用 AlarmManager 设置精确闹钟
     * 到时间后触发 AlarmReceiver，播放循环闹钟响铃
     */
    private fun scheduleAlarm(context: Context, timestamp: Long, message: String, alarmId: Int) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(context, AlarmReceiver::class.java).apply {
            putExtra("message", message)
            putExtra("alarm_id", alarmId)
        }

        val pendingIntent = PendingIntent.getBroadcast(
            context,
            alarmId,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                // Android 12+：检查是否有精确闹钟权限
                if (alarmManager.canScheduleExactAlarms()) {
                    alarmManager.setExactAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        timestamp,
                        pendingIntent
                    )
                    println("🔔 [Alarm] 精确闹钟已设置 (Android 12+): $message @ $timestamp")
                } else {
                    // 没有精确闹钟权限，降级为非精确闹钟
                    alarmManager.setAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        timestamp,
                        pendingIntent
                    )
                    println("🔔 [Alarm] 非精确闹钟已设置（无精确权限）: $message @ $timestamp")
                }
            } else {
                // Android 11 及以下：直接设置精确闹钟
                alarmManager.setExactAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    timestamp,
                    pendingIntent
                )
                println("🔔 [Alarm] 精确闹钟已设置: $message @ $timestamp")
            }
        } catch (e: SecurityException) {
            println("⚠️ [Alarm] 设置闹钟失败（权限不足）: ${e.message}")
            // 降级：不设闹钟，仅依赖日历提醒
        } catch (e: Exception) {
            println("⚠️ [Alarm] 设置闹钟失败: ${e.message}")
        }
    }

    /**
     * 查询系统中第一个可写入的日历账户 ID
     * 优先选择同步账户（Google/Samsung），其次选择本地账户
     */
    private fun getAvailableCalendarId(context: Context): Long? {
        // 优先查询同步账户
        val projection = arrayOf(
            CalendarContract.Calendars._ID,
            CalendarContract.Calendars.ACCOUNT_NAME,
            CalendarContract.Calendars.ACCOUNT_TYPE,
            CalendarContract.Calendars.CALENDAR_DISPLAY_NAME,
        )

        // 先尝试查询同步的日历（Google、Samsung 账户等）
        try {
            var cursor = context.contentResolver.query(
                CalendarContract.Calendars.CONTENT_URI,
                projection,
                "${CalendarContract.Calendars.SYNC_EVENTS} = 1",
                null,
                "${CalendarContract.Calendars._ID} ASC"
            )

            if (cursor != null && cursor.moveToFirst()) {
                val id = cursor.getLong(cursor.getColumnIndexOrThrow(CalendarContract.Calendars._ID))
                val name = cursor.getString(cursor.getColumnIndexOrThrow(CalendarContract.Calendars.ACCOUNT_NAME))
                val type = cursor.getString(cursor.getColumnIndexOrThrow(CalendarContract.Calendars.ACCOUNT_TYPE))
                println("📅 [Calendar] 找到同步日历: id=$id, account=$name, type=$type")
                cursor.close()
                return id
            }
            cursor?.close()

            // 没有同步日历，查询任何可用的日历
            cursor = context.contentResolver.query(
                CalendarContract.Calendars.CONTENT_URI,
                projection,
                null,
                null,
                "${CalendarContract.Calendars._ID} ASC"
            )

            if (cursor != null && cursor.moveToFirst()) {
                val id = cursor.getLong(cursor.getColumnIndexOrThrow(CalendarContract.Calendars._ID))
                val name = cursor.getString(cursor.getColumnIndexOrThrow(CalendarContract.Calendars.ACCOUNT_NAME))
                val type = cursor.getString(cursor.getColumnIndexOrThrow(CalendarContract.Calendars.ACCOUNT_TYPE))
                println("📅 [Calendar] 找到本地日历: id=$id, account=$name, type=$type")
                cursor.close()
                return id
            }
            cursor?.close()
        } catch (e: Exception) {
            println("❌ [Calendar] 查询日历账户失败: ${e.message}")
        }

        return null
    }
}
