package com.aushadhi.aushadhi_ai

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class NotificationActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        // Stop sound FIRST on every resolution (Taken/Snooze/dismiss):
        // the user must never hear ringing after acting.
        AlarmSound.stop(context)
        val occurrenceKey = intent.getStringExtra("occurrenceKey") ?: ""
        val action = intent.getStringExtra("action") ?: ""
        val requestCode = intent.getIntExtra("requestCode", -1)
        if (action == "dismissed") {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (requestCode >= 0) manager.cancel(requestCode)
            return
        }
        if (occurrenceKey.isNotEmpty() && action.isNotEmpty()) {
            AlarmIntents.queueAction(context, occurrenceKey, action, System.currentTimeMillis())
        }
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (requestCode >= 0) manager.cancel(requestCode)
    }
}
