package com.alldotstudios.odot.alarm

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.util.Log
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import com.alldotstudios.odot.MainActivity
import com.alldotstudios.odot.R
import com.alldotstudios.odot.live.OdotLiveNotificationService

/**
 * Receives scheduled todo alarms from `AlarmManager` and notification quick
 * actions (**Mark Done**, **Snooze 10m**), posting high-priority frosted-glass
 * notifications on `"odot_todo_alarms"`.
 */
class TodoAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        try {
            val action = intent?.action ?: return
            val todoId = intent.getIntExtra(EXTRA_TODO_ID, -1)
            if (todoId < 0) return

            val profileName = intent.getStringExtra(EXTRA_PROFILE_NAME).orEmpty().ifEmpty { "Personal" }
            val todoTitle = intent.getStringExtra(EXTRA_TODO_TITLE).orEmpty().ifEmpty { "Todo" }
            val formattedTime = intent.getStringExtra(EXTRA_FORMATTED_TIME).orEmpty()
            val notificationId = TodoAlarmScheduler.notificationIdForTodo(todoId)

            when (action) {
                ACTION_FIRE_TODO_ALARM -> {
                    postTodoAlarmNotification(
                        context = context,
                        todoId = todoId,
                        notificationId = notificationId,
                        profileName = profileName,
                        todoTitle = todoTitle,
                        formattedTime = formattedTime,
                    )
                }
                ACTION_MARK_DONE -> {
                    val manager =
                        context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    manager?.cancel(notificationId)
                    MainActivity.markPendingTodoDone(context, todoId)
                }
                ACTION_SNOOZE_10M -> {
                    val manager =
                        context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    manager?.cancel(notificationId)
                    TodoAlarmScheduler.scheduleSnooze10m(
                        context = context,
                        todoId = todoId,
                        profileName = profileName,
                        todoTitle = todoTitle,
                        formattedTime = "Snoozed 10m",
                    )
                }
            }
        } catch (t: Throwable) {
            Log.e("ODOT_SAFE", "TodoAlarmReceiver guard caught error", t)
        }
    }

    private fun postTodoAlarmNotification(
        context: Context,
        todoId: Int,
        notificationId: Int,
        profileName: String,
        todoTitle: String,
        formattedTime: String,
    ) {
        val manager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        ensureTodoAlarmChannel(manager)

        val openIntent = Intent(context, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            data = Uri.parse("odot://open")
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(
            context,
            notificationId xor 0x101,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val markDoneIntent = Intent(context, TodoAlarmReceiver::class.java).apply {
            action = ACTION_MARK_DONE
            putExtra(EXTRA_TODO_ID, todoId)
        }
        val markDonePending = PendingIntent.getBroadcast(
            context,
            notificationId xor 0x202,
            markDoneIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val snoozeIntent = Intent(context, TodoAlarmReceiver::class.java).apply {
            action = ACTION_SNOOZE_10M
            putExtra(EXTRA_TODO_ID, todoId)
            putExtra(EXTRA_PROFILE_NAME, profileName)
            putExtra(EXTRA_TODO_TITLE, todoTitle)
            putExtra(EXTRA_FORMATTED_TIME, formattedTime)
        }
        val snoozePending = PendingIntent.getBroadcast(
            context,
            notificationId xor 0x303,
            snoozeIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val remoteViews = try {
            RemoteViews(context.packageName, R.layout.notification_odot_todo).apply {
                setTextViewText(R.id.todo_notif_profile, profileName)
                setTextViewText(R.id.todo_notif_title, todoTitle)
                setTextViewText(R.id.todo_notif_time, formattedTime)
                setOnClickPendingIntent(R.id.todo_notif_root, openPending)
            }
        } catch (t: Throwable) {
            Log.e("ODOT_SAFE", "TodoAlarmReceiver RemoteViews fallback", t)
            null
        }

        val bodyText = if (formattedTime.isEmpty()) todoTitle else "$todoTitle • $formattedTime"

        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(OdotLiveNotificationService.resolveNotificationSmallIcon(context))
            .setContentTitle("● $profileName")
            .setContentText(bodyText)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .setContentIntent(openPending)
            .addAction(0, "Mark Done", markDonePending)
            .addAction(0, "Snooze 10m", snoozePending)

        if (remoteViews != null) {
            builder
                .setStyle(NotificationCompat.DecoratedCustomViewStyle())
                .setCustomContentView(remoteViews)
                .setCustomBigContentView(remoteViews)
        }

        manager.notify(notificationId, builder.build())
    }

    private fun ensureTodoAlarmChannel(manager: NotificationManager) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            if (manager.getNotificationChannel(CHANNEL_ID) != null) return

            val soundUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            val audioAttrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION_EVENT)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()

            val channel = NotificationChannel(
                CHANNEL_ID,
                "ODOT Todo Reminders",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Scheduled reminders for individual ODOT todos."
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                enableVibration(true)
                setSound(soundUri, audioAttrs)
            }
            manager.createNotificationChannel(channel)
        }
    }

    companion object {
        const val CHANNEL_ID = "odot_todo_alarms"
        const val ACTION_FIRE_TODO_ALARM = "com.alldotstudios.odot.ACTION_FIRE_TODO_ALARM"
        const val ACTION_MARK_DONE = "com.alldotstudios.odot.ACTION_TODO_MARK_DONE"
        const val ACTION_SNOOZE_10M = "com.alldotstudios.odot.ACTION_TODO_SNOOZE_10M"
        const val EXTRA_TODO_ID = "extra_todo_id"
        const val EXTRA_PROFILE_NAME = "extra_profile_name"
        const val EXTRA_TODO_TITLE = "extra_todo_title"
        const val EXTRA_FORMATTED_TIME = "extra_formatted_time"
    }
}
