package io.github.lunarjg.reminderview

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WebPolicyTest {

    private val webViewAgent = "Mozilla/5.0 (Linux; Android 15; SM-S928N Build/AP3A.240905.015; wv) " +
        "AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/141.0.7390.122 Mobile Safari/537.36"

    @Test
    fun `keeps iCloud and Apple sign-in pages in the app`() {
        assertTrue(WebPolicy.isAllowedHost("www.icloud.com"))
        assertTrue(WebPolicy.isAllowedHost("idmsa.apple.com"))
        assertTrue(WebPolicy.isAllowedHost("ICLOUD.COM"))
        assertTrue(WebPolicy.isAllowedHost("p123-ckdatabasews.icloud.com."))
    }

    @Test
    fun `sends other sites to the browser`() {
        assertFalse(WebPolicy.isAllowedHost("example.com"))
        assertFalse(WebPolicy.isAllowedHost("notapple.com"))
        assertFalse(WebPolicy.isAllowedHost("icloud.com.evil.example"))
        assertFalse(WebPolicy.isAllowedHost(null))
    }

    @Test
    fun `mobile agent drops the WebView markers`() {
        assertEquals(
            "Mozilla/5.0 (Linux; Android 15; SM-S928N Build/AP3A.240905.015) " +
                "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.7390.122 Mobile Safari/537.36",
            WebPolicy.mobileUserAgent(webViewAgent),
        )
    }

    @Test
    fun `desktop agent keeps the Chrome version`() {
        val agent = WebPolicy.desktopUserAgent(webViewAgent)
        assertTrue(agent.contains("Macintosh"))
        assertTrue(agent.contains("Chrome/141.0.7390.122"))
        assertFalse(agent.contains("Mobile"))
    }
}
