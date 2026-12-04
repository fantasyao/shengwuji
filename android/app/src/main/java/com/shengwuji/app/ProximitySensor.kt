package com.shengwuji.app

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager

/**
 * 距离传感器状态缓存（录音输入「自动」档用，2026-11-24 用户要求）。
 *
 * 为什么常驻监听而不是录音时现读：按需注册要等第一次 onSensorChanged 回调，
 * 个别机型能拖到几十上百毫秒，等于把延迟直接加在开麦前。这里在进程启动时
 * 注册一次（TYPE_PROXIMITY 只在状态变化时上报，功耗可忽略），录音时只读
 * 缓存布尔值，MethodChannel 往返 <5ms。
 *
 * 遮挡判定 values[0] < maximumRange：绝大多数距离传感器遮挡报 0、不遮挡报
 * 最大量程（如 5cm）。无传感器设备 hasSensor=false，Dart 侧按未遮挡（手机麦）处理。
 */
object ProximitySensor : SensorEventListener {
    @Volatile private var covered = false
    @Volatile private var hasSensor = false
    @Volatile private var started = false
    private var proximity: Sensor? = null

    /** 进程启动时调用一次（ShengwujiApplication.onCreate） */
    fun ensureStarted(context: Context) {
        if (started) return
        started = true
        try {
            val sm = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
            val s = sm.getDefaultSensor(Sensor.TYPE_PROXIMITY)
            if (s == null) {
                println("📏 [Proximity] 本机无距离传感器，录音输入自动档按未遮挡处理")
                return
            }
            proximity = s
            hasSensor = true
            sm.registerListener(this, s, SensorManager.SENSOR_DELAY_NORMAL)
            println("📏 [Proximity] 距离传感器已注册（量程 ${s.maximumRange}）")
        } catch (e: Exception) {
            println("⚠️ [Proximity] 注册失败: ${e.message}")
        }
    }

    /** Dart 通道 "getProximityState" 回包（主 App / 悬浮窗两个 engine 共用） */
    fun snapshot(): Map<String, Any> = mapOf(
        "hasSensor" to hasSensor,
        "covered" to covered,
    )

    override fun onSensorChanged(event: SensorEvent) {
        val max = proximity?.maximumRange ?: return
        val now = if (max > 0f) event.values[0] < max else event.values[0] < 1f
        if (now != covered) {
            covered = now
            println("📏 [Proximity] ${if (now) "已遮挡（口袋/贴耳）" else "未遮挡"}")
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
}
