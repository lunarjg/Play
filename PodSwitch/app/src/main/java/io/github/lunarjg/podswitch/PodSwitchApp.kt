package io.github.lunarjg.podswitch

import android.app.Application
import org.lsposed.hiddenapibypass.HiddenApiBypass

class PodSwitchApp : Application() {
    override fun onCreate() {
        super.onCreate()
        // Lets DirectConnector look up the hidden connect/disconnect methods; Android still
        // enforces the permission behind them.
        runCatching { HiddenApiBypass.addHiddenApiExemptions("Landroid/bluetooth/") }
    }
}
