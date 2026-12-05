package com.alldotstudios.odot

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.os.Process
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowInsets
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import java.io.File
import java.lang.ref.WeakReference
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.system.exitProcess

/**
 * Fallback native crash screen shown when an uncaught fatal [Throwable] occurs
 * before or during Flutter initialization, displaying the full stack trace with
 * one-tap clipboard copy instead of silently closing.
 */
class CrashActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        try {
            @Suppress("DEPRECATION")
            window?.statusBarColor = Color.parseColor("#0E1324")
            @Suppress("DEPRECATION")
            window?.navigationBarColor = Color.parseColor("#0E1324")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                window?.attributes = window?.attributes?.apply {
                    layoutInDisplayCutoutMode =
                        WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                }
            }
        } catch (_: Throwable) {
            // Ignore window styling errors on crash screen.
        }

        val threadName = intent?.getStringExtra(EXTRA_THREAD_NAME)?.takeIf { it.isNotBlank() }
            ?: "unknown"
        val rawStackTrace = resolveStackTrace()

        val density = resources.displayMetrics.density
        fun dp(value: Int): Int = (value * density).toInt()

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#0E1324"))
            setPadding(dp(20), dp(24), dp(20), dp(20))
        }

        root.setOnApplyWindowInsetsListener { view, insets ->
            val topInset: Int
            val bottomInset: Int
            val leftInset: Int
            val rightInset: Int
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val safeInsets = insets.getInsets(
                    WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout()
                )
                topInset = safeInsets.top
                bottomInset = safeInsets.bottom
                leftInset = safeInsets.left
                rightInset = safeInsets.right
            } else {
                @Suppress("DEPRECATION")
                topInset = insets.systemWindowInsetTop
                @Suppress("DEPRECATION")
                bottomInset = insets.systemWindowInsetBottom
                @Suppress("DEPRECATION")
                leftInset = insets.systemWindowInsetLeft
                @Suppress("DEPRECATION")
                rightInset = insets.systemWindowInsetRight
            }
            view.setPadding(
                leftInset + dp(20),
                topInset + dp(16),
                rightInset + dp(20),
                bottomInset + dp(16),
            )
            insets
        }

        val badge = TextView(this).apply {
            text = "CRASH REPORT"
            setTextColor(Color.parseColor("#FF8A80"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
            setPadding(dp(10), dp(4), dp(10), dp(4))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#33FF5252"))
                cornerRadius = dp(999).toFloat()
                setStroke(dp(1), Color.parseColor("#66FF5252"))
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }

        val titleView = TextView(this).apply {
            text = "ODOT stopped unexpectedly"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f)
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            setPadding(0, dp(12), 0, dp(4))
        }

        val subtitleView = TextView(this).apply {
            text = "Thread: $threadName • Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})"
            setTextColor(Color.parseColor("#94A3B8"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            setPadding(0, 0, 0, dp(14))
        }

        val buttonRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                bottomMargin = dp(14)
            }
        }

        val copyButton = Button(this).apply {
            text = "Copy Crash Log"
            isAllCaps = false
            setTextColor(Color.parseColor("#0E1324"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            setPadding(dp(16), dp(10), dp(16), dp(10))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#F8FAFC"))
                cornerRadius = dp(12).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(
                0,
                LinearLayout.LayoutParams.WRAP_CONTENT,
                1f
            ).apply {
                marginEnd = dp(10)
            }
            setOnClickListener {
                copyCrashLog(rawStackTrace, threadName)
            }
        }

        val restartButton = Button(this).apply {
            text = "Restart App"
            isAllCaps = false
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            setPadding(dp(16), dp(10), dp(16), dp(10))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#1E293B"))
                cornerRadius = dp(12).toFloat()
                setStroke(dp(1), Color.parseColor("#334155"))
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
            setOnClickListener {
                val launchIntent = Intent(this@CrashActivity, MainActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
                }
                startActivity(launchIntent)
                finish()
            }
        }

        buttonRow.addView(copyButton)
        buttonRow.addView(restartButton)

        val traceTextView = TextView(this).apply {
            text = rawStackTrace
            setTextColor(Color.parseColor("#E2E8F0"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            typeface = Typeface.MONOSPACE
            setTextIsSelectable(true)
            setLineSpacing(0f, 1.25f)
            setPadding(dp(14), dp(14), dp(14), dp(14))
        }

        val scrollView = ScrollView(this).apply {
            isFillViewport = true
            overScrollMode = View.OVER_SCROLL_ALWAYS
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#161D35"))
                cornerRadius = dp(14).toFloat()
                setStroke(dp(1), Color.parseColor("#2A3556"))
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
            addView(traceTextView)
        }

        root.addView(badge)
        root.addView(titleView)
        root.addView(subtitleView)
        root.addView(buttonRow)
        root.addView(scrollView)

        setContentView(root)
    }

    private fun resolveStackTrace(): String {
        val fromIntent = intent?.getStringExtra(EXTRA_STACK_TRACE)?.takeIf { it.isNotBlank() }
        if (fromIntent != null) return fromIntent
        return try {
            val fallbackFile = File(filesDir, CRASH_LOG_FILE_NAME)
            if (fallbackFile.exists()) {
                fallbackFile.readText(Charsets.UTF_8).takeIf { it.isNotBlank() }
                    ?: "No stack trace captured."
            } else {
                "No stack trace captured."
            }
        } catch (_: Throwable) {
            "No stack trace captured."
        }
    }

    private fun copyCrashLog(stackTrace: String, threadName: String) {
        try {
            val payload = buildString {
                appendLine("ODOT Crash Log")
                appendLine("App: $packageName")
                appendLine("Android: ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})")
                appendLine("Device: ${Build.MANUFACTURER} ${Build.MODEL}")
                appendLine("Thread: $threadName")
                appendLine("---")
                append(stackTrace)
            }
            val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
            clipboard?.setPrimaryClip(ClipData.newPlainText("ODOT Crash Log", payload))
            Toast.makeText(this, "Crash log copied to clipboard", Toast.LENGTH_SHORT).show()
        } catch (_: Throwable) {
            Toast.makeText(this, "Unable to copy crash log", Toast.LENGTH_SHORT).show()
        }
    }

    private class OdotUncaughtExceptionHandler(
        private val appContext: Context,
        private val previousHandler: Thread.UncaughtExceptionHandler?,
    ) : Thread.UncaughtExceptionHandler {
        override fun uncaughtException(thread: Thread, throwable: Throwable) {
            if (!crashScreenLaunching.compareAndSet(false, true)) {
                previousHandler?.uncaughtException(thread, throwable)
                return
            }
            val launched = launchInternal(appContext, thread.name, throwable)
            if (!launched) {
                previousHandler?.uncaughtException(thread, throwable)
            }
        }
    }

    companion object {
        private const val SAFE_LOG_TAG = "ODOT_SAFE"
        private const val MAX_CRASH_TRACE_CHARS = 65536
        private const val CRASH_LOG_FILE_NAME = "odot_last_crash.txt"
        const val EXTRA_STACK_TRACE = "extra_stack_trace"
        const val EXTRA_THREAD_NAME = "extra_thread_name"

        private val crashHandlerInstalled = AtomicBoolean(false)
        private val crashScreenLaunching = AtomicBoolean(false)
        private var foregroundActivityRef: WeakReference<Activity>? = null

        fun setForegroundActivity(activity: Activity?) {
            foregroundActivityRef = if (activity != null) WeakReference(activity) else null
        }

        fun installUncaughtExceptionHandler(context: Context) {
            if (!crashHandlerInstalled.compareAndSet(false, true)) return
            try {
                val previous = Thread.getDefaultUncaughtExceptionHandler()
                if (previous !is OdotUncaughtExceptionHandler) {
                    Thread.setDefaultUncaughtExceptionHandler(
                        OdotUncaughtExceptionHandler(
                            appContext = context.applicationContext ?: context,
                            previousHandler = previous,
                        )
                    )
                }
            } catch (t: Throwable) {
                crashHandlerInstalled.set(false)
                Log.e(SAFE_LOG_TAG, "Failed installing uncaught exception handler", t)
            }
        }

        fun launchForThrowable(context: Context, threadName: String, throwable: Throwable) {
            if (!crashScreenLaunching.compareAndSet(false, true)) return
            launchInternal(context.applicationContext ?: context, threadName, throwable)
        }

        private fun launchInternal(
            appContext: Context,
            threadName: String,
            throwable: Throwable,
        ): Boolean {
            return try {
                val rawTrace = Log.getStackTraceString(throwable)
                    .ifBlank { throwable.toString() }
                val boundedTrace = if (rawTrace.length > MAX_CRASH_TRACE_CHARS) {
                    rawTrace.substring(0, MAX_CRASH_TRACE_CHARS) + "\n... (truncated)"
                } else {
                    rawTrace
                }
                Log.e(SAFE_LOG_TAG, "Uncaught exception on thread $threadName", throwable)

                try {
                    File(appContext.filesDir, CRASH_LOG_FILE_NAME).writeText(
                        boundedTrace,
                        Charsets.UTF_8,
                    )
                } catch (_: Throwable) {
                    // Best-effort disk backup in case Intent extras are trimmed.
                }

                val crashIntent = Intent(appContext, CrashActivity::class.java).apply {
                    addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TASK or
                            Intent.FLAG_ACTIVITY_NO_ANIMATION
                    )
                    putExtra(EXTRA_STACK_TRACE, boundedTrace)
                    putExtra(EXTRA_THREAD_NAME, threadName)
                }

                val activeActivity = foregroundActivityRef?.get()?.takeIf {
                    !it.isFinishing && !it.isDestroyed
                }
                if (activeActivity != null) {
                    try {
                        activeActivity.startActivity(crashIntent)
                    } catch (_: Throwable) {
                        appContext.startActivity(crashIntent)
                    }
                } else {
                    appContext.startActivity(crashIntent)
                }

                try {
                    Thread.sleep(120)
                } catch (_: Throwable) {
                    // Ignore sleep interruption during fatal shutdown.
                }
                Process.killProcess(Process.myPid())
                exitProcess(10)
            } catch (handlerError: Throwable) {
                Log.e(SAFE_LOG_TAG, "Failed to launch CrashActivity", handlerError)
                false
            }
        }
    }
}
