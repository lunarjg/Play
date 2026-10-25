package io.github.lunarjg.podswitch.ble

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ProximityParserTest {

    private fun message(status: Int, pods: Int, flagsAndCase: Int, lid: Int, usage: Int, model: Int = 0x2720): ByteArray {
        val payload = ByteArray(ProximityParser.PROXIMITY_PAIRING_LENGTH)
        payload[0] = 0x01
        payload[1] = (model shr 8).toByte()
        payload[2] = model.toByte()
        payload[3] = status.toByte()
        payload[4] = pods.toByte()
        payload[5] = flagsAndCase.toByte()
        payload[6] = lid.toByte()
        payload[7] = 0x00
        payload[8] = usage.toByte()
        return byteArrayOf(ProximityParser.TYPE_PROXIMITY_PAIRING.toByte(), payload.size.toByte()) + payload
    }

    @Test
    fun `decodes AirPods Pro 3 broadcast by the left pod`() {
        val status = ProximityParser.parse(message(status = 0x28, pods = 0x58, flagsAndCase = 0x46, lid = 0x00, usage = 0x05), -50, 1L)!!

        assertEquals(0x2720, status.model)
        assertEquals("AirPods Pro 3", status.modelName)
        assertEquals(80, status.leftBattery)
        assertEquals(50, status.rightBattery)
        assertEquals(60, status.caseBattery)
        assertTrue(status.caseCharging)
        assertFalse(status.leftCharging)
        assertTrue(status.leftInEar)
        assertFalse(status.rightInEar)
        assertTrue(status.lidOpen)
        assertEquals(PodUsage.MUSIC, status.usage)
        assertEquals(-50, status.rssi)
    }

    @Test
    fun `swaps sides when the right pod broadcasts`() {
        val status = ProximityParser.parse(message(status = 0x02, pods = 0x58, flagsAndCase = 0x1F, lid = 0x08, usage = 0x04), -60, 1L)!!

        assertEquals(50, status.leftBattery)
        assertEquals(80, status.rightBattery)
        assertNull(status.caseBattery)
        assertTrue(status.rightCharging)
        assertFalse(status.leftCharging)
        assertTrue(status.leftInEar)
        assertFalse(status.rightInEar)
        assertFalse(status.lidOpen)
        assertEquals(PodUsage.IDLE, status.usage)
    }

    @Test
    fun `finds the proximity message after other Apple messages`() {
        val data = byteArrayOf(0x10, 0x02, 0x11, 0x22) + message(status = 0x20, pods = 0xAA, flagsAndCase = 0x05, lid = 0, usage = 0)
        val status = ProximityParser.parse(data, -40, 1L)!!

        assertEquals(100, status.leftBattery)
        assertEquals(PodUsage.DISCONNECTED, status.usage)
    }

    @Test
    fun `ignores other and truncated messages`() {
        assertNull(ProximityParser.parse(byteArrayOf(0x10, 0x02, 0x11, 0x22), -40, 1L))
        assertNull(ProximityParser.parse(message(0x20, 0x55, 0x05, 0, 0).copyOf(10), -40, 1L))
        assertNull(ProximityParser.parse(ByteArray(0), -40, 1L))
    }
}
