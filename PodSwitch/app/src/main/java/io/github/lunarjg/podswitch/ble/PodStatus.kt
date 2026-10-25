package io.github.lunarjg.podswitch.ble

/** What the AirPods report they are currently doing, as seen in their BLE advertisement. */
enum class PodUsage(val label: String) {
    DISCONNECTED("연결 안 됨"),
    IDLE("대기"),
    MUSIC("음악 재생 중"),
    CALL("통화 중"),
    RINGING("전화 수신 중"),
    HANGING_UP("통화 종료 중"),
    UNKNOWN("알 수 없음");

    /** True when another device is actively using the AirPods for audio. */
    val isBusy: Boolean
        get() = this == MUSIC || this == CALL || this == RINGING || this == HANGING_UP

    companion object {
        fun fromByte(value: Int): PodUsage = when (value) {
            0x00 -> DISCONNECTED
            0x04 -> IDLE
            0x05 -> MUSIC
            0x06 -> CALL
            0x07 -> RINGING
            0x09 -> HANGING_UP
            else -> UNKNOWN
        }
    }
}

/** One decoded Apple "proximity pairing" advertisement. */
data class PodStatus(
    val model: Int,
    val leftBattery: Int?,
    val rightBattery: Int?,
    val caseBattery: Int?,
    val leftCharging: Boolean,
    val rightCharging: Boolean,
    val caseCharging: Boolean,
    val leftInEar: Boolean,
    val rightInEar: Boolean,
    val lidOpen: Boolean,
    val usage: PodUsage,
    val rssi: Int,
    val seenAt: Long,
) {
    val anyInEar: Boolean get() = leftInEar || rightInEar

    val modelName: String get() = PodModels.name(model)

    fun summary(): String {
        fun pct(v: Int?, charging: Boolean) = (v?.let { "$it%" } ?: "?") + if (charging) "⚡" else ""
        val ear = when {
            leftInEar && rightInEar -> "양쪽 착용"
            leftInEar -> "왼쪽 착용"
            rightInEar -> "오른쪽 착용"
            else -> "미착용"
        }
        return "$modelName · L ${pct(leftBattery, leftCharging)} R ${pct(rightBattery, rightCharging)} " +
            "케이스 ${pct(caseBattery, caseCharging)} · 덮개 ${if (lidOpen) "열림" else "닫힘"} · $ear · " +
            "${usage.label} · ${rssi}dBm"
    }
}

object PodModels {
    private val names = mapOf(
        0x0220 to "AirPods (1세대)",
        0x0F20 to "AirPods (2세대)",
        0x1320 to "AirPods (3세대)",
        0x1920 to "AirPods 4",
        0x1B20 to "AirPods 4 (ANC)",
        0x0E20 to "AirPods Pro",
        0x1420 to "AirPods Pro 2",
        0x2420 to "AirPods Pro 2 (USB-C)",
        0x2720 to "AirPods Pro 3",
        0x0A20 to "AirPods Max",
        0x1F20 to "AirPods Max (USB-C)",
    )

    fun name(model: Int): String = names[model] ?: "Apple 오디오 기기 (0x%04X)".format(model)
}
