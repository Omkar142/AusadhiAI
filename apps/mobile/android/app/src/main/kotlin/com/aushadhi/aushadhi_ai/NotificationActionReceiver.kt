package com.aushadhi.aushadhi_ai

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class NotificationActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val occurrenceKey = intent.getStringExtra("occurrenceKey") ?: ""
        val action = intent.getStringExtra("action") ?: ""
        val requestCode = intent.getIntExtra("requestCode", -1)
        if (occurrenceKey.isNotEmpty() && action.isNotEmpty()) {
            AlarmIntents.queueAction(context, occurrenceKey, action, System.currentTimeMillis())
        }
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (requestCode >= 0) manager.cancel(requestCode)
    }
}
