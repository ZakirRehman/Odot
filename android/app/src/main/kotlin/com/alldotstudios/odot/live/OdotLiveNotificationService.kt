package com.alldotstudios.odot.live

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.util.Log
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.alldotstudios.odot.MainActivity
import com.alldotstudios.odot.R

/**
 * Persistent silent Lock Screen & Notification Center `● Live` glass card
 * service for Android 7.0+ (`API 24+`).
 */
class OdotLiveNotificationService : Service() {

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            when (intent?.action) {
                ACTION_END_LIVE -> {
                    stopForeground(STOP_FOREGROUND_REMOVE)
                    val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    manager?.cancel(NOTIFICATION_ID)
                    stopSelf()
                    return START_NOT_STICKY
                }
                else -> {
                    val noteText = intent?.getStringExtra(EXTRA_NOTE_TEXT)?.trim().orEmpty()
                    val profileName = intent?.getStringExtra(EXTRA_PROFILE_NAME).orEmpty().ifEmpty { "Personal" }
                    if (noteText.isEmpty()) {
                        stopForeground(STOP_FOREGROUND_REMOVE)
                        stopSelf()
                        return START_NOT_STICKY
                    }
                    val notification = buildLiveNotification(noteText, profileName)
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                            startForeground(
                                NOTIFICATION_ID,
                                notification,
                                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                            )
                        } else {
                            startForeground(NOTIFICATION_ID, notification)
                        }
                    } catch (t: Throwable) {
                        Log.e("ODOT_SAFE", "OdotLiveNotificationService startForeground fallback", t)
                        try {
                            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                            manager?.notify(NOTIFICATION_ID, notification)
                        } catch (notifyError: Throwable) {
                            Log.e("ODOT_SAFE", "OdotLiveNotificationService notify fallback failed", notifyError)
                        }
                        stopSelf()
                    }
                }
            }
        } catch (t: Throwable) {
            Log.e("ODOT_SAFE", "OdotLiveNotificationService onStartCommand guard caught error", t)
            stopSelf()
            return START_NOT_STICKY
        }
        return START_STICKY
    }

    private fun buildLiveNotification(noteText: String, profileName: String): Notification {
        ensureNotificationChannel()

        val openIntent = Intent(this, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            data = Uri.parse("odot://open")
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(
            this,
            501,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val voiceIntent = Intent(this, MainActivity::class.java).apply {
            action = MainActivity.ACTION_LAUNCH_VOICE_ORB
            data = Uri.parse("odot://voice")
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val voicePending = PendingIntent.getActivity(
            this,
            502,
            voiceIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val stopIntent = Intent(this, OdotLiveActionReceiver::class.java).apply {
            action = OdotLiveActionReceiver.ACTION_STOP_LIVE
        }
        val stopPending = PendingIntent.getBroadcast(
            this,
            503,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val remoteViews = try {
            RemoteViews(packageName, R.layout.notification_odot_live).apply {
                setTextViewText(R.id.live_notif_profile, profileName)
                setTextViewText(R.id.live_notif_text, noteText)
                setOnClickPendingIntent(R.id.live_notif_root, openPending)
                setOnClickPendingIntent(R.id.live_notif_voice_button, voicePending)
            }
        } catch (t: Throwable) {
            Log.e("ODOT_SAFE", "OdotLiveNotificationService RemoteViews fallback", t)
            null
        }

        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(resolveNotificationSmallIcon(this))
            .setContentTitle("$profileName • LIVE")
            .setContentText(noteText)
            .setOngoing(true)
            .setSilent(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setContentIntent(openPending)
            .addAction(0, "Edit Note", openPending)
            .addAction(0, "Voice Update", voicePending)
            .addAction(0, "Stop Live", stopPending)

        if (remoteViews != null) {
            builder
                .setStyle(NotificationCompat.DecoratedCustomViewStyle())
                .setCustomContentView(remoteViews)
                .setCustomBigContentView(remoteViews)
        }

        return builder.build()
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            if (manager.getNotificationChannel(CHANNEL_ID) != null) return

            val channel = NotificationChannel(
                CHANNEL_ID,
                "ODOT Live Note",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Pinned ODOT note displayed silently on your Lock Screen."
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                setSound(null, null)
                enableVibration(false)
                setShowBadge(false)
            }
            manager.createNotificationChannel(channel)
        }
    }

    companion object {
        const val CHANNEL_ID = "odot_live_pin"
        const val NOTIFICATION_ID = 7001
        const val ACTION_START_OR_UPDATE = "com.alldotstudios.odot.ACTION_START_OR_UPDATE_LIVE"
        const val ACTION_END_LIVE = "com.alldotstudios.odot.ACTION_END_LIVE"
        const val EXTRA_NOTE_TEXT = "extra_note_text"
        const val EXTRA_PROFILE_NAME = "extra_profile_name"

        internal fun resolveNotificationSmallIcon(context: Context): Int {
            return try {
                if (ContextCompat.getDrawable(context, R.drawable.ic_odot_notification) != null) {
                    R.drawable.ic_odot_notification
                } else {
                    R.mipmap.ic_launcher
                }
            } catch (_: Throwable) {
                R.mipmap.ic_launcher
            }
        }

        fun startOrUpdate(context: Context, noteText: String, profileName: String) {
            try {
                val intent = Intent(context, OdotLiveNotificationService::class.java).apply {
                    action = ACTION_START_OR_UPDATE
                    putExtra(EXTRA_NOTE_TEXT, noteText)
                    putExtra(EXTRA_PROFILE_NAME, profileName)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (t: Throwable) {
                Log.e("ODOT_SAFE", "OdotLiveNotificationService startOrUpdate guard caught error", t)
            }
        }

        fun end(context: Context) {
            try {
                val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                manager?.cancel(NOTIFICATION_ID)
                val intent = Intent(context, OdotLiveNotificationService::class.java).apply {
                    action = ACTION_END_LIVE
                }
                context.stopService(intent)
            } catch (t: Throwable) {
                Log.e("ODOT_SAFE", "OdotLiveNotificationService end guard caught error", t)
            }
        }
    }
}
