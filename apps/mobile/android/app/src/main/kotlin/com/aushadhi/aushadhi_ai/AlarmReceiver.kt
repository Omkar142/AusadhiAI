package com.aushadhi.aushadhi_ai

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val prefs = AlarmIntents.alarmPrefs(context)
        val requestCode = intent.getIntExtra("requestCode", -1)
        var title = "Medicine reminder"
        var body = "Open Aushadhi AI to see your saved instructions."
        var occurrenceKey = ""
        if (requestCode >= 0) {
            val raw = prefs.getString("spec_$requestCode", null)
            if (raw != null) {
                try {
                    val o = org.json.JSONObject(raw)
                    title = o.optString("title", title).ifEmpty { title }
                    body = o.optString("body", body).ifEmpty { body }
                    occurrenceKey = o.optString("occurrenceKey")
                } catch (_: Exception) { /* fall back to defaults */ }
            }
            prefs.edit().remove("spec_$requestCode").apply()
        }

        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        // v2 channel: HIGH importance + default notification sound + vibration
        // so a due dose is actually noticed (v1 DEFAULT channel persisted by
        // the system cannot be upgraded in place).
        val channelId = "medication_reminders_v2"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(channelId, "Medication reminders", NotificationManager.IMPORTANCE_HIGH).apply {
                setSound(
                    android.media.RingtoneManager.getDefaultUri(android.media.RingtoneManager.TYPE_NOTIFICATION),
                    android.media.AudioAttributes.Builder()
                        .setUsage(android.media.AudioAttributes.USAGE_NOTIFICATION)
                        .build()
                )
                enableVibration(true)
            }
            manager.createNotificationChannel(channel)
        }

        fun actionIntent(code: Int, actionStr: String, cls: Class<*>, action: String): PendingIntent {
            val i = Intent(context, cls).apply {
                this.action = action
                putExtra("occurrenceKey", occurrenceKey)
                putExtra("requestCode", requestCode)
                putExtra("action", actionStr)
            }
            return PendingIntent.getBroadcast(
                context, code, i,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        val openIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPi = PendingIntent.getActivity(
            context, 7000 + requestCode, openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val builder: Notification.Builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channelId)
        } else {
            @Suppress("DEPRECATION") Notification.Builder(context)
        }
        val notification = builder
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(openPi)
            .setAutoCancel(true)
            .addAction(
                Notification.Action.Builder(null, "Taken",
                    actionIntent(8000 + requestCode, "taken", NotificationActionReceiver::class.java, AlarmIntents.ACTION_TAKEN)).build()
            )
            .addAction(
                Notification.Action.Builder(null, "Snooze 15m",
                    actionIntent(9000 + requestCode, "snooze", NotificationActionReceiver::class.java, AlarmIntents.ACTION_SNOOZE)).build()
            )
            .build()

        try {
            manager.notify(if (requestCode >= 0) requestCode else 42, notification)
        } catch (_: SecurityException) {
            // POST_NOTIFICATIONS not granted: alarm fired, UI stays source of truth on reconcile.
        }
    }
}
