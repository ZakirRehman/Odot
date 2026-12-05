package com.alldotstudios.odot.alarm

import android.app.AlarmManager
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONObject
import java.util.Calendar

/**
 * Exact per-todo `AlarmManager` scheduler with `setAndAllowWhileIdle` fallback,
 * reboot persistence, and deterministic notification/request IDs (`todoId.hashCode()`).
 */
object TodoAlarmScheduler {
    private const val PREFS_NAME = "odot_todo_alarm_prefs"
    private const val KEY_PENDING_MARK_DONE_IDS = "pending_mark_done_todo_ids"
    private const val KEY_SCHEDULED_ALARMS_JSON = "scheduled_alarms_json"

    fun scheduleTodo(
        context: Context,
        todoId: Int,
        profileName: String,
        todoTitle: String,
        hour: Int,
        minute: Int,
        formattedTime: String,
    ) {
        persistScheduledTodo(
            context = context,
            todoId = todoId,
            profileName = profileName,
            todoTitle = todoTitle,
            hour = hour,
            minute = minute,
            formattedTime = formattedTime,
        )
        val triggerAtMillis = nextTriggerEpochMillis(hour, minute)
        scheduleAtMillis(
            context = context,
            todoId = todoId,
            profileName = profileName,
            todoTitle = todoTitle,
            formattedTime = formattedTime,
            triggerAtMillis = triggerAtMillis,
        )
    }

    fun scheduleSnooze10m(
        context: Context,
        todoId: Int,
        profileName: String,
        todoTitle: String,
        formattedTime: String,
    ) {
        val triggerAtMillis = System.currentTimeMillis() + 10L * 60L * 1000L
        scheduleAtMillis(
            context = context,
            todoId = todoId,
            profileName = profileName,
            todoTitle = todoTitle,
            formattedTime = formattedTime,
            triggerAtMillis = triggerAtMillis,
        )
    }

    private fun scheduleAtMillis(
        context: Context,
        todoId: Int,
        profileName: String,
        todoTitle: String,
        formattedTime: String,
        triggerAtMillis: Long,
    ) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val pendingIntent = buildAlarmPendingIntent(
            context = context,
            todoId = todoId,
            profileName = profileName,
            todoTitle = todoTitle,
            formattedTime = formattedTime,
        )

        try {
            val canExact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                alarmManager.canScheduleExactAlarms()
            if (canExact) {
                alarmManager.setExactAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtMillis,
                    pendingIntent,
                )
            } else {
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtMillis,
                    pendingIntent,
                )
            }
        } catch (_: Throwable) {
            try {
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtMillis,
                    pendingIntent,
                )
            } catch (_: Throwable) {
                // Ignore OEM alarm quota/permission restrictions.
            }
        }
    }

    fun cancelTodo(context: Context, todoId: Int) {
        removePersistedScheduledTodo(context, todoId)
        try {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            val pendingIntent = buildAlarmPendingIntent(
                context = context,
                todoId = todoId,
                profileName = "",
                todoTitle = "",
                formattedTime = "",
            )
            alarmManager?.cancel(pendingIntent)
            pendingIntent.cancel()

            val notificationManager =
                context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            notificationManager?.cancel(notificationIdForTodo(todoId))
        } catch (_: Throwable) {
            // Ignore cleanup errors on restricted OEM states.
        }
    }

    fun reschedulePersistedAlarms(context: Context) {
        val raw = try {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.getString(KEY_SCHEDULED_ALARMS_JSON, null)
        } catch (_: Throwable) {
            null
        } ?: return
        val root = try {
            JSONObject(raw)
        } catch (_: Exception) {
            return
        }
        val keys = root.keys()
        while (keys.hasNext()) {
            val key = keys.next()
            val todoId = key.toIntOrNull() ?: continue
            val entry = root.optJSONObject(key) ?: continue
            val hour = entry.optInt("hour", -1)
            val minute = entry.optInt("minute", -1)
            if (hour !in 0..23 || minute !in 0..59) continue
            val profileName = entry.optString("profileName", "Personal").ifEmpty { "Personal" }
            val todoTitle = entry.optString("todoTitle", "Todo").ifEmpty { "Todo" }
            val formattedTime = entry.optString("formattedTime", "")
            val triggerAtMillis = nextTriggerEpochMillis(hour, minute)
            scheduleAtMillis(
                context = context,
                todoId = todoId,
                profileName = profileName,
                todoTitle = todoTitle,
                formattedTime = formattedTime,
                triggerAtMillis = triggerAtMillis,
            )
        }
    }

    private fun persistScheduledTodo(
        context: Context,
        todoId: Int,
        profileName: String,
        todoTitle: String,
        hour: Int,
        minute: Int,
        formattedTime: String,
    ) {
        try {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val root = try {
                JSONObject(prefs.getString(KEY_SCHEDULED_ALARMS_JSON, null) ?: "{}")
            } catch (_: Exception) {
                JSONObject()
            }
            val entry = JSONObject().apply {
                put("profileName", profileName)
                put("todoTitle", todoTitle)
                put("hour", hour)
                put("minute", minute)
                put("formattedTime", formattedTime)
            }
            root.put(todoId.toString(), entry)
            prefs.edit().putString(KEY_SCHEDULED_ALARMS_JSON, root.toString()).apply()
        } catch (_: Throwable) {
            // Ignore SharedPreferences access errors in locked/Direct Boot state.
        }
    }

    private fun removePersistedScheduledTodo(context: Context, todoId: Int) {
        try {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_SCHEDULED_ALARMS_JSON, null) ?: return
            val root = try {
                JSONObject(raw)
            } catch (_: Exception) {
                return
            }
            if (root.has(todoId.toString())) {
                root.remove(todoId.toString())
                prefs.edit().putString(KEY_SCHEDULED_ALARMS_JSON, root.toString()).apply()
            }
        } catch (_: Throwable) {
            // Ignore SharedPreferences access errors in locked/Direct Boot state.
        }
    }

    fun cancelTodos(context: Context, todoIds: List<Int>) {
        for (todoId in todoIds) {
            cancelTodo(context, todoId)
        }
    }

    fun notificationIdForTodo(todoId: Int): Int = todoId.hashCode()

    fun addPendingMarkDoneTodoId(context: Context, todoId: Int) {
        try {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val current = prefs.getStringSet(KEY_PENDING_MARK_DONE_IDS, emptySet())
                ?.toMutableSet() ?: mutableSetOf()
            current.add(todoId.toString())
            prefs.edit().putStringSet(KEY_PENDING_MARK_DONE_IDS, current).apply()
        } catch (_: Throwable) {
            // Ignore SharedPreferences access errors.
        }
    }

    fun removePendingMarkDoneTodoId(context: Context, todoId: Int) {
        try {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val current = prefs.getStringSet(KEY_PENDING_MARK_DONE_IDS, emptySet())
                ?.toMutableSet() ?: return
            if (current.remove(todoId.toString())) {
                prefs.edit().putStringSet(KEY_PENDING_MARK_DONE_IDS, current).apply()
            }
        } catch (_: Throwable) {
            // Ignore SharedPreferences access errors.
        }
    }

    fun consumePendingMarkDoneTodoIds(context: Context): List<Int> {
        return try {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getStringSet(KEY_PENDING_MARK_DONE_IDS, emptySet()) ?: emptySet()
            if (raw.isEmpty()) return emptyList()
            prefs.edit().remove(KEY_PENDING_MARK_DONE_IDS).apply()
            raw.mapNotNull { it.toIntOrNull() }
        } catch (_: Throwable) {
            emptyList()
        }
    }

    private fun nextTriggerEpochMillis(hour: Int, minute: Int): Long {
        val now = Calendar.getInstance()
        val target = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, hour)
            set(Calendar.MINUTE, minute)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        if (target.timeInMillis <= now.timeInMillis) {
            target.add(Calendar.DAY_OF_YEAR, 1)
        }
        return target.timeInMillis
    }

    private fun buildAlarmPendingIntent(
        context: Context,
        todoId: Int,
        profileName: String,
        todoTitle: String,
        formattedTime: String,
    ): PendingIntent {
        val intent = Intent(context, TodoAlarmReceiver::class.java).apply {
            action = TodoAlarmReceiver.ACTION_FIRE_TODO_ALARM
            putExtra(TodoAlarmReceiver.EXTRA_TODO_ID, todoId)
            putExtra(TodoAlarmReceiver.EXTRA_PROFILE_NAME, profileName)
            putExtra(TodoAlarmReceiver.EXTRA_TODO_TITLE, todoTitle)
            putExtra(TodoAlarmReceiver.EXTRA_FORMATTED_TIME, formattedTime)
        }
        return PendingIntent.getBroadcast(
            context,
            notificationIdForTodo(todoId),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}
