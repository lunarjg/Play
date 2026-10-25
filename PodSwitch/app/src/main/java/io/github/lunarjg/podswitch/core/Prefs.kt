package io.github.lunarjg.podswitch.core

import android.content.Context
import android.content.SharedPreferences

class Prefs(context: Context) {
    private val sp: SharedPreferences = context.getSharedPreferences("podswitch", Context.MODE_PRIVATE)

    var serviceEnabled: Boolean
        get() = sp.getBoolean("service_enabled", false)
        set(v) = sp.edit().putBoolean("service_enabled", v).apply()

    var deviceAddress: String?
        get() = sp.getString("device_address", null)
        set(v) = sp.edit().putString("device_address", v).apply()

    var deviceName: String?
        get() = sp.getString("device_name", null)
        set(v) = sp.edit().putString("device_name", v).apply()

    var learnedModel: Int?
        get() = sp.getInt("learned_model", -1).takeIf { it >= 0 }
        set(v) = sp.edit().putInt("learned_model", v ?: -1).apply()

    var connectOnLidOpen: Boolean
        get() = sp.getBoolean("connect_on_lid_open", true)
        set(v) = sp.edit().putBoolean("connect_on_lid_open", v).apply()

    var connectOnInEar: Boolean
        get() = sp.getBoolean("connect_on_in_ear", true)
        set(v) = sp.edit().putBoolean("connect_on_in_ear", v).apply()

    var takeoverOnPlayback: Boolean
        get() = sp.getBoolean("takeover_on_playback", true)
        set(v) = sp.edit().putBoolean("takeover_on_playback", v).apply()

    var takeoverOnCall: Boolean
        get() = sp.getBoolean("takeover_on_call", true)
        set(v) = sp.edit().putBoolean("takeover_on_call", v).apply()

    var takeoverWhenBusy: Boolean
        get() = sp.getBoolean("takeover_when_busy", false)
        set(v) = sp.edit().putBoolean("takeover_when_busy", v).apply()

    var pauseWhileSwitching: Boolean
        get() = sp.getBoolean("pause_while_switching", true)
        set(v) = sp.edit().putBoolean("pause_while_switching", v).apply()

    var releaseAfterMinutes: Int
        get() = sp.getInt("release_after_minutes", 5)
        set(v) = sp.edit().putInt("release_after_minutes", v).apply()

    fun policyConfig() = SwitchPolicy.Config(
        connectOnLidOpen = connectOnLidOpen,
        connectOnInEar = connectOnInEar,
        takeoverOnPlayback = takeoverOnPlayback,
        takeoverOnCall = takeoverOnCall,
        takeoverWhenBusy = takeoverWhenBusy,
        releaseAfterMs = releaseAfterMinutes * 60_000L,
        learnedModel = learnedModel,
    )
}
