package com.shengwuji.app

import android.content.Context
import android.media.RingtoneManager
import android.net.Uri
import android.media.MediaPlayer

/**
 * 闹钟铃声源解析（2026-11-08 闹钟铃声可切换，B+C 方案）。
 *
 * 选中值存 SharedPreferences `flutter.alarm_ringtone_uri`（Dart 侧
 * lib/utils/alarm_ringtone.dart 读写同一 key）：
 * - 空/缺省 = 跟随系统默认闹钟声（历史行为，零选择用户零变化）
 * - `builtin:<key>` = APK 内置铃声，资产路径 flutter_assets/assets/ringtone/<key>.wav
 *   （⚠️ 跨端副本：key 清单与 Dart kBuiltinAlarmTones 一一对应，改必须两处同步）
 * - `content://` / `file://` = 系统铃声选择器选中的 URI（本机有效；文件被删/
 *   移动时 setDataSource 抛异常，调用方必须兜底回系统默认）
 */
object AlarmToneSource {

    const val PREFS_KEY_URI = "flutter.alarm_ringtone_uri"
    const val BUILTIN_SCHEME = "builtin:"
    private const val ASSET_DIR = "flutter_assets/assets/ringtone/"

    /** 当前选中的铃声源字符串（空 = 系统默认） */
    fun selectedSource(context: Context): String {
        return context.getSharedPreferences(
            "FlutterSharedPreferences", Context.MODE_PRIVATE
        ).getString(PREFS_KEY_URI, "") ?: ""
    }

    /** 写选中值（系统铃声选择器回执；Dart 侧经通道回写或 native 直接写均可） */
    fun saveSelectedSource(context: Context, source: String) {
        context.getSharedPreferences(
            "FlutterSharedPreferences", Context.MODE_PRIVATE
        ).edit().putString(PREFS_KEY_URI, source).apply()
    }

    /** 系统默认闹钟声（缺省再兜底默认通知声——原 AlarmReceiver 逻辑收口到此） */
    fun defaultAlarmUri(): Uri {
        return RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
    }

    /**
     * 按源字符串给 player 设数据源。成功返回 true；解析失败（文件被删/格式
     * 不支持等）返回 false 并打日志，调用方负责兜底回系统默认。空源恒 false。
     */
    fun setDataSource(player: MediaPlayer, context: Context, source: String): Boolean {
        if (source.isEmpty()) return false
        return try {
            when {
                source.startsWith(BUILTIN_SCHEME) -> {
                    val fd = context.assets.openFd(
                        ASSET_DIR + source.removePrefix(BUILTIN_SCHEME) + ".wav"
                    )
                    player.setDataSource(fd.fileDescriptor, fd.startOffset, fd.length)
                    fd.close()
                    true
                }
                else -> {
                    player.setDataSource(context, Uri.parse(source))
                    true
                }
            }
        } catch (e: Exception) {
            println("⚠️ [AlarmTone] 铃声源加载失败（source=$source）: ${e.message}")
            false
        }
    }
}
