package com.alldotstudios.odot.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.util.Log
import android.view.View
import android.widget.RemoteViews
import com.alldotstudios.odot.MainActivity
import com.alldotstudios.odot.R
import es.antonborri.home_widget.HomeWidgetPlugin

/**
 * ODOT Home Screen AppWidget supporting resizable 2x2, 4x2, and 4x4 placements.
 *
 * Reads the active profile note payload from `HomeWidgetPlugin.getData(context)`
 * and dispatches `odot://open` (card body) and `odot://voice` (mic badge)
 * deep links to [MainActivity].
 */
class OdotNoteWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        try {
            for (appWidgetId in appWidgetIds) {
                updateAppWidget(context, appWidgetManager, appWidgetId)
            }
        } catch (t: Throwable) {
            Log.e("ODOT_SAFE", "OdotNoteWidgetProvider onUpdate guard caught error", t)
        }
    }

    companion object {
        private const val REQUEST_CODE_OPEN = 401
        private const val REQUEST_CODE_VOICE = 402

        fun refreshAllWidgets(context: Context) {
            try {
                val manager = AppWidgetManager.getInstance(context)
                val component = ComponentName(context, OdotNoteWidgetProvider::class.java)
                val ids = manager.getAppWidgetIds(component)
                if (ids.isEmpty()) return

                for (id in ids) {
                    updateAppWidget(context, manager, id)
                }

                val updateIntent = Intent(context, OdotNoteWidgetProvider::class.java).apply {
                    action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                }
                context.sendBroadcast(updateIntent)
            } catch (t: Throwable) {
                Log.e("ODOT_SAFE", "OdotNoteWidgetProvider refreshAllWidgets guard caught error", t)
            }
        }

        internal fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int
        ) {
            val prefs = HomeWidgetPlugin.getData(context)
            val rawNote = prefs.getString("noteText", "") ?: ""
            val noteText = rawNote.trim()
            val profileName = prefs.getString("profileName", "Personal") ?: "Personal"
            val isLive = prefs.getBoolean("isLive", false)

            val views = RemoteViews(context.packageName, R.layout.widget_odot_note)
            views.setTextViewText(R.id.widget_profile_name, profileName)

            if (noteText.isEmpty()) {
                views.setTextViewText(R.id.widget_note_text, "Tap to capture a quick thought...")
                views.setTextColor(R.id.widget_note_text, 0x6BFFFFFF.toInt())
            } else {
                views.setTextViewText(R.id.widget_note_text, noteText)
                views.setTextColor(R.id.widget_note_text, 0xFFFFFFFF.toInt())
            }

            views.setViewVisibility(
                R.id.widget_live_badge,
                if (isLive && noteText.isNotEmpty()) View.VISIBLE else View.GONE
            )

            val openIntent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                data = Uri.parse("odot://open")
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val openPending = PendingIntent.getActivity(
                context,
                REQUEST_CODE_OPEN,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_card_root, openPending)

            val voiceIntent = Intent(context, MainActivity::class.java).apply {
                action = MainActivity.ACTION_LAUNCH_VOICE_ORB
                data = Uri.parse("odot://voice")
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val voicePending = PendingIntent.getActivity(
                context,
                REQUEST_CODE_VOICE,
                voiceIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_voice_button, voicePending)

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
