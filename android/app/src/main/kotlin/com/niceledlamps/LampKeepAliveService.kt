package com.niceledlamps

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel

class LampKeepAliveService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private val handler = Handler(Looper.getMainLooper())
    private var lastCount = 1
    private val heartbeat = object : Runnable {
        override fun run() {
            pingFlutter()
            handler.postDelayed(this, 1000)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            isRunning = false
            handler.removeCallbacks(heartbeat)
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }
        isRunning = true
        lastCount = (intent?.getIntExtra(EXTRA_COUNT, lastCount) ?: lastCount).coerceAtLeast(1)
        startInForeground(lastCount)
        acquireWakeLock()
        handler.removeCallbacks(heartbeat)
        handler.post(heartbeat)
        return START_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        if (isRunning) {
            start(applicationContext, lastCount)
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        isRunning = false
        handler.removeCallbacks(heartbeat)
        releaseWakeLock()
        super.onDestroy()
    }

    private fun pingFlutter() {
        val engine = FlutterEngineCache.getInstance().get(MainActivity.ENGINE_ID) ?: return
        engine.lifecycleChannel.appIsResumed()
        MethodChannel(engine.dartExecutor.binaryMessenger, "niceledlamps/keep_alive")
            .invokeMethod("heartbeat", null)
    }

    private fun startInForeground(count: Int) {
        ensureChannel()
        val launch = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val pending = PendingIntent.getActivity(
            this,
            0,
            launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val text = if (count == 1) {
            "Keeping 1 garland"
        } else {
            "Keeping $count garlands"
        }
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setContentTitle("Nice LED Lamps")
            .setContentText(text)
            .setSmallIcon(R.drawable.ic_stat_lamp)
            .setContentIntent(pending)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_SERVICE)
            .build()
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < 26) return
        val manager = getSystemService(NotificationManager::class.java)
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Garland connection",
            NotificationManager.IMPORTANCE_MIN,
        ).apply {
            description = "Shown while the phone stays connected to garlands"
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val power = getSystemService(POWER_SERVICE) as PowerManager
        wakeLock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "niceledlamps:garlands").apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    private fun releaseWakeLock() {
        val lock = wakeLock ?: return
        if (lock.isHeld) lock.release()
        wakeLock = null
    }

    companion object {
        const val CHANNEL_ID = "garland_connection"
        const val NOTIFICATION_ID = 41
        @Volatile
        var isRunning: Boolean = false
        const val ACTION_START = "com.niceledlamps.KEEP_ALIVE_START"
        const val ACTION_STOP = "com.niceledlamps.KEEP_ALIVE_STOP"
        const val EXTRA_COUNT = "count"

        fun start(context: Context, count: Int) {
            val intent = Intent(context, LampKeepAliveService::class.java)
                .setAction(ACTION_START)
                .putExtra(EXTRA_COUNT, count)
            if (Build.VERSION.SDK_INT >= 26) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, LampKeepAliveService::class.java))
        }
    }
}
