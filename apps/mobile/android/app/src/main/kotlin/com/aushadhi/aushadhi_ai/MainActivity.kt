package com.aushadhi.aushadhi_ai

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: io.flutter.embedding.engine.FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.aushadhi/alarms")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "scheduleExact" -> {
                        val requestCode = call.argument<Int>("requestCode") ?: 0
                        val occurrenceKey = call.argument<String>("occurrenceKey") ?: ""
                        val epochMillis = (call.argument<Number>("epochMillis"))?.toLong() ?: 0L
                        val title = call.argument<String>("title") ?: "Medicine reminder"
                        val body = call.argument<String>("body") ?: ""
                        val soundPath = call.argument<String>("soundPath")
                        val json = AlarmIntents.specJson(requestCode, occurrenceKey, epochMillis, title, body, soundPath)
                        // Extras ride on the receiver intent via prefs; also attach for receivers
                        // created without prefs (already covered by AlarmReceiver prefs read).
                        val ok = AlarmIntents.register(this, requestCode, epochMillis, json)
                        result.success(ok)
                    }
                    "cancel" -> {
                        val requestCode = call.argument<Int>("requestCode") ?: 0
                        AlarmIntents.cancel(this, requestCode)
                        result.success(null)
                    }
                    "canScheduleExact" -> result.success(AlarmIntents.canScheduleExact(this))
                    "stopAlarmSound" -> {
                        AlarmSound.stop(this)
                        result.success(null)
                    }
                    "getTimeZoneId" -> result.success(TimeZone.getDefault().id)
                    "drainActions" -> result.success(AlarmIntents.drainActions(this))
                    "openExactAlarmSettings" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            try {
                                val i = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                                    data = Uri.parse("package:$packageName")
                                }
                                startActivity(i)
                            } catch (_: Exception) { /* user can use app settings */ }
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Opening the app from an alarm resolves it: stop ringing now.
        AlarmSound.stop(this)
        // No auto-request: Dart asks for notification permission in context.
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        AlarmSound.stop(this)
    }
}
