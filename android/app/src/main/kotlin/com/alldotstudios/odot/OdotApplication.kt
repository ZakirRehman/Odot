package com.alldotstudios.odot

import android.content.Context
import io.flutter.app.FlutterApplication

/**
 * Application entrypoint that installs the native [CrashActivity] uncaught
 * exception handler before ContentProviders, FlutterLoader, or MainActivity run.
 */
class OdotApplication : FlutterApplication() {
    override fun attachBaseContext(base: Context) {
        super.attachBaseContext(base)
        CrashActivity.installUncaughtExceptionHandler(this)
    }

    override fun onCreate() {
        CrashActivity.installUncaughtExceptionHandler(this)
        try {
            super.onCreate()
        } catch (t: Throwable) {
            CrashActivity.launchForThrowable(
                context = this,
                threadName = Thread.currentThread().name,
                throwable = t,
            )
        }
    }
}
