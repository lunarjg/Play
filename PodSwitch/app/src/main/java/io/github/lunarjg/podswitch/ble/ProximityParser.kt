package io.github.lunarjg.podswitch.ble

/**
 * Decodes the unencrypted part of the Apple "proximity pairing" message that AirPods broadcast
 * over BLE (manufacturer data, company id 0x004C, message type 0x07).
 *
 * Payload layout after the type and length bytes:
 *   [0] prefix, [1..2] model, [3] status, [4] pod batteries, [5] charging flags + case battery,
 *   [6] lid, [7] color, [8] usage state, [9..] encrypted.
 */
object ProximityParser {
    const val APPLE_COMPANY_ID = 0x004C
    const val TYPE_PROXIMITY_PAIRING = 0x07
    const val PROXIMITY_PAIRING_LENGTH = 0x19

    private const val MIN_PAYLOAD_LENGTH = 9

    /** [manufacturerData] is what ScanRecord.getManufacturerSpecificData(0x004C) returns. */
    fun parse(manufacturerData: ByteArray, rssi: Int, seenAt: Long): PodStatus? {
        // Apple packs several type-length-value messages into one advertisement.
        var i = 0
        while (i + 1 < manufacturerData.size) {
            val type = manufacturerData[i].toInt() and 0xFF
            val length = manufacturerData[i + 1].toInt() and 0xFF
            val start = i + 2
            if (start + length > manufacturerData.size) return null
            if (type == TYPE_PROXIMITY_PAIRING && length >= MIN_PAYLOAD_LENGTH) {
                return decode(manufacturerData, start, rssi, seenAt)
            }
            i = start + length
        }
        return null
    }

    private fun decode(data: ByteArray, start: Int, rssi: Int, seenAt: Long): PodStatus {
        fun byteAt(offset: Int) = data[start + offset].toInt() and 0xFF

        val model = (byteAt(1) shl 8) or byteAt(2)
        val status = byteAt(3)
        val pods = byteAt(4)
        val flagsAndCase = byteAt(5)
        val lid = byteAt(6)
        val usage = PodUsage.fromByte(byteAt(8))

        // The advertising pod reports its own side first; "flipped" means the right pod is broadcasting.
        val primaryLeft = (status and 0x20) != 0
        val thisPodInCase = (status and 0x40) != 0
        val flipped = !primaryLeft
        val earSwap = primaryLeft xor thisPodInCase

        val leftInEar = if (earSwap) (status and 0x08) != 0 else (status and 0x02) != 0
        val rightInEar = if (earSwap) (status and 0x02) != 0 else (status and 0x08) != 0

        val leftNibble = if (flipped) (pods shr 4) and 0x0F else pods and 0x0F
        val rightNibble = if (flipped) pods and 0x0F else (pods shr 4) and 0x0F

        val flags = (flagsAndCase shr 4) and 0x0F
        val leftCharging = if (flipped) (flags and 0x02) != 0 else (flags and 0x01) != 0
        val rightCharging = if (flipped) (flags and 0x01) != 0 else (flags and 0x02) != 0
        val caseCharging = (flags and 0x04) != 0

        return PodStatus(
            model = model,
            leftBattery = battery(leftNibble),
            rightBattery = battery(rightNibble),
            caseBattery = battery(flagsAndCase and 0x0F),
            leftCharging = leftCharging,
            rightCharging = rightCharging,
            caseCharging = caseCharging,
            leftInEar = leftInEar,
            rightInEar = rightInEar,
            lidOpen = ((lid shr 3) and 0x01) == 0,
            usage = usage,
            rssi = rssi,
            seenAt = seenAt,
        )
    }

    /** Batteries are reported in steps of 10%; 0xF means "unknown" (e.g. the pod is out of range). */
    private fun battery(nibble: Int): Int? = when {
        nibble <= 10 -> nibble * 10
        nibble == 0x0F -> null
        else -> 100
    }
}
