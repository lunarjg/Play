package io.github.lunarjg.podswitch.core

import io.github.lunarjg.podswitch.ble.PodStatus

/** Live state published by the service and read by the UI (same process). */
object PodState {
    @Volatile var serviceRunning = false
    @Volatile var scanning = false
    @Volatile var connected = false
    @Volatile var lastStatus: PodStatus? = null
    @Volatile var lastBackend: String? = null
}
