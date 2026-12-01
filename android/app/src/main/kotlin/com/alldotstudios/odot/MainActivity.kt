package com.alldotstudios.odot

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var voiceChannel: MethodChannel? = null
    private var pendingVoiceOrbLaunch = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (isVoiceOrbIntent(intent)) {
            pendingVoiceOrbLaunch = true
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (isVoiceOrbIntent(intent)) {
            val channel = voiceChannel
            if (channel != null) {
                channel.invokeMethod("launchVoiceOrb", null)
            } else {
                pendingVoiceOrbLaunch = true
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            VOICE_BRIDGE_CHANNEL
        )
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumePendingVoiceEvent" -> {
                    if (pendingVoiceOrbLaunch) {
                        pendingVoiceOrbLaunch = false
                        result.success(mapOf("type" to "launchVoiceOrb"))
                    } else {
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }
        voiceChannel = channel
    }

    private fun isVoiceOrbIntent(intent: Intent?): Boolean {
        if (intent == null) return false
        if (intent.action == ACTION_LAUNCH_VOICE_ORB) return true
        val uri = intent.data ?: return false
        return uri.scheme == "odot" && uri.host == "voice"
    }

    companion object {
        const val ACTION_LAUNCH_VOICE_ORB = "com.alldotstudios.odot.ACTION_LAUNCH_VOICE_ORB"
        private const val VOICE_BRIDGE_CHANNEL = "com.alldotstudios.odot/voice_bridge"
    }
}
