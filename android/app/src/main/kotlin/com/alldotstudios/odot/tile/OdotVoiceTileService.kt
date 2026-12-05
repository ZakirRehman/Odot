package com.alldotstudios.odot.tile

import android.app.PendingIntent
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import android.util.Log
import androidx.annotation.RequiresApi
import com.alldotstudios.odot.MainActivity

/**
 * Android Quick Settings Tile that cold-launches or wakes ODOT directly into
 * the local Voice Orb capture overlay.
 */
@RequiresApi(Build.VERSION_CODES.N)
class OdotVoiceTileService : TileService() {

    override fun onStartListening() {
        super.onStartListening()
        try {
            val tile = qsTile ?: return
            tile.label = "Odot Voice"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                tile.subtitle = "Instant note"
            }
            tile.state = Tile.STATE_INACTIVE
            tile.updateTile()
        } catch (t: Throwable) {
            Log.e("ODOT_SAFE", "OdotVoiceTileService onStartListening guard caught error", t)
        }
    }

    override fun onClick() {
        super.onClick()
        try {
            val intent = Intent(this, MainActivity::class.java).apply {
                action = MainActivity.ACTION_LAUNCH_VOICE_ORB
                data = Uri.parse("odot://voice")
                putExtra("launch_voice", true)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                val pendingIntent = PendingIntent.getActivity(
                    this,
                    REQUEST_CODE_TILE_VOICE,
                    intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                startActivityAndCollapse(pendingIntent)
            } else {
                @Suppress("DEPRECATION")
                startActivityAndCollapse(intent)
            }
        } catch (t: Throwable) {
            Log.e("ODOT_SAFE", "OdotVoiceTileService onClick guard caught error", t)
        }
    }

    companion object {
        private const val REQUEST_CODE_TILE_VOICE = 602
    }
}
