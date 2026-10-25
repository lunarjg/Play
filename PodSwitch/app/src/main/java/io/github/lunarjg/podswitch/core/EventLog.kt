package io.github.lunarjg.podswitch.core

import android.util.Log
import java.text.SimpleDateFormat
import java.util.ArrayDeque
import java.util.Date
import java.util.Locale

/** Small in-memory log shown in the app so the user can see why something did or did not happen. */
object EventLog {
    private const val TAG = "PodSwitch"
    private const val MAX_LINES = 60
    private val lines = ArrayDeque<String>()
    private val format = SimpleDateFormat("HH:mm:ss", Locale.KOREA)

    @Synchronized
    fun add(message: String) {
        Log.i(TAG, message)
        lines.addFirst("${format.format(Date())}  $message")
        while (lines.size > MAX_LINES) lines.removeLast()
    }

    @Synchronized
    fun text(): String = lines.joinToString("\n")
}
