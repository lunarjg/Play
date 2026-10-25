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
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.core.content.edit
import kotlinx.coroutines.delay
import me.kavishdevar.librepods.R
import me.kavishdevar.librepods.shizuku.ShizukuBluetooth
import me.kavishdevar.librepods.shizuku.ShizukuReminder
import me.kavishdevar.librepods.shizuku.ShizukuSetup
import rikka.shizuku.Shizuku

private val stepTexts = mapOf(
    ShizukuSetup.Step.INSTALL to (R.string.shizuku_step_install to R.string.shizuku_step_install_description),
    ShizukuSetup.Step.DEVELOPER_OPTIONS to (R.string.shizuku_step_developer to R.string.shizuku_step_developer_description),
    ShizukuSetup.Step.WIRELESS_DEBUGGING to (R.string.shizuku_step_wireless to R.string.shizuku_step_wireless_description),
    ShizukuSetup.Step.START to (R.string.shizuku_step_start to R.string.shizuku_step_start_description),
    ShizukuSetup.Step.PERMISSION to (R.string.shizuku_step_permission to R.string.shizuku_step_permission_description),
)

/** Shizuku setup guide, its status, and the settings that only work through it. */
@Composable
fun ShizukuSettings() {
    val context = LocalContext.current
    val sharedPreferences = remember { context.getSharedPreferences("settings", Context.MODE_PRIVATE) }
    var status by remember { mutableStateOf(ShizukuBluetooth.status()) }
    // Bumped to re-check the setup steps, which change in other apps (Settings, Shizuku).
    var refresh by remember { mutableIntStateOf(0) }
    var releaseWhenIdle by remember { mutableStateOf(sharedPreferences.getBoolean("release_when_idle", false)) }

    fun recheck() {
        status = ShizukuBluetooth.status()
        refresh++
    }

    DisposableEffect(Unit) {
        val listener = Shizuku.OnRequestPermissionResultListener { _, _ ->
            recheck()
            ShizukuReminder.update(context)
        }
        Shizuku.addRequestPermissionResultListener(listener)
        onDispose { Shizuku.removeRequestPermissionResultListener(listener) }
    }
    LaunchedEffect(Unit) {
        while (true) {
            recheck()
            delay(2_000)
        }
    }

    if (status == ShizukuBluetooth.Status.READY) {
        StyledList(
            title = stringResource(R.string.shizuku_title),
            description = stringResource(R.string.shizuku_description)
        ) {
            StyledListItem(
                name = "✓ " + stringResource(R.string.shizuku_ready),
                description = stringResource(R.string.shizuku_ready_description),
                onClick = {}
            )
            StyledToggle(
                label = stringResource(R.string.release_when_idle),
                description = stringResource(R.string.release_when_idle_description),
                checked = releaseWhenIdle,
                onCheckedChange = { enabled ->
                    releaseWhenIdle = enabled
                    sharedPreferences.edit { putBoolean("release_when_idle", enabled) }
                }
            )
        }
        return
    }

    StyledList(
        title = stringResource(R.string.shizuku_setup_title),
        description = stringResource(R.string.shizuku_description)
    ) {
        // The first step that is not done yet is the one to tap next.
        val steps = ShizukuSetup.Step.entries
        val done = remember(refresh) { steps.associateWith { ShizukuSetup.isDone(context, it) } }
        val next = steps.firstOrNull { done[it] != true }
        steps.forEachIndexed { index, step ->
            val (name, description) = stepTexts.getValue(step)
            val isDone = done[step] == true
            StyledListItem(
                name = (if (isDone) "✓ " else "${index + 1}. ") + stringResource(name),
                description = if (isDone) stringResource(R.string.shizuku_step_done) else stringResource(description),
                enabled = step == next,
                onClick = {
                    ShizukuSetup.open(context, step)
                    recheck()
                }
            )
        }
    }
}
