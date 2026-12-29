package com.aushadhi.aushadhi_ai

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/** Durable alarm specs + registration shared by activity, alarm and boot receivers. */
object AlarmIntents {
    const val PREFS = "aushadhi_alarms"
    const val ACTION_ALARM = "com.aushadhi.ALARM"
    const val ACTION_TAKEN = "com.aushadhi.TAKEN"
    const val ACTION_SNOOZE = "com.aushadhi.SNOOZE"
    const val ACTION_DISMISSED = "com.aushadhi.DISMISSED"

    fun pendingIntent(context: Context, requestCode: Int, cls: Class<*>): PendingIntent {
        val intent = Intent(context, cls).apply {
            action = ACTION_ALARM
            data = Uri.parse("aushadhi://alarm/$requestCode")
            putExtra("requestCode", requestCode)
        }
        return PendingIntent.getBroadcast(
            context, requestCode, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    /** Returns true when the OS accepted registration (exact when permitted, else inexact fallback). */
    fun register(context: Context, requestCode: Int, epochMillis: Long, json: String): Boolean {
        alarmPrefs(context).edit().putString("spec_$requestCode", json).apply()
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = pendingIntent(context, requestCode, AlarmReceiver::class.java)
        val exactAllowed = Build.VERSION.SDK_INT < Build.VERSION_CODES.S || am.canScheduleExactAlarms()
        return try {
            if (exactAllowed && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, epochMillis, pi)
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, epochMillis, pi)
            } else {
                am.set(AlarmManager.RTC_WAKEUP, epochMillis, pi)
            }
            true
        } catch (_: SecurityException) {
            // Exact permission revoked between check and call: inexact fallback, still registered.
            try {
                am.set(AlarmManager.RTC_WAKEUP, epochMillis, pi)
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    fun cancel(context: Context, requestCode: Int) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        am.cancel(pendingIntent(context, requestCode, AlarmReceiver::class.java))
        alarmPrefs(context).edit().remove("spec_$requestCode").apply()
    }

    fun canScheduleExact(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        return am.canScheduleExactAlarms()
    }

    fun specJson(requestCode: Int, occurrenceKey: String, epochMillis: Long, title: String, body: String, soundPath: String? = null): String {
        return JSONObject().apply {
            put("requestCode", requestCode)
            put("occurrenceKey", occurrenceKey)
            put("epochMillis", epochMillis)
            put("title", title)
            put("body", body)
            if (soundPath != null) put("soundPath", soundPath)
        }.toString()
    }

    fun alarmPrefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun queueAction(context: Context, occurrenceKey: String, action: String, atMillis: Long) {
        val prefs = alarmPrefs(context)
        val arr = try {
            JSONArray(prefs.getString("actions_queue", "[]") ?: "[]")
        } catch (_: Exception) {
            JSONArray()
        }
        arr.put(JSONObject().apply {
            put("occurrence_key", occurrenceKey)
            put("action", action)
            put("at", atMillis)
        })
        prefs.edit().putString("actions_queue", arr.toString()).apply()
    }

    fun drainActions(context: Context): List<Map<String, Any>> {
        val prefs = alarmPrefs(context)
        val raw = prefs.getString("actions_queue", "[]") ?: "[]"
        prefs.edit().remove("actions_queue").apply()
        val out = mutableListOf<Map<String, Any>>()
        try {
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                out.add(
                    mapOf(
                        "occurrence_key" to o.optString("occurrence_key"),
                        "action" to o.optString("action"),
                        "at" to o.optLong("at")
                    )
                )
            }
        } catch (_: Exception) { /* malformed queue ignored */ }
        return out
    }
}
