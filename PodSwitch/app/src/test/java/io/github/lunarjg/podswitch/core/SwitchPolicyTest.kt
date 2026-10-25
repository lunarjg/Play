package io.github.lunarjg.podswitch.core

import io.github.lunarjg.podswitch.ble.PodStatus
import io.github.lunarjg.podswitch.ble.PodUsage
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SwitchPolicyTest {

    private var now = 1_000_000L
    private val policy = SwitchPolicy { now }
    private val config = SwitchPolicy.Config(releaseAfterMs = 5 * 60_000L, learnedModel = PRO3)

    private fun pods(
        lidOpen: Boolean = false,
        inEar: Boolean = false,
        usage: PodUsage = PodUsage.IDLE,
        rssi: Int = -50,
        model: Int = PRO3,
    ) = PodStatus(
        model = model, leftBattery = 80, rightBattery = 80, caseBattery = 50,
        leftCharging = false, rightCharging = false, caseCharging = false,
        leftInEar = inEar, rightInEar = inEar, lidOpen = lidOpen, usage = usage, rssi = rssi, seenAt = now,
    )

    private fun advance(ms: Long) {
        now += ms
    }

    @Test
    fun `opening the case next to the phone connects once`() {
        assertTrue(policy.onProximity(pods(lidOpen = true), config) is SwitchPolicy.Decision.Connect)
        advance(1_000)
        assertEquals(SwitchPolicy.Decision.None, policy.onProximity(pods(lidOpen = true), config))
    }

    @Test
    fun `opening the case far from the phone does nothing`() {
        assertEquals(SwitchPolicy.Decision.None, policy.onProximity(pods(lidOpen = true, rssi = -80), config))
    }

    @Test
    fun `other AirPods models are ignored once ours is known`() {
        assertEquals(SwitchPolicy.Decision.None, policy.onProximity(pods(lidOpen = true, model = 0x1420), config))
    }

    @Test
    fun `putting the AirPods in does not steal them from a device that is playing`() {
        policy.onProximity(pods(), config)
        advance(1_000)
        assertEquals(SwitchPolicy.Decision.None, policy.onProximity(pods(inEar = true, usage = PodUsage.MUSIC), config))

        val greedy = SwitchPolicy { now }
        greedy.onProximity(pods(), config)
        assertTrue(
            greedy.onProximity(pods(inEar = true, usage = PodUsage.MUSIC), config.copy(takeoverWhenBusy = true))
                is SwitchPolicy.Decision.Connect
        )
    }

    @Test
    fun `phone playback takes over worn AirPods and asks to resume`() {
        // Worn AirPods a few meters away; in-ear auto-connect is off so only playback can grab them.
        policy.onProximity(pods(inEar = true, usage = PodUsage.IDLE, rssi = -80), config.copy(connectOnInEar = false))
        val decision = policy.onPhonePlaybackStarted(config)
        assertTrue(decision is SwitchPolicy.Decision.Connect && decision.resumePlayback)
    }

    @Test
    fun `phone playback does nothing when the AirPods are not around`() {
        policy.onProximity(pods(inEar = true), config)
        advance(SwitchPolicy.RECENT_MS + 1)
        assertEquals(SwitchPolicy.Decision.None, policy.onPhonePlaybackStarted(config))
    }

    @Test
    fun `releases after idle and stays away until the AirPods are taken out`() {
        policy.onConnectionChanged(true)
        advance(4 * 60_000L)
        assertEquals(SwitchPolicy.Decision.None, policy.onTick(config, audioActive = false))
        advance(60_000L)
        assertTrue(policy.onTick(config, audioActive = false) is SwitchPolicy.Decision.Release)
        policy.onConnectionChanged(false)

        // Still worn after the release: do not grab them straight back.
        assertEquals(SwitchPolicy.Decision.None, policy.onProximity(pods(inEar = true), config))
        advance(SwitchPolicy.CONNECT_COOLDOWN_MS)
        assertEquals(SwitchPolicy.Decision.None, policy.onProximity(pods(inEar = false), config))
        advance(1_000)
        assertTrue(policy.onProximity(pods(inEar = true), config) is SwitchPolicy.Decision.Connect)
    }

    @Test
    fun `phone audio keeps the AirPods connected`() {
        policy.onConnectionChanged(true)
        repeat(10) {
            advance(60_000L)
            assertEquals(SwitchPolicy.Decision.None, policy.onTick(config, audioActive = true))
        }
        advance(60_000L)
        assertEquals(SwitchPolicy.Decision.None, policy.onTick(config, audioActive = false))
    }

    @Test
    fun `release can be switched off`() {
        policy.onConnectionChanged(true)
        advance(60 * 60_000L)
        assertEquals(SwitchPolicy.Decision.None, policy.onTick(config.copy(releaseAfterMs = 0), audioActive = false))
    }

    private companion object {
        const val PRO3 = 0x2720
    }
}
