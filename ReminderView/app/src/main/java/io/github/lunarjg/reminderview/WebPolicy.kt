package io.github.lunarjg.reminderview

/** Which pages stay inside the app, and how the app presents itself to iCloud.com. */
object WebPolicy {
    const val START_URL = "https://www.icloud.com/reminders/"

    // iCloud.com and the Apple services its sign-in and Reminders pages load from.
    private val allowedDomains = listOf(
        "icloud.com",
        "apple.com",
        "icloud-content.com",
        "apple-cloudkit.com",
        "cdn-apple.com",
        "mzstatic.com",
    )

    /** True for pages that belong to iCloud or Apple sign-in; everything else opens in the browser. */
    fun isAllowedHost(host: String?): Boolean {
        val h = host?.lowercase()?.trimEnd('.') ?: return false
        return allowedDomains.any { h == it || h.endsWith(".$it") }
    }

    /**
     * The WebView's default user agent marks it as an embedded browser ("; wv", "Version/4.0"),
     * which sites may treat as unsupported. Present it as the Chrome it is built on.
     */
    fun mobileUserAgent(default: String): String =
        default.replace("; wv)", ")").replace(Regex(" Version/\\d+(\\.\\d+)*"), "")

    /** Desktop Chrome user agent with the same Chrome version, for iCloud.com's full layout. */
    fun desktopUserAgent(default: String): String {
        val chrome = Regex("Chrome/[\\d.]+").find(default)?.value ?: "Chrome/130.0.0.0"
        return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 " +
            "(KHTML, like Gecko) $chrome Safari/537.36"
    }
}
