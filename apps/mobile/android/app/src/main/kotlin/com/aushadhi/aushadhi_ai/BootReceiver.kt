package com.aushadhi.aushadhi_ai

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Re-registers durable future alarm specs after reboot/time changes. Past
 *  specs are dropped — never a catch-up dose alarm (SCHEDULER_CONTRACT). */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val prefs = AlarmIntents.alarmPrefs(context)
        val now = System.currentTimeMillis()
        for ((key, value) in prefs.all) {
            if (!key.startsWith("spec_") || value !is String) continue
            try {
                val o = org.json.JSONObject(value)
                val code = o.getInt("requestCode")
                val epoch = o.getLong("epochMillis")
                if (epoch > now) {
                    AlarmIntents.register(context, code, epoch, value)
                } else {
                    prefs.edit().remove(key).apply()
                }
            } catch (_: Exception) { /* skip malformed spec */ }
        }
    }
}
