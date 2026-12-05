package com.alldotstudios.odot.alarm

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * Re-arms persisted scheduled todo alarms after device reboot or app update.
 */
class BootCompletedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        try {
            val action = intent?.action ?: return
            if (action == Intent.ACTION_BOOT_COMPLETED ||
                action == Intent.ACTION_LOCKED_BOOT_COMPLETED ||
                action == Intent.ACTION_MY_PACKAGE_REPLACED
            ) {
                TodoAlarmScheduler.reschedulePersistedAlarms(context)
            }
        } catch (t: Throwable) {
            Log.e("ODOT_SAFE", "BootCompletedReceiver guard caught error", t)
        }
    }
}
