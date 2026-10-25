/*
    LibrePods - AirPods liberated from Apple’s ecosystem
    Copyright (C) 2025 LibrePods contributors

    This program is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    any later version.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with this program.  If not, see <https://www.gnu.org/licenses/>.
*/


package me.kavishdevar.librepods.shizuku

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.core.app.NotificationCompat
import androidx.core.content.edit
import me.kavishdevar.librepods.R
import rikka.shizuku.Shizuku

/**
 * Shizuku stops on every reboot. Once the user has set it up, remind them to start it again
 * instead of letting takeover silently stop working.
 */
object ShizukuReminder {
    private const val CHANNEL_ID = "shizuku_reminder"
    private const val NOTIFICATION_ID = 4203
    private const val PREF_WAS_READY = "shizuku_was_ready"
    // Shizuku hands its binder to apps shortly after they start; don't nag before that.
    private const val FIRST_CHECK_DELAY_MS = 20_000L

    private var started = false

    fun start(context: Context) {
        if (started) return
        started = true
        val app = context.applicationContext
        val main = Handler(Looper.getMainLooper())
        Shizuku.addBinderReceivedListenerSticky({ update(app) }, main)
        Shizuku.addBinderDeadListener({ update(app) }, main)
        main.postDelayed({ update(app) }, FIRST_CHECK_DELAY_MS)
    }

    fun update(context: Context) {
        val prefs = context.getSharedPreferences("settings", Context.MODE_PRIVATE)
        val notifications = context.getSystemService(NotificationManager::class.java)
        if (ShizukuBluetooth.isAvailable()) {
            prefs.edit { putBoolean(PREF_WAS_READY, true) }
            notifications.cancel(NOTIFICATION_ID)
            return
        }
        if (!prefs.getBoolean(PREF_WAS_READY, false) || ShizukuBluetooth.isRunning()) {
            notifications.cancel(NOTIFICATION_ID)
            return
        }

        notifications.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                context.getString(R.string.shizuku_reminder_channel),
                NotificationManager.IMPORTANCE_DEFAULT
            )
        )
        val openShizuku = ShizukuSetup.shizukuLaunchIntent(context)?.let {
            PendingIntent.getActivity(context, NOTIFICATION_ID, it, PendingIntent.FLAG_IMMUTABLE)
        }
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.airpods)
            .setContentTitle(context.getString(R.string.shizuku_reminder_title))
            .setContentText(context.getString(R.string.shizuku_reminder_text))
            .setStyle(NotificationCompat.BigTextStyle().bigText(context.getString(R.string.shizuku_reminder_text)))
            .setContentIntent(openShizuku)
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .build()
        runCatching { notifications.notify(NOTIFICATION_ID, notification) }
    }
}
