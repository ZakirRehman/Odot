package com.alldotstudios.odot

import android.Manifest
import android.app.Activity
import android.app.StatusBarManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Log
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.core.view.WindowCompat
import com.alldotstudios.odot.alarm.TodoAlarmScheduler
import com.alldotstudios.odot.live.OdotLiveNotificationService
import com.alldotstudios.odot.tile.OdotVoiceTileService
import com.alldotstudios.odot.widget.OdotNoteWidgetProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.lang.ref.WeakReference

class MainActivity : FlutterActivity() {
    private var voiceChannel: MethodChannel? = null
    private var liveSurfaceChannel: MethodChannel? = null
    private var todoSchedulerChannel: MethodChannel? = null
    private var backupChannel: MethodChannel? = null
    private var pendingVoiceOrbLaunch = false
    private var pendingOpenDeepLink = false
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingBackupPickResult: MethodChannel.Result? = null
    private var pendingLiveNoteText: String? = null
    private var pendingLiveProfileName: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        CrashActivity.installUncaughtExceptionHandler(applicationContext ?: this)
        super.onCreate(savedInstanceState)
        CrashActivity.setForegroundActivity(this)
        configureEdgeToEdgeSystemBars()
        activeInstance = WeakReference(this)
        try {
            TodoAlarmScheduler.reschedulePersistedAlarms(this)
        } catch (t: Throwable) {
            Log.e(SAFE_LOG_TAG, "Startup guard caught alarm reschedule error", t)
        }
        try {
            handleIntent(intent)
        } catch (t: Throwable) {
            Log.e(SAFE_LOG_TAG, "Startup guard caught handleIntent error", t)
        }
    }

    @Suppress("DEPRECATION")
    private fun configureEdgeToEdgeSystemBars() {
        try {
            val currentWindow = window ?: return
            WindowCompat.setDecorFitsSystemWindows(currentWindow, false)
            currentWindow.statusBarColor = Color.TRANSPARENT
            currentWindow.navigationBarColor = Color.TRANSPARENT
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                currentWindow.isNavigationBarContrastEnforced = false
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val attrs = currentWindow.attributes
                if (attrs != null) {
                    attrs.layoutInDisplayCutoutMode =
                        WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                    currentWindow.attributes = attrs
                }
            }
            val decorView = currentWindow.decorView
            val controller = WindowCompat.getInsetsController(currentWindow, decorView)
            controller.isAppearanceLightStatusBars = false
            controller.isAppearanceLightNavigationBars = false
        } catch (t: Throwable) {
            Log.e(SAFE_LOG_TAG, "Startup guard caught edge-to-edge error", t)
        }
    }

    override fun onDestroy() {
        if (activeInstance?.get() === this) {
            activeInstance = null
            CrashActivity.setForegroundActivity(null)
        }
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val safeIntent: Intent? = intent
        if (safeIntent == null) return
        try {
            setIntent(safeIntent)
        } catch (t: Throwable) {
            Log.e(SAFE_LOG_TAG, "Startup guard caught setIntent error", t)
        }
        handleIntent(safeIntent, dispatchToActiveChannel = true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = try {
            flutterEngine.dartExecutor.binaryMessenger
        } catch (t: Throwable) {
            Log.e(SAFE_LOG_TAG, "Startup guard caught binaryMessenger error", t)
            return
        }

        try {
            val vChannel = MethodChannel(messenger, VOICE_BRIDGE_CHANNEL)
            vChannel.setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "consumePendingVoiceEvent" -> {
                            val queued = consumeBackgroundVoiceQueue(this)
                            if (queued.isNotEmpty()) {
                                pendingVoiceOrbLaunch = false
                                pendingOpenDeepLink = false
                                result.success(
                                    mapOf(
                                        "type" to "siriCapturedNote",
                                        "transcript" to queued.joinToString("\n")
                                    )
                                )
                            } else if (pendingVoiceOrbLaunch) {
                                pendingVoiceOrbLaunch = false
                                pendingOpenDeepLink = false
                                result.success(mapOf("type" to "launchVoiceOrb"))
                            } else {
                                result.success(null)
                            }
                        }
                        "consumePendingVoiceQueue" -> {
                            result.success(consumeBackgroundVoiceQueue(this))
                        }
                        "hasPendingDeepLink" -> {
                            val hasPending = pendingVoiceOrbLaunch ||
                                pendingOpenDeepLink ||
                                hasBackgroundVoiceQueue(this)
                            pendingOpenDeepLink = false
                            result.success(hasPending)
                        }
                        "canPinQuickSettingsTile" -> {
                            result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
                        }
                        "requestAddQuickSettingsTile" -> {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                val statusBarManager = getSystemService(StatusBarManager::class.java)
                                if (statusBarManager == null) {
                                    result.success(false)
                                    return@setMethodCallHandler
                                }
                                statusBarManager.requestAddTileService(
                                    ComponentName(this, OdotVoiceTileService::class.java),
                                    "Odot Voice",
                                    Icon.createWithResource(this, R.drawable.ic_odot_tile),
                                    mainExecutor
                                ) { status ->
                                    val pinned =
                                        status == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED ||
                                            status == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED
                                    try {
                                        result.success(pinned)
                                    } catch (t: Throwable) {
                                        Log.e(SAFE_LOG_TAG, "Quick Settings tile result guard caught error", t)
                                    }
                                }
                            } else {
                                result.success(false)
                            }
                        }
                        else -> result.notImplemented()
                    }
                } catch (t: Throwable) {
                    Log.e(SAFE_LOG_TAG, "Voice channel call guard caught error", t)
                    result.success(null)
                }
            }
            voiceChannel = vChannel
        } catch (t: Throwable) {
            Log.e(SAFE_LOG_TAG, "Startup guard caught voice channel setup error", t)
        }

        try {
            val bChannel = MethodChannel(messenger, BACKUP_BRIDGE_CHANNEL)
            bChannel.setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "shareBackupFile" -> {
                            val fileName = (call.argument<String>("fileName") ?: "odot_backup.odot")
                                .substringAfterLast('/')
                                .substringAfterLast('\\')
                                .ifBlank { "odot_backup.odot" }
                            val filePath = call.argument<String>("filePath")
                            val jsonContent = call.argument<String>("jsonContent")
                            val backupsDir = File(cacheDir, "backups").apply { mkdirs() }
                            val backupFile = File(backupsDir, fileName)
                            if (!filePath.isNullOrBlank()) {
                                val sourceFile = File(filePath)
                                if (!sourceFile.exists()) {
                                    result.error("MISSING_FILE", "Backup source file not found", null)
                                    return@setMethodCallHandler
                                }
                                sourceFile.copyTo(backupFile, overwrite = true)
                            } else if (jsonContent != null) {
                                backupFile.writeText(jsonContent, Charsets.UTF_8)
                            } else {
                                result.error("INVALID_ARGS", "Missing filePath or jsonContent", null)
                                return@setMethodCallHandler
                            }
                            val contentUri = FileProvider.getUriForFile(
                                this,
                                "${applicationContext.packageName}.fileprovider",
                                backupFile
                            )
                            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                                type = call.argument<String>("mimeType") ?: "application/json"
                                putExtra(Intent.EXTRA_STREAM, contentUri)
                                putExtra(Intent.EXTRA_SUBJECT, fileName)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            startActivity(Intent.createChooser(shareIntent, "Export ODOT Backup"))
                            result.success(true)
                        }
                        "pickBackupFile" -> {
                            pendingBackupPickResult?.success(null)
                            pendingBackupPickResult = result
                            val openIntent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                                putExtra(
                                    Intent.EXTRA_MIME_TYPES,
                                    arrayOf("application/json", "text/plain", "application/octet-stream")
                                )
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(openIntent, REQUEST_CODE_PICK_BACKUP)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Throwable) {
                    Log.e(SAFE_LOG_TAG, "Backup channel call guard caught error", e)
                    result.error("BACKUP_ERROR", e.localizedMessage ?: "Backup operation failed", null)
                }
            }
            backupChannel = bChannel
        } catch (t: Throwable) {
            Log.e(SAFE_LOG_TAG, "Startup guard caught backup channel setup error", t)
        }

        try {
            val lChannel = MethodChannel(messenger, LIVE_SURFACE_CHANNEL)
            lChannel.setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "startOrUpdateLive" -> {
                            val noteText = (call.argument<String>("noteText") ?: "").trim()
                            val profileName = call.argument<String>("profileName") ?: "Personal"
                            val requestPermission = call.argument<Boolean>("requestPermission") ?: false

                            if (noteText.isEmpty()) {
                                OdotLiveNotificationService.end(this)
                                OdotNoteWidgetProvider.refreshAllWidgets(this)
                                result.success(mapOf("status" to "unavailable"))
                                return@setMethodCallHandler
                            }

                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                val granted = ContextCompat.checkSelfPermission(
                                    this,
                                    Manifest.permission.POST_NOTIFICATIONS
                                ) == PackageManager.PERMISSION_GRANTED

                                if (!granted) {
                                    if (requestPermission && pendingPermissionResult == null) {
                                        pendingPermissionResult = result
                                        pendingLiveNoteText = noteText
                                        pendingLiveProfileName = profileName
                                        ActivityCompat.requestPermissions(
                                            this,
                                            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                            REQUEST_CODE_POST_NOTIFICATIONS
                                        )
                                    } else {
                                        result.success(
                                            mapOf(
                                                "status" to "permissionDenied",
                                                "message" to "Enable notifications in Settings to pin Live notes to your Lock Screen."
                                            )
                                        )
                                    }
                                    return@setMethodCallHandler
                                }
                            }

                            OdotLiveNotificationService.startOrUpdate(this, noteText, profileName)
                            OdotNoteWidgetProvider.refreshAllWidgets(this)
                            result.success(mapOf("status" to "notificationFallback"))
                        }
                        "endLive" -> {
                            OdotLiveNotificationService.end(this)
                            OdotNoteWidgetProvider.refreshAllWidgets(this)
                            result.success(null)
                        }
                        "openNotificationSettings" -> {
                            val intent = Intent().apply {
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                    action = Settings.ACTION_APP_NOTIFICATION_SETTINGS
                                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                } else {
                                    action = Settings.ACTION_APPLICATION_DETAILS_SETTINGS
                                    data = Uri.fromParts("package", packageName, null)
                                }
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(null)
                        }
                        "consumePendingStopLive" -> {
                            val pending = try {
                                val prefs = getSharedPreferences(LIVE_PREFS, Context.MODE_PRIVATE)
                                val flag = prefs.getBoolean(KEY_PENDING_STOP_LIVE, false)
                                if (flag) {
                                    prefs.edit().remove(KEY_PENDING_STOP_LIVE).apply()
                                }
                                flag
                            } catch (t: Throwable) {
                                Log.e(SAFE_LOG_TAG, "Startup guard caught consumePendingStopLive error", t)
                                false
                            }
                            result.success(pending)
                        }
                        else -> result.notImplemented()
                    }
                } catch (t: Throwable) {
                    Log.e(SAFE_LOG_TAG, "Live surface channel call guard caught error", t)
                    result.success(null)
                }
            }
            liveSurfaceChannel = lChannel
        } catch (t: Throwable) {
            Log.e(SAFE_LOG_TAG, "Startup guard caught live surface channel setup error", t)
        }

        try {
            val tChannel = MethodChannel(messenger, TODO_SCHEDULER_CHANNEL)
            tChannel.setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "scheduleTodo" -> {
                            val todoId = call.argument<Int>("todoId")
                            val hour = call.argument<Int>("hour")
                            val minute = call.argument<Int>("minute")
                            if (todoId == null || hour == null || minute == null) {
                                result.success(null)
                                return@setMethodCallHandler
                            }
                            val profileName = call.argument<String>("profileName") ?: "Personal"
                            val todoTitle = call.argument<String>("todoTitle") ?: "Todo"
                            val formattedTime = call.argument<String>("formattedTime") ?: ""
                            TodoAlarmScheduler.scheduleTodo(
                                context = this,
                                todoId = todoId,
                                profileName = profileName,
                                todoTitle = todoTitle,
                                hour = hour,
                                minute = minute,
                                formattedTime = formattedTime,
                            )
                            result.success(null)
                        }
                        "cancelTodo" -> {
                            val todoId = call.argument<Int>("todoId")
                            if (todoId != null) {
                                TodoAlarmScheduler.cancelTodo(this, todoId)
                            }
                            result.success(null)
                        }
                        "cancelTodos" -> {
                            val todoIds = call.argument<List<Int>>("todoIds") ?: emptyList()
                            TodoAlarmScheduler.cancelTodos(this, todoIds)
                            result.success(null)
                        }
                        "consumePendingMarkDoneTodoIds" -> {
                            val ids = try {
                                TodoAlarmScheduler.consumePendingMarkDoneTodoIds(this)
                            } catch (t: Throwable) {
                                Log.e(SAFE_LOG_TAG, "Startup guard caught consumePendingMarkDoneTodoIds error", t)
                                emptyList()
                            }
                            result.success(ids)
                        }
                        else -> result.notImplemented()
                    }
                } catch (t: Throwable) {
                    Log.e(SAFE_LOG_TAG, "Todo scheduler channel call guard caught error", t)
                    result.success(null)
                }
            }
            todoSchedulerChannel = tChannel
        } catch (t: Throwable) {
            Log.e(SAFE_LOG_TAG, "Startup guard caught todo scheduler channel setup error", t)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        try {
            if (requestCode == REQUEST_CODE_POST_NOTIFICATIONS) {
                val result = pendingPermissionResult
                val noteText = pendingLiveNoteText
                val profileName = pendingLiveProfileName ?: "Personal"
                pendingPermissionResult = null
                pendingLiveNoteText = null
                pendingLiveProfileName = null

                if (result != null) {
                    val granted = grantResults.isNotEmpty() &&
                        grantResults[0] == PackageManager.PERMISSION_GRANTED
                    if (granted && !noteText.isNullOrEmpty()) {
                        OdotLiveNotificationService.startOrUpdate(this, noteText, profileName)
                        OdotNoteWidgetProvider.refreshAllWidgets(this)
                        result.success(mapOf("status" to "notificationFallback"))
                    } else {
                        result.success(
                            mapOf(
                                "status" to "permissionDenied",
                                "message" to "Enable notifications in Settings to pin Live notes to your Lock Screen."
                            )
                        )
                    }
                }
            }
        } catch (t: Throwable) {
            Log.e(SAFE_LOG_TAG, "onRequestPermissionsResult guard caught error", t)
        }
    }

    @Deprecated("Handled via ActivityCompat.requestPermissionsResult & FileProvider restore")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        try {
            if (requestCode == REQUEST_CODE_PICK_BACKUP) {
                val callback = pendingBackupPickResult
                pendingBackupPickResult = null
                if (callback == null) return
                val uri = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    callback.success(null)
                    return
                }
                try {
                    val rawText = contentResolver.openInputStream(uri)?.bufferedReader(Charsets.UTF_8)
                        ?.use { it.readText() }
                    callback.success(rawText)
                } catch (e: Exception) {
                    callback.error("READ_FAILED", e.localizedMessage ?: "Failed to read backup", null)
                }
            }
        } catch (t: Throwable) {
            Log.e(SAFE_LOG_TAG, "onActivityResult guard caught error", t)
        }
    }

    private fun deliverTodoMarkDoneToFlutter(todoId: Int) {
        try {
            todoSchedulerChannel?.invokeMethod(
                "markTodoDoneFromNotification",
                mapOf("todoId" to todoId),
                object : MethodChannel.Result {
                    override fun success(result: Any?) {
                        if (result == true) {
                            TodoAlarmScheduler.removePendingMarkDoneTodoId(this@MainActivity, todoId)
                        }
                    }

                    override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {}
                    override fun notImplemented() {}
                }
            )
        } catch (t: Throwable) {
            Log.e(SAFE_LOG_TAG, "deliverTodoMarkDoneToFlutter guard caught error", t)
        }
    }

    private fun deliverStopLiveToFlutter() {
        try {
            liveSurfaceChannel?.invokeMethod("stopLiveFromNotification", null, object : MethodChannel.Result {
                override fun success(result: Any?) {
                    if (result == true) {
                        try {
                            getSharedPreferences(LIVE_PREFS, Context.MODE_PRIVATE)
                                .edit()
                                .remove(KEY_PENDING_STOP_LIVE)
                                .apply()
                        } catch (t: Throwable) {
                            Log.e(SAFE_LOG_TAG, "Startup guard caught clear pending stop live error", t)
                        }
                    }
                }

                override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {}
                override fun notImplemented() {}
            })
        } catch (t: Throwable) {
            Log.e(SAFE_LOG_TAG, "deliverStopLiveToFlutter guard caught error", t)
        }
    }

    private fun handleIntent(intent: Intent?, dispatchToActiveChannel: Boolean = false) {
        if (intent == null) return
        try {
            val capturedTranscript = extractAssistantTranscript(intent)
            if (capturedTranscript != null) {
                val channel = if (dispatchToActiveChannel) voiceChannel else null
                if (channel != null) {
                    channel.invokeMethod("siriCapturedNote", mapOf("transcript" to capturedTranscript))
                } else {
                    enqueueBackgroundVoiceUtterance(this, capturedTranscript)
                    pendingOpenDeepLink = true
                }
                return
            }
            if (isVoiceOrbIntent(intent)) {
                val channel = if (dispatchToActiveChannel) voiceChannel else null
                if (channel != null) {
                    channel.invokeMethod("launchVoiceOrb", null)
                } else {
                    pendingVoiceOrbLaunch = true
                }
            } else if (isOdotDeepLinkIntent(intent)) {
                pendingOpenDeepLink = true
            }
        } catch (t: Throwable) {
            Log.e(SAFE_LOG_TAG, "Startup guard caught handleIntent error", t)
        }
    }

    private fun extractAssistantTranscript(intent: Intent?): String? {
        if (intent == null) return null
        val uri = safeUri(intent)
        val candidate = safeStringExtra(intent, "thing.name")
            ?: safeStringExtra(intent, "name")
            ?: safeStringExtra(intent, Intent.EXTRA_TEXT)
            ?: safeQueryParameter(uri, "text")
            ?: safeQueryParameter(uri, "note")
        val trimmed = candidate?.trim()
        return if (!trimmed.isNullOrEmpty()) trimmed else null
    }

    private fun isVoiceOrbIntent(intent: Intent?): Boolean {
        if (intent == null) return false
        if (safeAction(intent) == ACTION_LAUNCH_VOICE_ORB) return true
        if (safeBooleanExtra(intent, "launch_voice", false)) return true
        val uri = safeUri(intent) ?: return false
        return uri.scheme.equals("odot", ignoreCase = true) &&
            uri.host.equals("voice", ignoreCase = true)
    }

    private fun isOdotDeepLinkIntent(intent: Intent?): Boolean {
        val uri = safeUri(intent) ?: return false
        return uri.scheme.equals("odot", ignoreCase = true)
    }

    private fun safeAction(intent: Intent?): String? =
        try {
            intent?.action
        } catch (_: Throwable) {
            null
        }

    private fun safeUri(intent: Intent?): Uri? =
        try {
            intent?.data
        } catch (_: Throwable) {
            null
        }

    private fun safeStringExtra(intent: Intent?, key: String): String? =
        try {
            intent?.getStringExtra(key)
        } catch (_: Throwable) {
            null
        }

    private fun safeBooleanExtra(intent: Intent?, key: String, defaultValue: Boolean): Boolean =
        try {
            intent?.getBooleanExtra(key, defaultValue) ?: defaultValue
        } catch (_: Throwable) {
            defaultValue
        }

    private fun safeQueryParameter(uri: Uri?, key: String): String? =
        try {
            if (uri != null && uri.isHierarchical) uri.getQueryParameter(key) else null
        } catch (_: Throwable) {
            null
        }

    companion object {
        private const val SAFE_LOG_TAG = "ODOT_SAFE"
        const val ACTION_LAUNCH_VOICE_ORB = "com.alldotstudios.odot.ACTION_LAUNCH_VOICE_ORB"
        private const val VOICE_BRIDGE_CHANNEL = "com.alldotstudios.odot/voice_bridge"
        private const val LIVE_SURFACE_CHANNEL = "com.alldotstudios.odot/live_surface"
        private const val TODO_SCHEDULER_CHANNEL = "com.alldotstudios.odot/todo_scheduler"
        private const val BACKUP_BRIDGE_CHANNEL = "com.alldotstudios.odot/backup_bridge"
        private const val REQUEST_CODE_POST_NOTIFICATIONS = 601
        private const val REQUEST_CODE_PICK_BACKUP = 603
        private const val LIVE_PREFS = "odot_live_prefs"
        private const val KEY_PENDING_STOP_LIVE = "pending_stop_live"
        private const val VOICE_PREFS = "odot_voice_prefs"
        private const val KEY_PENDING_VOICE_QUEUE = "pending_voice_queue"

        private var activeInstance: WeakReference<MainActivity>? = null

        private fun enqueueBackgroundVoiceUtterance(context: Context, transcript: String) {
            val trimmed = transcript.trim()
            if (trimmed.isEmpty()) return
            try {
                val prefs = context.getSharedPreferences(VOICE_PREFS, Context.MODE_PRIVATE)
                val existing = prefs.getString(KEY_PENDING_VOICE_QUEUE, null)
                val combined = if (existing.isNullOrBlank()) trimmed else "$existing\n$trimmed"
                prefs.edit().putString(KEY_PENDING_VOICE_QUEUE, combined).apply()
            } catch (t: Throwable) {
                Log.e(SAFE_LOG_TAG, "Startup guard caught enqueueBackgroundVoiceUtterance error", t)
            }
        }

        private fun hasBackgroundVoiceQueue(context: Context): Boolean {
            return try {
                val raw = context.getSharedPreferences(VOICE_PREFS, Context.MODE_PRIVATE)
                    .getString(KEY_PENDING_VOICE_QUEUE, null)
                !raw.isNullOrBlank()
            } catch (t: Throwable) {
                Log.e(SAFE_LOG_TAG, "Startup guard caught hasBackgroundVoiceQueue error", t)
                false
            }
        }

        private fun consumeBackgroundVoiceQueue(context: Context): List<String> {
            return try {
                val prefs = context.getSharedPreferences(VOICE_PREFS, Context.MODE_PRIVATE)
                val raw = prefs.getString(KEY_PENDING_VOICE_QUEUE, null)
                if (raw.isNullOrBlank()) return emptyList()
                prefs.edit().remove(KEY_PENDING_VOICE_QUEUE).apply()
                raw.split('\n').map { it.trim() }.filter { it.isNotEmpty() }
            } catch (t: Throwable) {
                Log.e(SAFE_LOG_TAG, "Startup guard caught consumeBackgroundVoiceQueue error", t)
                emptyList()
            }
        }

        fun markPendingStopLive(context: Context) {
            try {
                context.getSharedPreferences(LIVE_PREFS, Context.MODE_PRIVATE)
                    .edit()
                    .putBoolean(KEY_PENDING_STOP_LIVE, true)
                    .apply()
            } catch (t: Throwable) {
                Log.e(SAFE_LOG_TAG, "Startup guard caught markPendingStopLive error", t)
            }
            try {
                activeInstance?.get()?.runOnUiThread {
                    activeInstance?.get()?.deliverStopLiveToFlutter()
                }
            } catch (t: Throwable) {
                Log.e(SAFE_LOG_TAG, "markPendingStopLive UI dispatch guard caught error", t)
            }
        }

        fun markPendingTodoDone(context: Context, todoId: Int) {
            try {
                TodoAlarmScheduler.cancelTodo(context, todoId)
                TodoAlarmScheduler.addPendingMarkDoneTodoId(context, todoId)
                activeInstance?.get()?.runOnUiThread {
                    activeInstance?.get()?.deliverTodoMarkDoneToFlutter(todoId)
                }
            } catch (t: Throwable) {
                Log.e(SAFE_LOG_TAG, "markPendingTodoDone guard caught error", t)
            }
        }
    }
}
