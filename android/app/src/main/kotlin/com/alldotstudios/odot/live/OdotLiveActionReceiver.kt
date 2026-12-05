package com.alldotstudios.odot.live

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import com.alldotstudios.odot.MainActivity
import com.alldotstudios.odot.widget.OdotNoteWidgetProvider
import es.antonborri.home_widget.HomeWidgetPlugin

/**
 * Handles the **Stop Live** notification action button on Android, clearing the
 * persistent Lock Screen card, refreshing Home Widgets, and notifying Flutter.
 */
class OdotLiveActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        try {
            if (intent?.action != ACTION_STOP_LIVE) return

            OdotLiveNotificationService.end(context)

            val widgetPrefs = HomeWidgetPlugin.getData(context).edit()
            widgetPrefs.putBoolean("isLive", false)
            widgetPrefs.apply()
            OdotNoteWidgetProvider.refreshAllWidgets(context)

            MainActivity.markPendingStopLive(context)
        } catch (t: Throwable) {
            Log.e("ODOT_SAFE", "OdotLiveActionReceiver guard caught error", t)
        }
    }

    companion object {
        const val ACTION_STOP_LIVE = "com.alldotstudios.odot.ACTION_STOP_LIVE"
    }
}
