package io.github.lunarjg.podswitch.core

import io.github.lunarjg.podswitch.ble.PodStatus

/**
 * Decides when the phone should grab the AirPods and when it should let go of them, so the
 * AirPods behave as if the phone took part in Apple's automatic switching.
 *
 * Pure logic with no Android dependencies; the service feeds it events and executes its decisions.
 */
class SwitchPolicy(private val clock: () -> Long) {

    data class Config(
        val connectOnLidOpen: Boolean = true,
        val connectOnInEar: Boolean = true,
        val takeoverOnPlayback: Boolean = true,
        val takeoverOnCall: Boolean = true,
        /** Also grab the AirPods while another device is playing or in a call on them. */
        val takeoverWhenBusy: Boolean = false,
        /** Disconnect after this long without phone audio so Apple devices can take over; 0 = never. */
        val releaseAfterMs: Long = 0,
        /** Model id learned from the user's own AirPods; null until learned. */
        val learnedModel: Int? = null,
    )

    sealed interface Decision {
        data object None : Decision
        data class Connect(val reason: String, val resumePlayback: Boolean) : Decision
        data class Release(val reason: String) : Decision
    }

    var connected: Boolean = false
        private set

    private var lastMatch: PodStatus? = null
    private var prevLidOpen: Boolean? = null
    private var prevInEar: Boolean? = null
    private var lastConnectAt = Long.MIN_VALUE / 2
    private var connectedSince = 0L
    private var lastAudioAt = 0L

    /** Set after we release the AirPods so they are not grabbed straight back while still worn. */
    var suppressed: Boolean = false
        private set

    fun matches(status: PodStatus, config: Config): Boolean {
        val model = config.learnedModel
        // Without a learned model, only trust AirPods that are right next to the phone.
        return if (model != null) status.model == model && status.rssi >= PRESENT_RSSI else status.rssi >= NEAR_RSSI
    }

    /** Most recent matching advertisement, if it is fresh enough to describe the AirPods now. */
    fun recentStatus(): PodStatus? = lastMatch?.takeIf { clock() - it.seenAt <= RECENT_MS }

    fun onProximity(status: PodStatus, config: Config): Decision {
        if (!matches(status, config)) return Decision.None

        val previous = lastMatch
        val stale = previous == null || status.seenAt - previous.seenAt > STALE_MS
        val wasLidOpen = if (stale) null else prevLidOpen
        val wasInEar = if (stale) null else prevInEar
        lastMatch = status
        prevLidOpen = status.lidOpen
        prevInEar = status.anyInEar

        // Taking the AirPods out of the ears or closing the case ends the "released" period.
        if ((wasInEar == true && !status.anyInEar) || (wasLidOpen == true && !status.lidOpen)) {
            suppressed = false
        }
        if (connected || suppressed) return Decision.None

        if (config.connectOnLidOpen && status.lidOpen && wasLidOpen != true && status.rssi >= NEAR_RSSI) {
            return tryConnect("케이스 열림", resumePlayback = false)
        }
        if (config.connectOnInEar && status.anyInEar && wasInEar != true &&
            (!status.usage.isBusy || config.takeoverWhenBusy)
        ) {
            return tryConnect("착용 감지", resumePlayback = false)
        }
        return Decision.None
    }

    fun onPhonePlaybackStarted(config: Config): Decision {
        lastAudioAt = clock()
        if (connected || !config.takeoverOnPlayback) return Decision.None
        return takeover(config, "휴대폰에서 재생 시작", resumePlayback = true)
    }

    fun onIncomingCall(config: Config): Decision {
        lastAudioAt = clock()
        if (connected || !config.takeoverOnCall) return Decision.None
        return takeover(config, "전화·통화 시작", resumePlayback = false)
    }

    fun onConnectionChanged(isConnected: Boolean) {
        if (isConnected && !connected) {
            connectedSince = clock()
            suppressed = false
        }
        connected = isConnected
    }

    /** Called periodically. [audioActive] covers both media playback and calls on the phone. */
    fun onTick(config: Config, audioActive: Boolean): Decision {
        val now = clock()
        if (audioActive) {
            lastAudioAt = now
            return Decision.None
        }
        if (!connected || config.releaseAfterMs <= 0) return Decision.None
        val idleSince = maxOf(lastAudioAt, connectedSince)
        if (now - idleSince < config.releaseAfterMs) return Decision.None

        suppressed = true
        // Restart the idle timer so a failed release is retried only after another full period.
        connectedSince = now
        return Decision.Release("${config.releaseAfterMs / 60_000}분 동안 휴대폰 오디오 없음")
    }

    fun onManualConnect() {
        suppressed = false
        lastConnectAt = clock()
    }

    fun onManualRelease() {
        suppressed = true
    }

    private fun takeover(config: Config, reason: String, resumePlayback: Boolean): Decision {
        val status = recentStatus() ?: return Decision.None
        if (!status.anyInEar) return Decision.None
        if (status.usage.isBusy && !config.takeoverWhenBusy) return Decision.None
        suppressed = false
        return tryConnect(reason, resumePlayback)
    }

    private fun tryConnect(reason: String, resumePlayback: Boolean): Decision {
        val now = clock()
        if (now - lastConnectAt < CONNECT_COOLDOWN_MS) return Decision.None
        lastConnectAt = now
        return Decision.Connect(reason, resumePlayback)
    }

    companion object {
        /** Signal strength of AirPods held next to the phone. */
        const val NEAR_RSSI = -65
        /** Weakest signal still treated as "the AirPods are around". */
        const val PRESENT_RSSI = -85
        const val STALE_MS = 2 * 60_000L
        const val RECENT_MS = 60_000L
        const val CONNECT_COOLDOWN_MS = 20_000L
    }
}
