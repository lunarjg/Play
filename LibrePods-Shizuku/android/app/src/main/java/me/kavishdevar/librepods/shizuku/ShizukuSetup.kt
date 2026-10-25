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

import android.content.Context
import android.content.Intent
import android.provider.Settings
import androidx.core.net.toUri

/** The steps a user goes through once to get Shizuku running, with a way to check and open each. */
object ShizukuSetup {
    enum class Step { INSTALL, DEVELOPER_OPTIONS, WIRELESS_DEBUGGING, START, PERMISSION }

    // Hidden Settings.Global.ADB_WIFI_ENABLED; global settings are readable by any app.
    private const val ADB_WIFI_ENABLED = "adb_wifi_enabled"

    fun isInstalled(context: Context): Boolean =
        context.packageManager.getLaunchIntentForPackage(ShizukuBluetooth.SHIZUKU_PACKAGE) != null

    fun isDone(context: Context, step: Step): Boolean {
        // Once Shizuku runs, the earlier steps no longer matter (it keeps running without them).
        if (step != Step.PERMISSION && ShizukuBluetooth.isRunning()) return true
        val resolver = context.contentResolver
        return when (step) {
            Step.INSTALL -> isInstalled(context)
            Step.DEVELOPER_OPTIONS -> Settings.Global.getInt(resolver, Settings.Global.DEVELOPMENT_SETTINGS_ENABLED, 0) == 1
            Step.WIRELESS_DEBUGGING -> Settings.Global.getInt(resolver, ADB_WIFI_ENABLED, 0) == 1
            Step.START -> false
            Step.PERMISSION -> ShizukuBluetooth.isAvailable()
        }
    }

    fun open(context: Context, step: Step) {
        val intent = when (step) {
            Step.INSTALL -> Intent(
                Intent.ACTION_VIEW,
                "https://play.google.com/store/apps/details?id=${ShizukuBluetooth.SHIZUKU_PACKAGE}".toUri()
            )
            Step.DEVELOPER_OPTIONS -> Intent(Settings.ACTION_DEVICE_INFO_SETTINGS)
            Step.WIRELESS_DEBUGGING -> Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS)
            Step.START -> shizukuLaunchIntent(context) ?: return open(context, Step.INSTALL)
            Step.PERMISSION -> {
                ShizukuBluetooth.requestPermission()
                return
            }
        }
        runCatching { context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    }

    fun shizukuLaunchIntent(context: Context): Intent? =
        context.packageManager.getLaunchIntentForPackage(ShizukuBluetooth.SHIZUKU_PACKAGE)
}
