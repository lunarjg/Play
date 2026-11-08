package io.github.lunarjg.reminderview

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Invisible target of widget taps. A tap on a reminder's check button hands the work to
 * [CompleteService] without showing the app; any other tap opens the app.
 */
class WidgetActionActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val id = intent.getStringExtra(CompleteService.EXTRA_ID)
        if (id != null) {
            startService(
                Intent(this, CompleteService::class.java)
                    .putExtra(CompleteService.EXTRA_ID, id)
                    .putExtra(CompleteService.EXTRA_TITLE, intent.getStringExtra(CompleteService.EXTRA_TITLE)),
            )
        } else {
            startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
        finish()
    }
}
