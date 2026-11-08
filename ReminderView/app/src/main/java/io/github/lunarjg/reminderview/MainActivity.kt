package io.github.lunarjg.reminderview

import android.annotation.SuppressLint
import android.app.Activity
import android.app.AlertDialog
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.os.Bundle
import android.view.Menu
import android.view.MenuItem
import android.view.View
import android.webkit.CookieManager
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.ProgressBar
import android.widget.Toast
import org.json.JSONObject
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature

/** Shows iCloud.com's Reminders page in a WebView that keeps the Apple sign-in between launches. */
class MainActivity : Activity() {

    private lateinit var webView: WebView
    private lateinit var progress: ProgressBar
    private lateinit var defaultUserAgent: String

    private val prefs by lazy { getSharedPreferences("reminderview", Context.MODE_PRIVATE) }

    private var desktopMode: Boolean
        get() = prefs.getBoolean("desktop_mode", false)
        set(value) = prefs.edit().putBoolean("desktop_mode", value).apply()

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)
        webView = findViewById(R.id.web)
        progress = findViewById(R.id.progress)

        with(webView.settings) {
            javaScriptEnabled = true
            domStorageEnabled = true
            useWideViewPort = true
            loadWithOverviewMode = true
            builtInZoomControls = true
            displayZoomControls = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            defaultUserAgent = userAgentString
        }
        applyUserAgent()

        // Apple's sign-in form lives in a frame on another Apple domain, so it needs third-party
        // cookies; cookies are what keep the user signed in between launches.
        CookieManager.getInstance().apply {
            setAcceptCookie(true)
            setAcceptThirdPartyCookies(webView, true)
        }

        webView.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                val uri = request.url
                if (uri.scheme == "https" && WebPolicy.isAllowedHost(uri.host)) return false
                openExternally(uri)
                return true
            }

            override fun onPageStarted(view: WebView, url: String?, favicon: Bitmap?) {
                progress.visibility = View.VISIBLE
            }

            override fun onPageFinished(view: WebView, url: String?) {
                progress.visibility = View.GONE
                CookieManager.getInstance().flush()
            }
        }
        webView.webChromeClient = object : WebChromeClient() {
            override fun onProgressChanged(view: WebView, newProgress: Int) {
                progress.progress = newProgress
            }
        }

        installWidgetCapture()

        if (savedInstanceState == null || webView.restoreState(savedInstanceState) == null) {
            webView.loadUrl(WebPolicy.START_URL)
        }
    }

    /**
     * Runs capture.js in iCloud.com pages, which reports the user's Reminders lists (and the
     * CloudKit endpoint used to tick them) back through ReminderViewBridge for the home-screen
     * widget. Only iCloud origins can post to the bridge.
     */
    private fun installWidgetCapture() {
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT) ||
            !WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)
        ) {
            return
        }
        val origins = setOf("https://icloud.com", "https://*.icloud.com")
        WebViewCompat.addWebMessageListener(webView, "ReminderViewBridge", origins) { _, message, _, _, _ ->
            val data = message.data ?: return@addWebMessageListener
            val json = runCatching { JSONObject(data) }.getOrNull()
            if (json?.optString("type") == "endpoint") {
                ReminderStore.saveEndpoint(this, json.optString("url"))
            } else if (ReminderStore.saveFromPage(this, data)) {
                RemindersWidget.updateAll(this)
            }
        }
        val script = assets.open("capture.js").bufferedReader().use { it.readText() }
        WebViewCompat.addDocumentStartJavaScript(webView, script, origins)
    }

    private fun showWidgetData() {
        val snapshot = ReminderStore.load(this)
        val text = if (snapshot == null) {
            getString(R.string.widget_data_none)
        } else {
            val source = getString(if (snapshot.source == "cloudkit") R.string.widget_source_cloudkit else R.string.widget_source_screen)
            val lines = snapshot.lists.joinToString("\n") { list ->
                "• ${list.name}" + (list.count?.let { " ($it)" } ?: "") +
                    list.items.joinToString("") { "\n    - ${it.title}" }
            }
            val ready = ReminderStore.endpoint(this) != null && snapshot.zone != null &&
                snapshot.lists.any { list -> list.items.any { it.id != null } }
            getString(R.string.widget_ready_to_tick, getString(if (ready) R.string.widget_ready_yes else R.string.widget_ready_no)) +
                "\n" + getString(
                R.string.widget_data_summary,
                android.text.format.DateUtils.formatDateTime(
                    this, snapshot.updatedAt,
                    android.text.format.DateUtils.FORMAT_SHOW_DATE or android.text.format.DateUtils.FORMAT_SHOW_TIME,
                ),
                source,
                lines,
            )
        }
        AlertDialog.Builder(this)
            .setTitle(R.string.action_widget_data)
            .setMessage(text)
            .setPositiveButton(android.R.string.ok, null)
            .show()
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        webView.saveState(outState)
    }

    override fun onPause() {
        super.onPause()
        CookieManager.getInstance().flush()
    }

    override fun onDestroy() {
        webView.destroy()
        super.onDestroy()
    }

    @Deprecated("Still delivered on Android 12+ while the app does not opt in to predictive back")
    override fun onBackPressed() {
        if (webView.canGoBack()) webView.goBack() else super.onBackPressed()
    }

    override fun onCreateOptionsMenu(menu: Menu): Boolean {
        menuInflater.inflate(R.menu.main, menu)
        return true
    }

    override fun onPrepareOptionsMenu(menu: Menu): Boolean {
        menu.findItem(R.id.action_desktop).isChecked = desktopMode
        return super.onPrepareOptionsMenu(menu)
    }

    override fun onOptionsItemSelected(item: MenuItem): Boolean = when (item.itemId) {
        R.id.action_refresh -> {
            webView.reload()
            true
        }
        R.id.action_home -> {
            webView.loadUrl(WebPolicy.START_URL)
            true
        }
        R.id.action_desktop -> {
            desktopMode = !desktopMode
            item.isChecked = desktopMode
            applyUserAgent()
            webView.loadUrl(WebPolicy.START_URL)
            true
        }
        R.id.action_widget_data -> {
            showWidgetData()
            true
        }
        R.id.action_browser -> {
            openExternally(Uri.parse(webView.url ?: WebPolicy.START_URL))
            true
        }
        else -> super.onOptionsItemSelected(item)
    }

    private fun applyUserAgent() {
        webView.settings.userAgentString =
            if (desktopMode) WebPolicy.desktopUserAgent(defaultUserAgent) else WebPolicy.mobileUserAgent(defaultUserAgent)
    }

    private fun openExternally(uri: Uri) {
        try {
            startActivity(Intent(Intent.ACTION_VIEW, uri))
        } catch (_: Exception) {
            Toast.makeText(this, R.string.cannot_open, Toast.LENGTH_SHORT).show()
        }
    }
}
