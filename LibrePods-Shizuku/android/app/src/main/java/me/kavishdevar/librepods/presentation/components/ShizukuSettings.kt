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


package me.kavishdevar.librepods.presentation.components

import android.content.Context
import android.content.Intent
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.core.content.edit
import androidx.core.net.toUri
import kotlinx.coroutines.delay
import me.kavishdevar.librepods.R
import me.kavishdevar.librepods.shizuku.ShizukuBluetooth
import rikka.shizuku.Shizuku

/** Shizuku status and the settings that only work through it. */
@Composable
fun ShizukuSettings() {
    val context = LocalContext.current
    val sharedPreferences = remember { context.getSharedPreferences("settings", Context.MODE_PRIVATE) }
    var status by remember { mutableStateOf(ShizukuBluetooth.status()) }
    var releaseWhenIdle by remember { mutableStateOf(sharedPreferences.getBoolean("release_when_idle", false)) }

    DisposableEffect(Unit) {
        val listener = Shizuku.OnRequestPermissionResultListener { _, _ -> status = ShizukuBluetooth.status() }
        Shizuku.addRequestPermissionResultListener(listener)
        onDispose { Shizuku.removeRequestPermissionResultListener(listener) }
    }
    LaunchedEffect(Unit) {
        // Shizuku can be started or stopped from its own app while this screen is open.
        while (true) {
            status = ShizukuBluetooth.status()
            delay(2_000)
        }
    }

    val (name, description) = when (status) {
        ShizukuBluetooth.Status.NOT_RUNNING -> R.string.shizuku_not_running to R.string.shizuku_not_running_description
        ShizukuBluetooth.Status.NO_PERMISSION -> R.string.shizuku_no_permission to R.string.shizuku_no_permission_description
        ShizukuBluetooth.Status.READY -> R.string.shizuku_ready to R.string.shizuku_ready_description
    }

    StyledList(
        title = stringResource(R.string.shizuku_title),
        description = stringResource(R.string.shizuku_description)
    ) {
        StyledListItem(
            name = stringResource(name),
            description = stringResource(description),
            onClick = {
                when (status) {
                    ShizukuBluetooth.Status.NOT_RUNNING -> {
                        val intent = context.packageManager.getLaunchIntentForPackage(ShizukuBluetooth.SHIZUKU_PACKAGE)
                            ?: Intent(
                                Intent.ACTION_VIEW,
                                "https://play.google.com/store/apps/details?id=${ShizukuBluetooth.SHIZUKU_PACKAGE}".toUri()
                            )
                        context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    }
                    ShizukuBluetooth.Status.NO_PERMISSION -> ShizukuBluetooth.requestPermission()
                    ShizukuBluetooth.Status.READY -> Unit
                }
            }
        )
        StyledToggle(
            label = stringResource(R.string.release_when_idle),
            description = stringResource(R.string.release_when_idle_description),
            checked = releaseWhenIdle,
            enabled = status == ShizukuBluetooth.Status.READY,
            onCheckedChange = { enabled ->
                releaseWhenIdle = enabled
                sharedPreferences.edit { putBoolean("release_when_idle", enabled) }
            }
        )
    }
}
