package com.aushadhi.aushadhi_ai

import android.content.Context
import android.media.AudioAttributes
import android.media.Ringtone
import android.media.RingtoneManager
import android.net.Uri
import android.util.Log

/**
 * Single-owner alarm sound player. The receiver starts it; ANY user
 * resolution (Taken / Snooze / tap-to-open / dismiss) must stop it via
 * [stop] — previously the ringtone was fire-and-forget and kept
 * looping after Taken (reviewer/device report).
 */
object AlarmSound {
    private var ringtone: Ringtone? = null

    @Synchronized
    fun play(context: Context, uri: Uri?) {
        stopLocked()
        try {
            val u = uri ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            val rt = RingtoneManager.getRingtone(context, u) ?: return
            rt.audioAttributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build()
            // Spoken phrases must play once, not loop forever.
            rt.isLooping = false
            ringtone = rt
            rt.play()
            Log.i("AushadhiAlarmSound", "playing=${rt.isPlaying} uri=$u")
        } catch (e: Exception) {
            Log.w("AushadhiAlarmSound", "play failed: ${e.message}")
        }
    }

    @Synchronized
    fun stop(context: Context? = null) = stopLocked()

    @Synchronized
    private fun stopLocked() {
        try {
            val rt = ringtone
            if (rt != null && rt.isPlaying) {
                rt.stop()
                Log.i("AushadhiAlarmSound", "stopped")
            }
        } catch (_: Exception) { /* already stopped */ }
        ringtone = null
    }

    @Synchronized
    fun isPlaying(): Boolean = ringtone?.isPlaying == true
}
