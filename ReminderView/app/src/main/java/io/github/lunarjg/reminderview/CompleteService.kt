package io.github.lunarjg.reminderview

import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.webkit.CookieManager
import android.widget.Toast
import java.util.UUID
import kotlin.concurrent.thread

/** Ticks one reminder in the background, then updates the widget. */
class CompleteService : Service() {

    private val main = Handler(Looper.getMainLooper())

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val id = intent?.getStringExtra(EXTRA_ID)
        if (id == null) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        val title = intent.getStringExtra(EXTRA_TITLE).orEmpty()
        thread(name = "complete-reminder") {
            val result = complete(id)
            main.post {
                report(id, title, result)
                stopSelf(startId)
            }
        }
        return START_NOT_STICKY
    }

    private fun complete(id: String): CloudKitClient.Result {
        val item = ReminderStore.findItem(this, id)
            ?: return CloudKitClient.Result(CloudKitClient.Outcome.NOT_READY, "unknown reminder")
        val endpoint = ReminderStore.endpoint(this)
        val cookies = endpoint?.let { CookieManager.getInstance().getCookie(it) }
        return try {
            CloudKitClient.complete(item, ReminderStore.load(this)?.zone, endpoint, cookies, replicaId())
        } catch (e: Exception) {
            CloudKitClient.Result(CloudKitClient.Outcome.FAILED, e.javaClass.simpleName)
        }
    }

    private fun report(id: String, title: String, result: CloudKitClient.Result) {
        val message = when (result.outcome) {
            CloudKitClient.Outcome.DONE -> {
                ReminderStore.removeItem(this, id)
                RemindersWidget.updateAll(this)
                getString(R.string.completed, title)
            }
            CloudKitClient.Outcome.NOT_READY -> getString(R.string.complete_not_ready)
            CloudKitClient.Outcome.SIGNED_OUT -> getString(R.string.complete_signed_out)
            CloudKitClient.Outcome.FAILED -> getString(R.string.complete_failed, result.detail)
        }
        Toast.makeText(this, message, Toast.LENGTH_LONG).show()
    }

    /** Identifies this app as a device in the reminders' per-field sync tokens. */
    private fun replicaId(): String {
        val prefs = getSharedPreferences("reminderview", Context.MODE_PRIVATE)
        prefs.getString(KEY_REPLICA, null)?.let { return it }
        val id = UUID.randomUUID().toString().uppercase()
        prefs.edit().putString(KEY_REPLICA, id).apply()
        return id
    }

    companion object {
        const val EXTRA_ID = "io.github.lunarjg.reminderview.REMINDER_ID"
        const val EXTRA_TITLE = "io.github.lunarjg.reminderview.REMINDER_TITLE"
        private const val KEY_REPLICA = "replica_id"
    }
}
