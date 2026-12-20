package io.github.lunarjg.noteviewer;

import android.Manifest;
import android.accounts.Account;
import android.accounts.AccountManager;
import android.app.PendingIntent;
import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.ComponentName;
import android.content.ClipboardManager;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.pm.Signature;
import android.database.Cursor;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.provider.MediaStore;
import android.provider.OpenableColumns;
import android.util.Base64;
import android.view.View;
import android.view.ViewGroup;
import android.webkit.JavascriptInterface;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;

import androidx.activity.ComponentActivity;
import androidx.activity.EdgeToEdge;
import androidx.activity.OnBackPressedCallback;
import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.IntentSenderRequest;
import androidx.activity.result.contract.ActivityResultContracts;
import androidx.core.content.FileProvider;
import androidx.lifecycle.Lifecycle;
import android.os.SystemClock;
import android.view.MotionEvent;
import android.view.KeyEvent;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;

import com.google.android.gms.auth.GoogleAuthUtil;
import com.google.android.gms.auth.api.identity.AuthorizationRequest;
import com.google.android.gms.auth.api.identity.AuthorizationResult;
import com.google.android.gms.auth.api.identity.Identity;
import com.google.android.gms.common.api.ApiException;
import com.google.android.gms.common.api.Scope;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Hosts the bundled web app (assets = /goodnotes-viewer) in a WebView and provides the few
 * things a web page can't do inside an app: Google sign-in, saving files, clipboard, system bars.
 */
public class MainActivity extends ComponentActivity {
    private static final String HOST = "appassets.androidplatform.net";
    private static final String ORIGIN = "https://" + HOST;
    private static final String START_URL = ORIGIN + "/assets/index.html";
    /** Word documents (and Hangul ones, see the manifest): offered to open and accepted from other apps; the page turns them into PDFs. */
    static final String DOCX_TYPE = "application/vnd.openxmlformats-officedocument.wordprocessingml.document";
    private static final Scope DRIVE_READONLY = new Scope("https://www.googleapis.com/auth/drive.readonly");
    /** Our own scripts only; network only to Google Drive, of GitHub its API (files come through /gh) and Microsoft Graph for OneDrive (files come through /od). Stricter than the meta tag in index.html, which the web version also uses. */
    private static final String CSP = "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob: https://*.googleusercontent.com; font-src 'self' data: blob:; connect-src 'self' blob: data: https://www.googleapis.com https://oauth2.googleapis.com https://*.googleusercontent.com https://api.github.com https://graph.microsoft.com; worker-src 'self' blob:; frame-src 'self'; object-src 'none'; base-uri 'none'; form-action 'none'";

    private WebView web;
    /** Its process is gone (see onRenderProcessGone): the activity is being made again. */
    private boolean webGone;
    private FrameLayout root;
    private String pendingAuthCallback;
    /** The account the pending consent screen is for ("" = whichever Play services picks). */
    private String pendingAuthAccount = "";
    /** Waiting for the account chooser of Bridge.addAccount. */
    private String pendingAccountCallback;
    private ValueCallback<Uri[]> fileCallback;
    private final List<Uri> sharedUris = new ArrayList<>();
    // Same index as sharedUris: true for a file opened with "Open with" (read first, added only
    // when asked), false for one shared to the app (added). Guarded by sharedUris.
    private final List<Boolean> sharedViews = new ArrayList<>();
    private int insetTopCss;
    private int insetBottomCss;
    private ConnectivityManager.NetworkCallback netCallback;
    /** Files being written to Downloads in pieces (see Bridge.beginFile). */
    private final Map<String, PendingFile> pendingFiles = new ConcurrentHashMap<>();
    /** Handwriting search (Bridge.ocr). */
    private final Handwriting handwriting = new Handwriting();
    /** Note Viewer Pro (Google Play purchase); made in onCreate before the page loads. */
    private volatile Billing billing;
    /** When the user last lifted a finger on the screen (Bridge.redeemPro only answers a real tap). */
    private volatile long lastTapAt = -1;
    /** When Google Play's redeem screen was last opened (Bridge.redeemPro: at most once in 2 s). */
    private long redeemAt = -100_000;

    @Override
    public boolean dispatchTouchEvent(MotionEvent ev) {
        if (ev.getActionMasked() == MotionEvent.ACTION_UP) lastTapAt = SystemClock.uptimeMillis();
        return super.dispatchTouchEvent(ev);
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent ev) {
        // (a keyboard's Enter or a remote's centre key presses buttons too)
        // (a keyboard's Enter or a remote's centre key presses buttons too; Enter may press on
        // its way down, so both count, but not a held key repeating)
        int k = ev.getKeyCode();
        if (ev.getRepeatCount() == 0 && (k == KeyEvent.KEYCODE_ENTER || k == KeyEvent.KEYCODE_DPAD_CENTER
                || k == KeyEvent.KEYCODE_NUMPAD_ENTER || k == KeyEvent.KEYCODE_SPACE)) {
            lastTapAt = SystemClock.uptimeMillis();
        }
        return super.dispatchKeyEvent(ev);
    }

    /** A share sheet made while the app was in the background, opened in onResume (Bridge.endShare). */
    private Intent pendingChooser;
    /** A note to open, from a tap on the home screen widget: {"id","page"} (Bridge.takeOpenNote). */
    private volatile String pendingOpen;

    private static final class PendingFile {
        final Uri uri;
        final OutputStream out;
        /** Set for a file being written for sharing (Bridge.beginShare): it lives in cache/share. */
        final File share;
        final String mime;

        PendingFile(Uri uri, OutputStream out) {
            this(uri, out, null, null);
        }

        PendingFile(Uri uri, OutputStream out, File share, String mime) {
            this.uri = uri;
            this.out = out;
            this.share = share;
            this.mime = mime;
        }
    }
    /** True while the app is on screen: the page syncs by itself, so SyncWorker stays quiet. */
    static volatile boolean onScreen;

    private final ActivityResultLauncher<IntentSenderRequest> authLauncher =
            registerForActivityResult(new ActivityResultContracts.StartIntentSenderForResult(), res -> {
                String cb = pendingAuthCallback;
                String account = pendingAuthAccount;
                pendingAuthCallback = null;
                pendingAuthAccount = "";
                if (cb == null) return;
                // Results after the consent screen start with "consent_": the page doesn't retry
                // those (it would open the screen again), and shows why it didn't work.
                if (res.getResultCode() != RESULT_OK || res.getData() == null) {
                    // Closed without finishing. Google may still say why (this app not recognised:
                    // package name / SHA-1, …): that is passed on instead of a silent "canceled".
                    String why = "consent_closed";
                    if (res.getData() != null) {
                        // (read only for the reason: a closed screen never connects anything,
                        // whatever else the result holds)
                        try {
                            Identity.getAuthorizationClient(this).getAuthorizationResultFromIntent(res.getData());
                        } catch (ApiException e) {
                            why = "consent_" + errorName(e);
                        } catch (Exception e) {
                            // nothing more to tell
                        }
                    }
                    sendAuth(cb, null, why, false);
                    return;
                }
                try {
                    AuthorizationResult r = Identity.getAuthorizationClient(this)
                            .getAuthorizationResultFromIntent(res.getData());
                    if (r.getAccessToken() == null) sendAuth(cb, null, "consent_no_token", false);
                    else deliverAuth(cb, r, account);
                } catch (ApiException e) {
                    sendAuth(cb, null, "consent_" + errorName(e), false);
                } catch (Exception e) {
                    sendAuth(cb, null, "consent_error", false); // (a result that can't be read)
                }
            });

    /** "Add another Google account": the system account chooser, then Drive consent for it. */
    private final ActivityResultLauncher<Intent> accountLauncher =
            registerForActivityResult(new ActivityResultContracts.StartActivityForResult(), res -> {
                String cb = pendingAccountCallback;
                pendingAccountCallback = null;
                if (cb == null) return;
                Intent data = res.getData();
                String name = data != null ? data.getStringExtra(AccountManager.KEY_ACCOUNT_NAME) : null;
                if (res.getResultCode() != RESULT_OK || name == null || name.isEmpty()) {
                    sendAuth(cb, null, "canceled", false);
                    return;
                }
                authorize(true, cb, name);
            });

    private final ActivityResultLauncher<String> notifPermLauncher =
            registerForActivityResult(new ActivityResultContracts.RequestPermission(), granted -> {
                if (web != null) {
                    web.evaluateJavascript("window.__gnvNotifPerm && window.__gnvNotifPerm(" + granted + ")", null);
                }
            });

    private final ActivityResultLauncher<Intent> fileLauncher =
            registerForActivityResult(new ActivityResultContracts.StartActivityForResult(), res -> {
                if (fileCallback == null) return;
                Uri[] result = null;
                Intent data = res.getData();
                if (res.getResultCode() == RESULT_OK && data != null) {
                    // Only content:// files of another app (as for shared files): the WebView doesn't
                    // check what a picker returns, and this app's own files must not come back in.
                    java.util.List<Uri> ok = new java.util.ArrayList<>();
                    ClipData clip = data.getClipData();
                    if (clip != null && clip.getItemCount() > 0) {
                        for (int i = 0; i < clip.getItemCount(); i++) {
                            Uri u = clip.getItemAt(i).getUri();
                            if (isSafeSharedUri(u)) ok.add(u);
                        }
                    } else if (isSafeSharedUri(data.getData())) {
                        ok.add(data.getData());
                    }
                    if (!ok.isEmpty()) result = ok.toArray(new Uri[0]);
                }
                fileCallback.onReceiveValue(result);
                fileCallback = null;
            });

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        EdgeToEdge.enable(this);
        super.onCreate(savedInstanceState);
        new Thread(this::cleanOldShares, "share-clean").start(); // (files shared over a day ago)

        root = new FrameLayout(this);
        web = new WebView(this);
        root.addView(web, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        setContentView(root);

        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setAllowFileAccess(false);
        s.setAllowContentAccess(false); // shared PDFs are read natively and served as /shared/i
        s.setSupportZoom(false);
        s.setBuiltInZoomControls(false);
        // Follow the phone's text size for people who need it bigger, up to what the layout fits.
        s.setTextZoom(Math.round(Math.max(1f, Math.min(1.3f, getResources().getConfiguration().fontScale)) * 100));
        s.setSupportMultipleWindows(false);
        web.setOverScrollMode(View.OVER_SCROLL_NEVER);
        billing = new Billing(this, getString(R.string.play_license_key), this::proChanged);
        web.addJavascriptInterface(new Bridge(), "GNVNative");
        OneDrive.listener = odListener;
        Cloud.listener = cloudListener;

        web.setWebViewClient(new WebViewClient() {
            @Override
            public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest req) {
                Uri u = req.getUrl();
                if (!HOST.equals(u.getHost())) {
                    // Anything the page loads from the web must come from Google Drive's servers
                    // or GitHub's API. Even if a script ever got injected, it could not send data
                    // anywhere else.
                    String scheme = u.getScheme();
                    if ("http".equals(scheme) || "https".equals(scheme)) return isAllowedRemote(u, req.getMethod()) ? null : forbidden();
                    return null; // data:/blob: (file: and content: are switched off in the settings)
                }
                if (u.getPath() == null) return notFound();
                String path = u.getPath();
                if (path.startsWith("/assets/")) return serveAsset(path.substring("/assets/".length()));
                if (path.startsWith("/shared/")) return serveShared(path.substring("/shared/".length()));
                if (path.startsWith("/bg/")) return serveBackground(path.substring("/bg/".length()));
                if (path.equals("/gh")) return serveGitHub(u.getQueryParameter("u"));
                if (path.equals("/od")) return serveOneDrive(u.getQueryParameter("id"));
                if (path.equals("/cloud")) return serveCloud(u.getQueryParameter("p"), u.getQueryParameter("id"));
                return notFound();
            }

            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest req) {
                Uri u = req.getUrl();
                if (HOST.equals(u.getHost()) && "https".equals(u.getScheme())) return false;
                // Other links open in the browser, but only when the user actually tapped one
                // (a script can't push the user to a page) and only for web/mail links.
                if (req.hasGesture() && !req.isRedirect() && isOpenableLink(u)) openExternal(u);
                return true;
            }

            @Override
            public void onPageFinished(WebView view, String url) {
                pushInsets();
            }

            /**
             * The page's process crashed or ran out of memory (a huge document being converted,
             * say): start again with a new page instead of the whole app closing. (The page skips
             * the document it was converting when it comes back.)
             */
            @Override
            public boolean onRenderProcessGone(WebView view, android.webkit.RenderProcessGoneDetail detail) {
                if (view != web || webGone) return true;
                webGone = true;
                root.removeView(web);
                web.destroy();
                recreate();
                return true;
            }
        });

        web.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> cb, FileChooserParams params) {
                if (fileCallback != null) fileCallback.onReceiveValue(null);
                fileCallback = cb;
                Intent i = new Intent(Intent.ACTION_GET_CONTENT);
                i.addCategory(Intent.CATEGORY_OPENABLE);
                // PDFs, and Word and Hangul documents (the page turns them into PDFs)
                i.setType("*/*");
                i.putExtra(Intent.EXTRA_MIME_TYPES, new String[] {"application/pdf", DOCX_TYPE, "application/hwp+zip", "application/haansofthwpx", "application/vnd.hancom.hwpx",
                        "application/x-hwp", "application/haansofthwp", "application/vnd.hancom.hwp"});
                i.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, params.getMode() == FileChooserParams.MODE_OPEN_MULTIPLE);
                try {
                    fileLauncher.launch(i);
                } catch (ActivityNotFoundException e) {
                    fileCallback = null;
                    return false;
                }
                return true;
            }
        });

        // Draw edge-to-edge; the page pads itself with --sat / --sab (like safe-area insets).
        ViewCompat.setOnApplyWindowInsetsListener(root, (v, insets) -> {
            Insets bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() | WindowInsetsCompat.Type.displayCutout());
            Insets ime = insets.getInsets(WindowInsetsCompat.Type.ime());
            float d = getResources().getDisplayMetrics().density;
            boolean imeVisible = ime.bottom > bars.bottom;
            insetTopCss = Math.round(bars.top / d);
            insetBottomCss = imeVisible ? 0 : Math.round(bars.bottom / d);
            v.setPadding(bars.left, 0, bars.right, imeVisible ? ime.bottom : 0);
            pushInsets();
            return WindowInsetsCompat.CONSUMED;
        });

        getOnBackPressedDispatcher().addCallback(this, new OnBackPressedCallback(true) {
            @Override
            public void handleOnBackPressed() {
                // Let the page close sheets/dialogs first, then walk its history, then leave.
                web.evaluateJavascript("window.__gnvBack ? window.__gnvBack() : false", handled -> {
                    if ("true".equals(handled)) return;
                    if (web.canGoBack()) web.goBack();
                    else finish();
                });
            }
        });

        // Tell the page when Wi‑Fi comes and goes (for "Wi‑Fi에서만 동기화").
        ConnectivityManager cm = getSystemService(ConnectivityManager.class);
        if (cm != null) {
            netCallback = new ConnectivityManager.NetworkCallback() {
                @Override
                public void onCapabilitiesChanged(Network network, NetworkCapabilities caps) {
                    notifyNetChange();
                }

                @Override
                public void onLost(Network network) {
                    notifyNetChange();
                }
            };
            try {
                cm.registerDefaultNetworkCallback(netCallback);
            } catch (Exception e) {
                netCallback = null;
            }
        }

        // Import a shared/opened PDF only on a fresh launch. When the activity is recreated
        // (dark-mode switch, process restore) or reopened from Recents, Android hands us the
        // original intent again and the PDF would be imported twice.
        boolean fromHistory = (getIntent().getFlags() & Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0;
        if (savedInstanceState == null && !fromHistory) {
            handleShareIntent(getIntent());
            handleOpenIntent(getIntent());
        }
        // restoreState returns null when the saved state can't be used (e.g. after a WebView
        // update): load the app fresh instead of showing a blank screen.
        if (savedInstanceState == null || web.restoreState(savedInstanceState) == null) web.loadUrl(START_URL);
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        if (handleShareIntent(intent)) {
            web.evaluateJavascript("window.__gnvShares && window.__gnvShares()", null);
        }
        if (handleOpenIntent(intent)) {
            web.evaluateJavascript("window.__gnvOpenNote && window.__gnvOpenNote()", null);
        }
    }

    /** A tap on a note in the home screen widget. Anyone can send this intent: it only navigates. */
    private boolean handleOpenIntent(Intent intent) {
        if (intent == null || !ResumeWidget.ACTION_OPEN_NOTE.equals(intent.getAction())) return false;
        try {
            String id = intent.getStringExtra("id");
            int page = intent.getIntExtra("page", 1);
            if (id == null || !ResumeWidget.NOTE_ID.matcher(id).matches()) return false;
            pendingOpen = new JSONObject().put("id", id).put("page", Math.max(1, Math.min(page, 100000))).toString();
            return true;
        } catch (RuntimeException | org.json.JSONException e) {
            return false; // malformed extras
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        onScreen = true;
        OneDrive.appResumed(); // back from the browser without signing in: tell the page
        Cloud.appResumed();
        // A purchase finished meanwhile (a pending payment, a promo code redeemed in Play) or refunded.
        if (billing != null) billing.refresh(false);
        if (pendingChooser != null) {
            Intent chooser = pendingChooser;
            pendingChooser = null;
            try {
                startActivity(chooser);
            } catch (Exception ignored) {
                // nothing can take it: the file is removed with the old ones
            }
        }
    }

    @Override
    protected void onPause() {
        lastTapAt = -1; // (a tap before leaving doesn't count for later)
        onScreen = false;
        super.onPause();
    }

    @Override
    protected void onSaveInstanceState(Bundle outState) {
        super.onSaveInstanceState(outState);
        if (!webGone) web.saveState(outState);
    }

    @Override
    protected void onDestroy() {
        // Exports still being written when the app closes: drop the half-written files.
        for (PendingFile f : pendingFiles.values()) {
            try {
                f.out.close();
            } catch (IOException ignored) {
                // closing anyway
            }
            try {
                if (f.share != null) deleteTree(f.share.getParentFile());
                else getContentResolver().delete(f.uri, null, null);
            } catch (Exception ignored) {
                // already gone
            }
        }
        pendingFiles.clear();
        handwriting.close();
        if (billing != null) billing.end();
        if (netCallback != null) {
            ConnectivityManager cm = getSystemService(ConnectivityManager.class);
            if (cm != null) cm.unregisterNetworkCallback(netCallback);
        }
        if (OneDrive.listener == odListener) OneDrive.listener = null;
        OneDrive.detach(this); // a sign-in still open answers the next page instead
        Cloud.detach(this);
        if (Cloud.listener == cloudListener) Cloud.listener = null;
        if (web != null && !webGone) {
            root.removeView(web);
            web.destroy();
        }
        super.onDestroy();
    }

    // ------------------------------------------------------------------ assets

    private WebResourceResponse serveAsset(String path) {
        try {
            InputStream in = getAssets().open(path);
            return ok(mimeFor(path), in);
        } catch (IOException e) {
            return notFound();
        }
    }

    private WebResourceResponse serveShared(String index) {
        try {
            int i = Integer.parseInt(index);
            Uri uri;
            synchronized (sharedUris) {
                uri = sharedUris.get(i);
            }
            InputStream in = getContentResolver().openInputStream(uri);
            if (in == null) return notFound();
            return ok("application/pdf", new CappedInputStream(in, MAX_SHARED_BYTES));
        } catch (Exception e) {
            return notFound();
        }
    }

    /** Shared files bigger than this are cut off (a hostile app could stream forever). */
    private static final long MAX_SHARED_BYTES = 300L * 1024 * 1024;

    private static final class CappedInputStream extends java.io.FilterInputStream {
        private long left;

        CappedInputStream(InputStream in, long max) {
            super(in);
            left = max;
        }

        @Override
        public int read() throws IOException {
            if (left <= 0) throw new IOException("too large");
            int b = super.read();
            if (b >= 0) left--;
            return b;
        }

        @Override
        public int read(byte[] buf, int off, int len) throws IOException {
            if (left <= 0) throw new IOException("too large");
            int n = super.read(buf, off, (int) Math.min(len, left));
            if (n > 0) left -= n;
            return n;
        }
    }

    /** A PDF the background check already downloaded (see SyncWorker). */
    private WebResourceResponse serveBackground(String id) {
        File f = SyncWorker.pdfFile(this, Uri.decode(id));
        try {
            return ok("application/pdf", new FileInputStream(f));
        } catch (IOException e) {
            return notFound();
        }
    }

    /**
     * A file of a public GitHub repository, fetched for the page (GitHub's release downloads
     * don't allow other origins). Only GitHub file URLs, and redirects only to GitHub's hosts.
     */
    private static final long MAX_GITHUB_FILE = 500L * 1024 * 1024;

    private static WebResourceResponse serveGitHub(String url) {
        if (url == null || !GitHub.isFileUrl(Uri.parse(url))) return forbidden();
        HttpURLConnection c = null;
        try {
            c = GitHub.open(url, "application/octet-stream");
            int code = c.getResponseCode();
            if (code != 200) {
                c.disconnect();
                return new WebResourceResponse("text/plain", "utf-8", code == 404 ? 404 : 502,
                        code == 404 ? "Not Found" : "Bad Gateway", new HashMap<>(), null);
            }
            long length = c.getContentLengthLong();
            if (length > MAX_GITHUB_FILE) {
                c.disconnect();
                return new WebResourceResponse("text/plain", "utf-8", 413, "Too Large", new HashMap<>(), null);
            }
            WebResourceResponse r = ok("application/pdf", c.getInputStream());
            if (length > 0) {
                Map<String, String> headers = new HashMap<>(r.getResponseHeaders());
                headers.put("Content-Length", String.valueOf(length));
                r.setResponseHeaders(headers);
            }
            return r;
        } catch (IOException | RuntimeException e) {
            if (c != null) c.disconnect();
            return new WebResourceResponse("text/plain", "utf-8", 502, "Bad Gateway", new HashMap<>(), null);
        }
    }

    /** A OneDrive file for the page, fetched with the token kept here (see OneDrive.openContent). */
    private WebResourceResponse serveOneDrive(String itemId) {
        if (itemId == null || !OneDrive.ITEM_ID.matcher(itemId).matches()) return forbidden();
        HttpURLConnection c = null;
        try {
            c = OneDrive.openContent(getApplicationContext(), itemId);
            long length = c.getContentLengthLong();
            if (length > MAX_GITHUB_FILE) {
                c.disconnect();
                return new WebResourceResponse("text/plain", "utf-8", 413, "Too Large", new HashMap<>(), null);
            }
            WebResourceResponse r = ok("application/pdf", c.getInputStream());
            if (length > 0) {
                Map<String, String> headers = new HashMap<>(r.getResponseHeaders());
                headers.put("Content-Length", String.valueOf(length));
                r.setResponseHeaders(headers);
            }
            return r;
        } catch (OneDrive.HttpError e) {
            if (c != null) c.disconnect();
            int code = e.code == 401 ? 401 : e.code == 404 ? 404 : 502;
            return new WebResourceResponse("text/plain", "utf-8", code, code == 401 ? "Unauthorized" : code == 404 ? "Not Found" : "Bad Gateway", new HashMap<>(), null);
        } catch (IOException | RuntimeException e) {
            if (c != null) c.disconnect();
            return new WebResourceResponse("text/plain", "utf-8", 502, "Bad Gateway", new HashMap<>(), null);
        }
    }

    /** A Dropbox, MYBOX or WebDAV file for the page, fetched with the login kept here (Cloud.openContent). */
    private WebResourceResponse serveCloud(String cloud, String id) {
        if (cloud == null || !Cloud.known(cloud) || id == null || id.length() > 2000) return forbidden();
        HttpURLConnection c = null;
        try {
            c = Cloud.openContent(getApplicationContext(), cloud, id);
            long length = c.getContentLengthLong();
            if (length > MAX_GITHUB_FILE) {
                c.disconnect();
                return new WebResourceResponse("text/plain", "utf-8", 413, "Too Large", new HashMap<>(), null);
            }
            WebResourceResponse r = ok("application/pdf", c.getInputStream());
            if (length > 0) {
                Map<String, String> headers = new HashMap<>(r.getResponseHeaders());
                headers.put("Content-Length", String.valueOf(length));
                r.setResponseHeaders(headers);
            }
            return r;
        } catch (Cloud.HttpError e) {
            if (c != null) c.disconnect();
            int code = e.code == 401 ? 401 : e.code == 404 ? 404 : e.code == 429 ? 429 : 502;
            return new WebResourceResponse("text/plain", "utf-8", code, code == 401 ? "Unauthorized" : code == 404 ? "Not Found" : code == 429 ? "Too Many Requests" : "Bad Gateway", new HashMap<>(), null);
        } catch (IOException | RuntimeException e) {
            if (c != null) c.disconnect();
            return new WebResourceResponse("text/plain", "utf-8", 502, "Bad Gateway", new HashMap<>(), null);
        }
    }

    private static WebResourceResponse ok(String mime, InputStream in) {
        boolean text = mime.startsWith("text/") || mime.endsWith("json");
        Map<String, String> headers = new HashMap<>();
        headers.put("Cache-Control", "no-cache");
        headers.put("X-Content-Type-Options", "nosniff");
        headers.put("Content-Security-Policy", CSP);
        return new WebResourceResponse(mime, text ? "utf-8" : null, 200, "OK", headers, in);
    }

    private static WebResourceResponse notFound() {
        return new WebResourceResponse("text/plain", "utf-8", 404, "Not Found", new HashMap<>(), null);
    }

    private static WebResourceResponse forbidden() {
        return new WebResourceResponse("text/plain", "utf-8", 403, "Forbidden", new HashMap<>(), null);
    }

    /**
     * What the page may fetch from the web: reading the Drive API (GET /drive/v3/…, no uploads),
     * revoking our token, Drive thumbnails/downloads, and reading public repositories from
     * GitHub's API (GET /repos/…; their files come through serveGitHub), and reading OneDrive
     * through Microsoft Graph (GET /v1.0/me/drive/…; files come through serveOneDrive). A script could otherwise
     * use another API on the same host (e.g. an upload into someone else's Drive) to send data out.
     */
    private static boolean isAllowedRemote(Uri u, String method) {
        String host = u.getHost();
        String path = u.getPath() == null ? "" : u.getPath();
        if (!"https".equals(u.getScheme()) || host == null) return false;
        host = host.toLowerCase(Locale.ROOT);
        boolean read = method == null || "GET".equalsIgnoreCase(method) || "HEAD".equalsIgnoreCase(method)
                || "OPTIONS".equalsIgnoreCase(method);
        if (host.equals("www.googleapis.com")) return read && path.startsWith("/drive/v3/");
        if (host.equals("oauth2.googleapis.com")) return path.equals("/revoke") && !"GET".equalsIgnoreCase(method);
        // (a renamed repository answers with a redirect to /repositories/<id>/…)
        if (host.equals("api.github.com")) return read && (path.startsWith("/repos/") || path.startsWith("/repositories/"));
        // OneDrive: reading the signed-in user's own drive and name (Files.Read, User.Read).
        // (Graph may hand out its next-page links in the /drives/{id}/… form.)
        if (host.equals("graph.microsoft.com")) return read && (path.equals("/v1.0/me") || path.startsWith("/v1.0/me/drive/") || path.startsWith("/v1.0/drives/"));
        return read && host.endsWith(".googleusercontent.com");
    }

    private static boolean isOpenableLink(Uri u) {
        String scheme = u.getScheme() == null ? "" : u.getScheme().toLowerCase(Locale.ROOT);
        return scheme.equals("https") || scheme.equals("http") || scheme.equals("mailto");
    }

    private static String mimeFor(String path) {
        String p = path.toLowerCase(Locale.ROOT);
        if (p.endsWith(".html")) return "text/html";
        if (p.endsWith(".js") || p.endsWith(".mjs")) return "text/javascript";
        if (p.endsWith(".css")) return "text/css";
        if (p.endsWith(".json") || p.endsWith(".webmanifest")) return "application/json";
        if (p.endsWith(".png")) return "image/png";
        if (p.endsWith(".svg")) return "image/svg+xml";
        if (p.endsWith(".pdf")) return "application/pdf";
        if (p.endsWith(".txt") || p.endsWith("/license")) return "text/plain";
        return "application/octet-stream";
    }

    // ------------------------------------------------------------------ sharing / opening PDFs

    @SuppressWarnings("deprecation") // typed getParcelableExtra needs API 33
    private boolean handleShareIntent(Intent intent) {
        if (intent == null || intent.getAction() == null) return false;
        List<Uri> uris = new ArrayList<>();
        String action = intent.getAction();
        try {
            if (Intent.ACTION_VIEW.equals(action) && intent.getData() != null) {
                uris.add(intent.getData());
            } else if (Intent.ACTION_SEND.equals(action)) {
                Object u = intent.getParcelableExtra(Intent.EXTRA_STREAM);
                if (u instanceof Uri) uris.add((Uri) u);
            } else if (Intent.ACTION_SEND_MULTIPLE.equals(action)) {
                ArrayList<? extends android.os.Parcelable> list = intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM);
                if (list != null) for (Object o : list) if (o instanceof Uri) uris.add((Uri) o);
            }
        } catch (RuntimeException e) {
            return false; // malformed extras from another app (unknown Parcelable classes etc.)
        }
        uris.removeIf(u -> !isSafeSharedUri(u));
        if (uris.isEmpty()) return false;
        boolean view = Intent.ACTION_VIEW.equals(action);
        synchronized (sharedUris) {
            sharedUris.addAll(uris);
            for (int k = 0; k < uris.size(); k++) sharedViews.add(view);
        }
        return true;
    }

    /**
     * Another app may hand us any URI. Only accept content:// from other apps' providers: a
     * file:// path or one of our own providers could trick us into "importing" (and later
     * exporting to Downloads) this app's private files.
     */
    /** The only files the page may save into Downloads, by MIME type → required extension. */
    private static String exportExtension(String mime) {
        if ("application/pdf".equals(mime)) return ".pdf";
        if ("image/png".equals(mime)) return ".png";
        if ("application/zip".equals(mime)) return ".zip";
        return null;
    }

    private boolean isSafeSharedUri(Uri u) {
        if (u == null || !"content".equals(u.getScheme()) || u.getAuthority() == null) return false;
        try {
            android.content.pm.ProviderInfo p = getPackageManager().resolveContentProvider(u.getAuthority(), 0);
            return p == null || !getPackageName().equals(p.packageName);
        } catch (Exception e) {
            return false;
        }
    }

    /** Folder for files handed to other apps with the share sheet (see res/xml/file_paths.xml). */
    private File shareRoot() {
        return new File(getCacheDir(), "share");
    }

    private static void deleteTree(File f) {
        if (f == null) return;
        File[] kids = f.listFiles();
        if (kids != null) for (File k : kids) deleteTree(k);
        //noinspection ResultOfMethodCallIgnored
        f.delete();
    }

    /**
     * Shared files stay a while so the app they went to can still read them (a mail app may
     * attach it only when sent); anything older than a day is removed.
     */
    private void cleanOldShares() {
        File[] dirs = shareRoot().listFiles();
        if (dirs == null) return;
        long old = System.currentTimeMillis() - 24L * 60 * 60 * 1000;
        for (File d : dirs) {
            if (d.lastModified() < old) deleteTree(d);
        }
    }

    /**
     * File or folder name without the characters Android doesn't allow (nor invisible ones that
     * turn text around), at most 200 bytes (the file system's limit is 255) and whole characters.
     */
    private static String cleanName(String s, String fallback) {
        String c = s == null ? "" : s.replaceAll("[\\\\/:*?\"<>|\\p{Cntrl}\\p{Cf}]", "_").trim();
        while (c.startsWith(".")) c = c.substring(1);
        int bytes = 0;
        int end = 0;
        while (end < c.length()) {
            int cp = c.codePointAt(end);
            int n = cp < 0x80 ? 1 : cp < 0x800 ? 2 : cp < 0x10000 ? 3 : 4;
            if (bytes + n > 200) break;
            bytes += n;
            end += Character.charCount(cp);
        }
        c = c.substring(0, end).trim();
        return c.isEmpty() ? fallback : c;
    }

    private String displayName(Uri uri) {
        try (Cursor c = getContentResolver().query(uri, new String[] {OpenableColumns.DISPLAY_NAME}, null, null, null)) {
            if (c != null && c.moveToFirst()) {
                String n = c.getString(0);
                if (n != null) return n;
            }
        } catch (Exception ignored) {
            // fall through
        }
        String last = uri.getLastPathSegment();
        return last != null ? last : "document";
    }

    // ------------------------------------------------------------------ Google authorization

    private void authorize(boolean interactive, String cb, String account) {
        AuthorizationRequest.Builder builder = AuthorizationRequest.builder()
                .setRequestedScopes(Collections.singletonList(DRIVE_READONLY));
        // Naming the account keeps tokens of several connected accounts apart.
        if (!account.isEmpty()) builder.setAccount(new Account(account, "com.google"));
        Identity.getAuthorizationClient(this).authorize(builder.build())
                .addOnSuccessListener(r -> {
                    // The activity may be gone by now (Back pressed, dark-mode/language switch).
                    if (isFinishing() || isDestroyed()) return;
                    if (!r.hasResolution()) {
                        deliverAuth(cb, r, account);
                        return;
                    }
                    if (!interactive) {
                        sendAuth(cb, null, "interaction_required", true);
                        return;
                    }
                    PendingIntent pi = r.getPendingIntent();
                    if (pi == null) {
                        sendAuth(cb, null, "no_resolution", false);
                        return;
                    }
                    // One consent screen at a time: its result is matched to its own request
                    // (a second one could otherwise hand one account's token to the other).
                    if (pendingAuthCallback != null) {
                        sendAuth(cb, null, "busy", false);
                        return;
                    }
                    pendingAuthCallback = cb;
                    pendingAuthAccount = account;
                    authLauncher.launch(new IntentSenderRequest.Builder(pi.getIntentSender()).build());
                })
                .addOnFailureListener(e -> sendAuth(cb, null, errorName(e), false));
    }

    private void deliverAuth(String cb, AuthorizationResult r, String account) {
        String token = r.getAccessToken();
        if (token == null) sendAuth(cb, null, "no_token", false);
        else sendAuth(cb, token, null, false, account);
    }

    private void chooseAccount(String cb) {
        if (pendingAccountCallback != null) sendAuth(pendingAccountCallback, null, "superseded", false);
        pendingAccountCallback = cb;
        try {
            accountLauncher.launch(AccountManager.newChooseAccountIntent(null, null,
                    new String[] {"com.google"}, null, null, null, null));
        } catch (ActivityNotFoundException e) {
            pendingAccountCallback = null;
            sendAuth(cb, null, "no_chooser", false);
        }
    }

    private static String errorName(Exception e) {
        if (e instanceof ApiException) {
            int code = ((ApiException) e).getStatusCode();
            switch (code) {
                case 10: return "developer_error"; // package name / SHA-1 not registered
                case 7: return "network_error";
                case 16: return "canceled";
                default: return "api_error_" + code;
            }
        }
        return "error_" + e.getClass().getSimpleName();
    }

    private void sendAuth(String cb, String token, String error, boolean needsInteraction) {
        sendAuth(cb, token, error, needsInteraction, "");
    }

    private void sendAuth(String cb, String token, String error, boolean needsInteraction, String account) {
        try {
            JSONObject o = new JSONObject();
            if (token != null) o.put("token", token);
            if (account != null && !account.isEmpty()) o.put("account", account);
            if (error != null) o.put("error", error);
            o.put("needsInteraction", needsInteraction);
            String js = "window.__gnvAuthResult && window.__gnvAuthResult(" + JSONObject.quote(cb) + ","
                    + JSONObject.quote(o.toString()) + ")";
            runOnUiThread(() -> web.evaluateJavascript(js, null));
        } catch (Exception ignored) {
            // JSONObject.put with a String key never throws here
        }
    }

    // ------------------------------------------------------------------ misc

    private void pushInsets() {
        if (web == null) return;
        String js = "(function(s){s.setProperty('--sat','" + insetTopCss + "px');s.setProperty('--sab','"
                + insetBottomCss + "px')})(document.documentElement.style)";
        web.evaluateJavascript(js, null);
    }

    private void notifyNetChange() {
        runOnUiThread(() -> {
            if (web != null) web.evaluateJavascript("window.__gnvNetChange && window.__gnvNetChange()", null);
        });
    }

    private boolean isWifi() {
        ConnectivityManager cm = getSystemService(ConnectivityManager.class);
        if (cm == null) return true;
        Network n = cm.getActiveNetwork();
        if (n == null) return false;
        NetworkCapabilities c = cm.getNetworkCapabilities(n);
        return c != null && (c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
                || c.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET));
    }

    private void openExternal(Uri u) {
        try {
            // BROWSABLE: only apps that agree to open links from the web (browsers, mail).
            startActivity(new Intent(Intent.ACTION_VIEW, u).addCategory(Intent.CATEGORY_BROWSABLE));
        } catch (ActivityNotFoundException ignored) {
            // nothing can open it
        }
    }

    private void applyBars(boolean dark) {
        WindowInsetsControllerCompat c = WindowCompat.getInsetsController(getWindow(), web);
        c.setAppearanceLightStatusBars(!dark);
        c.setAppearanceLightNavigationBars(!dark);
        int bg = dark ? 0xFF101312 : 0xFFF6F3EC;
        web.setBackgroundColor(bg);
        getWindow().getDecorView().setBackgroundColor(bg);
    }

    private String signingSha1() {
        try {
            PackageInfo pi = getPackageManager().getPackageInfo(getPackageName(), PackageManager.GET_SIGNING_CERTIFICATES);
            Signature[] sigs = pi.signingInfo.getApkContentsSigners();
            byte[] digest = MessageDigest.getInstance("SHA-1").digest(sigs[0].toByteArray());
            StringBuilder sb = new StringBuilder();
            for (int i = 0; i < digest.length; i++) {
                if (i > 0) sb.append(':');
                sb.append(String.format(Locale.ROOT, "%02X", digest[i]));
            }
            return sb.toString();
        } catch (Exception e) {
            return "";
        }
    }

    /** Methods callable from JavaScript as window.GNVNative.*. They run on a background thread. */
    /** Signed in to OneDrive with no page call waiting (the app was restarted meanwhile). */
    private final OneDrive.Listener odListener = () -> runOnUiThread(() -> {
        if (web != null) web.evaluateJavascript("window.__gnvMsChanged && window.__gnvMsChanged()", null);
    });

    private final Cloud.Listener cloudListener = (cloud) -> runOnUiThread(() -> {
        if (web != null) web.evaluateJavascript("window.__gnvCloudChanged && window.__gnvCloudChanged(" + JSONObject.quote(cloud) + ")", null);
    });

    private void sendCloud(String cb, JSONObject result) {
        String js = "window.__gnvCloudResult && window.__gnvCloudResult(" + JSONObject.quote(cb) + ","
                + JSONObject.quote(result.toString()) + ")";
        runOnUiThread(() -> { if (web != null) web.evaluateJavascript(js, null); });
    }

    private void sendMs(String cb, JSONObject result) {
        String js = "window.__gnvMsResult && window.__gnvMsResult(" + JSONObject.quote(cb) + ","
                + JSONObject.quote(result.toString()) + ")";
        runOnUiThread(() -> { if (web != null) web.evaluateJavascript(js, null); });
    }

    /** Pro's state changed (event: see Billing.Listener); the page reads it again. */
    private void proChanged(String event) {
        Billing b = billing;
        if (b == null) return;
        String js = "window.__gnvPro && window.__gnvPro(" + JSONObject.quote(b.state()) + "," + JSONObject.quote(event) + ")";
        runOnUiThread(() -> { if (web != null && !webGone && !isDestroyed()) web.evaluateJavascript(js, null); });
    }

    private static JSONObject errorJson(String error) {
        JSONObject o = new JSONObject();
        try { o.put("error", error); } catch (Exception ignored) { /* never */ }
        return o;
    }

    /** Google Play's redeem screen (or its web page); the page is told if neither opens. */
    private void openRedeem() {
        if (isFinishing() || isDestroyed()) return;
        Uri u = Uri.parse("https://play.google.com/redeem");
        boolean opened = false;
        try {
            startActivity(new Intent(Intent.ACTION_VIEW, u).setPackage("com.android.vending"));
            opened = true;
        } catch (ActivityNotFoundException e) {
            try {
                // (no Play Store app: the web page, in a browser)
                startActivity(new Intent(Intent.ACTION_VIEW, u).addCategory(Intent.CATEGORY_BROWSABLE));
                opened = true;
            } catch (Exception ignored) {
                // nothing can open it: said below
            }
        } catch (Exception ignored) {
            // not allowed to open it: said below
        }
        // (the page says how to redeem a code in the Play Store app instead)
        if (!opened && web != null) web.evaluateJavascript("window.__gnvRedeemFailed && window.__gnvRedeemFailed()", null);
    }

    private class Bridge {
        /** Note Viewer Pro as last known: {"owned","pending","price"}. */
        @JavascriptInterface
        public String proState() {
            Billing b = billing;
            return b == null ? "{}" : b.state();
        }

        /** Google Play's purchase screen for Pro; the outcome arrives via window.__gnvPro. */
        @JavascriptInterface
        public void buyPro() {
            runOnUiThread(() -> { if (billing != null && !isFinishing() && !isDestroyed()) billing.buy(MainActivity.this); });
        }

        /**
         * Google Play's own "redeem a code" screen (a promo code for Pro is entered there, never in
         * this app). Coming back, onResume asks Google Play again, so a redeemed code turns Pro on.
         */
        @JavascriptInterface
        public void redeemPro() {
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) return;
                // Straight to Google Play only for a tap (or key press) on the app's screen just now,
                // used once; otherwise (TalkBack, a slow press, or a script in the page) the app asks
                // first in a dialog of its own. Either way the app is on screen, and at most once in 2 s.
                long now = SystemClock.uptimeMillis();
                if (!getLifecycle().getCurrentState().isAtLeast(Lifecycle.State.RESUMED)) return;
                if (now - redeemAt < 2000) return;
                redeemAt = now;
                boolean tapped = lastTapAt >= 0 && now - lastTapAt <= 3000;
                lastTapAt = -1;
                if (tapped) {
                    openRedeem();
                } else {
                    new android.app.AlertDialog.Builder(MainActivity.this)
                            .setTitle(R.string.redeem_confirm_title)
                            .setMessage(R.string.redeem_confirm_msg)
                            .setPositiveButton(R.string.redeem_confirm_ok, (d, w) -> openRedeem())
                            .setNegativeButton(android.R.string.cancel, null)
                            .show();
                }
            });
        }

        /** Ask Google Play again what is owned ("restore purchase"); the answer arrives via window.__gnvPro. */
        @JavascriptInterface
        public void refreshPro() {
            runOnUiThread(() -> { if (billing != null) billing.refresh(true); });
        }

        /** account: e-mail of the account to authorize, or "" for Play services' choice. */
        @JavascriptInterface
        public void authorize(boolean interactive, String callbackId, String account) {
            String acc = account == null ? "" : account;
            runOnUiThread(() -> MainActivity.this.authorize(interactive, callbackId, acc));
        }

        /** Pick another Google account and grant it Drive access; the result names the account. */
        @JavascriptInterface
        public void addAccount(String callbackId) {
            runOnUiThread(() -> chooseAccount(callbackId));
        }

        @JavascriptInterface
        public void clearToken(String token) {
            try {
                GoogleAuthUtil.clearToken(getApplicationContext(), token);
            } catch (Exception ignored) {
                // already invalid
            }
        }

        /** What the home screen widget shows (see ResumeWidget.save). */
        @JavascriptInterface
        public void setWidget(String json) {
            ResumeWidget.save(getApplicationContext(), json == null ? "" : json);
        }

        /** The note a widget tap asked for ({"id","page"}), once; "" when none. */
        @JavascriptInterface
        public String takeOpenNote() {
            String v = pendingOpen;
            pendingOpen = null;
            return v == null ? "" : v;
        }

        /** Read the handwriting on a page image (base64 JPEG); the answer arrives via window.__gnvOcr. */
        @JavascriptInterface
        public void ocr(String id, String base64Jpeg) {
            ocrIn(id, base64Jpeg, "ko");
        }

        /** Like ocr(), with the script to read: "ko" (Korean and Latin), "ja" or "zh". */
        @JavascriptInterface
        public void ocrIn(String id, String base64Jpeg, String script) {
            handwriting.read(base64Jpeg, script, json -> runOnUiThread(() -> {
                if (web == null || isDestroyed()) return;
                web.evaluateJavascript("window.__gnvOcr && window.__gnvOcr(" + JSONObject.quote(id) + ","
                        + JSONObject.quote(json) + ")", null);
            }));
        }

        @JavascriptInterface
        public boolean isWifi() {
            return MainActivity.this.isWifi();
        }

        @JavascriptInterface
        public String packageName() {
            return getPackageName();
        }

        @JavascriptInterface
        public String signingSha1() {
            return MainActivity.this.signingSha1();
        }

        @JavascriptInterface
        public void setTheme(boolean dark) {
            runOnUiThread(() -> applyBars(dark));
        }

        /** Immersive reading: hide status + navigation bars; a swipe from the edge peeks them. */
        @JavascriptInterface
        public void setFullscreen(boolean on) {
            runOnUiThread(() -> {
                WindowInsetsControllerCompat c = WindowCompat.getInsetsController(getWindow(), web);
                if (on) {
                    c.setSystemBarsBehavior(WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
                    c.hide(WindowInsetsCompat.Type.systemBars());
                } else {
                    c.show(WindowInsetsCompat.Type.systemBars());
                }
            });
        }

        @JavascriptInterface
        public void copy(String text) {
            runOnUiThread(() -> {
                ClipboardManager cm = getSystemService(ClipboardManager.class);
                if (cm != null) cm.setPrimaryClip(ClipData.newPlainText("text", text));
            });
        }

        /**
         * Start saving a file into the phone's Download folder (optionally Download/folder).
         * The page then sends it with appendFile in base64 pieces and finishes with endFile.
         * Returns an id, or "" when the file can't be created.
         */
        @JavascriptInterface
        public String beginFile(String name, String mime, String folder) {
            String ext = exportExtension(mime);
            if (ext == null || name == null || !name.toLowerCase(Locale.ROOT).endsWith(ext)) return ""; // PDF / PNG / ZIP only
            try {
                ContentValues v = new ContentValues();
                v.put(MediaStore.Downloads.DISPLAY_NAME, cleanName(name.substring(0, name.length() - ext.length()), "file") + ext);
                v.put(MediaStore.Downloads.MIME_TYPE, mime);
                if (folder != null && !folder.trim().isEmpty()) {
                    v.put(MediaStore.Downloads.RELATIVE_PATH,
                            Environment.DIRECTORY_DOWNLOADS + "/" + cleanName(folder, "Note Viewer"));
                }
                v.put(MediaStore.Downloads.IS_PENDING, 1);
                Uri uri = getContentResolver().insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v);
                if (uri == null) return "";
                OutputStream os = getContentResolver().openOutputStream(uri);
                if (os == null) {
                    getContentResolver().delete(uri, null, null);
                    return "";
                }
                String id = UUID.randomUUID().toString();
                pendingFiles.put(id, new PendingFile(uri, os));
                return id;
            } catch (Exception e) {
                return "";
            }
        }

        @JavascriptInterface
        public boolean appendFile(String id, String base64) {
            PendingFile f = pendingFiles.get(id);
            if (f == null) return false;
            try {
                f.out.write(Base64.decode(base64, Base64.DEFAULT));
                return true;
            } catch (Exception e) {
                return false;
            }
        }

        /** Finish (ok) or throw away (!ok) a file started with beginFile. Returns true when saved. */
        @JavascriptInterface
        public boolean endFile(String id, boolean ok) {
            PendingFile f = pendingFiles.get(id);
            if (f == null || f.share != null) return false;
            pendingFiles.remove(id);
            try {
                f.out.close();
            } catch (IOException e) {
                ok = false;
            }
            try {
                if (!ok) {
                    getContentResolver().delete(f.uri, null, null);
                    return false;
                }
                ContentValues v = new ContentValues();
                v.put(MediaStore.Downloads.IS_PENDING, 0);
                getContentResolver().update(f.uri, v, null, null);
                return true;
            } catch (Exception e) {
                return false;
            }
        }

        /**
         * Start a file to hand to another app with the share sheet (PDF / PNG / ZIP only).
         * The page sends it with appendFile and finishes with endShare. Returns an id, or "".
         */
        @JavascriptInterface
        public String beginShare(String name, String mime) {
            String ext = exportExtension(mime);
            if (ext == null || name == null || !name.toLowerCase(Locale.ROOT).endsWith(ext)) return "";
            try {
                cleanOldShares();
                String base = name.substring(0, name.length() - ext.length());
                File dir = new File(shareRoot(), UUID.randomUUID().toString());
                if (!dir.mkdirs()) return "";
                try {
                    File file = new File(dir, cleanName(base, "file") + ext);
                    OutputStream os = new java.io.FileOutputStream(file);
                    String id = UUID.randomUUID().toString();
                    pendingFiles.put(id, new PendingFile(null, os, file, mime));
                    return id;
                } catch (Exception e) {
                    deleteTree(dir);
                    return "";
                }
            } catch (Exception e) {
                return "";
            }
        }

        /** Finish a file started with beginShare and open the share sheet (ok), or throw it away. */
        @JavascriptInterface
        public boolean endShare(String id, boolean ok) {
            PendingFile f = pendingFiles.get(id);
            if (f == null || f.share == null) return false;
            pendingFiles.remove(id);
            try {
                f.out.close();
            } catch (IOException e) {
                ok = false;
            }
            if (!ok) {
                deleteTree(f.share.getParentFile());
                return false;
            }
            try {
                Uri uri = FileProvider.getUriForFile(MainActivity.this, getPackageName() + ".files", f.share);
                Intent send = new Intent(Intent.ACTION_SEND)
                        .setType(f.mime)
                        .putExtra(Intent.EXTRA_STREAM, uri)
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                send.setClipData(ClipData.newRawUri(f.share.getName(), uri));
                Intent chooser = Intent.createChooser(send, null)
                        .putExtra(Intent.EXTRA_EXCLUDE_COMPONENTS,
                                new ComponentName[] {new ComponentName(MainActivity.this, MainActivity.class)});
                runOnUiThread(() -> {
                    // Made while the app was in the background (Android wouldn't show it then):
                    // it opens when the app comes back.
                    if (!getLifecycle().getCurrentState().isAtLeast(Lifecycle.State.RESUMED)) {
                        pendingChooser = chooser;
                        return;
                    }
                    try {
                        startActivity(chooser);
                    } catch (Exception e) {
                        deleteTree(f.share.getParentFile());
                    }
                });
                return true;
            } catch (Exception e) {
                deleteTree(f.share.getParentFile());
                return false;
            }
        }

        /** PDFs and Word files shared/opened into the app that the page hasn't imported yet: [{name,type,url}]. */
        @JavascriptInterface
        public String takeShares() {
            JSONArray arr = new JSONArray();
            // Copy the list, then ask the other apps for names without holding the lock: a slow
            // provider must not block a new share arriving on the main thread.
            List<Uri> uris;
            List<Boolean> views;
            synchronized (sharedUris) {
                uris = new ArrayList<>(sharedUris);
                views = new ArrayList<>(sharedViews);
            }
            for (int i = 0; i < uris.size(); i++) {
                Uri u = uris.get(i);
                if (u == null) continue;
                try {
                    JSONObject o = new JSONObject();
                    o.put("index", i);
                    o.put("name", displayName(u));
                    String type = null;
                    try {
                        type = getContentResolver().getType(u);
                    } catch (Exception ignored) {
                        // not said
                    }
                    if (type != null) o.put("type", type); // (the page checks the file's bytes too)
                    o.put("url", ORIGIN + "/shared/" + i);
                    o.put("view", i < views.size() && Boolean.TRUE.equals(views.get(i))); // "Open with": read first
                    arr.put(o);
                } catch (Exception ignored) {
                    // skip
                }
            }
            return arr.toString();
        }

        /** Background check settings from the page; schedules or cancels SyncWorker. */
        @JavascriptInterface
        public void setBackgroundSync(String json) {
            try {
                SyncWorker.configure(getApplicationContext(), new JSONObject(json));
            } catch (Exception ignored) {
                // malformed config: leave the previous schedule as it is
            }
        }

        // ---------------------------------------------------------------- OneDrive

        /** Whether OneDrive can be used (the app is registered with Microsoft). */
        @JavascriptInterface
        public boolean msAvailable() {
            return OneDrive.available(getApplicationContext());
        }

        /** {name, email, reauth} of the OneDrive account, or "" when none. */
        @JavascriptInterface
        public String msAccount() {
            JSONObject a = OneDrive.account(getApplicationContext());
            return a == null ? "" : a.toString();
        }

        /** Sign in with Microsoft in the browser; the result arrives via window.__gnvMsResult. */
        @JavascriptInterface
        public void msSignIn(String callbackId) {
            String cb = callbackId == null ? "" : callbackId;
            runOnUiThread(() -> OneDrive.signIn(MainActivity.this, r -> sendMs(cb, r)));
        }

        /**
         * A short-lived access token for Microsoft Graph, via window.__gnvMsResult. refused: a
         * token Graph just turned down (then a new one is fetched), or "".
         */
        @JavascriptInterface
        public void msToken(String callbackId, String refused) {
            String cb = callbackId == null ? "" : callbackId;
            OneDrive.tokenForPage(getApplicationContext(), refused, r -> sendMs(cb, r));
        }

        /** Forget the OneDrive account on this phone. */
        @JavascriptInterface
        public void msSignOut() {
            OneDrive.signOut(getApplicationContext());
            SyncWorker.forgetOneDrive(getApplicationContext());
        }

        // ---------------------------------------------------------------- Dropbox, MYBOX, WebDAV

        /** Whether this cloud can be used ("dropbox" needs the app registered with Dropbox). */
        @JavascriptInterface
        public boolean cloudAvailable(String cloud) {
            return cloud != null && Cloud.known(cloud) && Cloud.available(getApplicationContext(), cloud);
        }

        /** {name, email, reauth} of the cloud's account, or "". */
        @JavascriptInterface
        public String cloudAccount(String cloud) {
            JSONObject a = cloud == null ? null : Cloud.account(getApplicationContext(), cloud);
            return a == null ? "" : a.toString();
        }

        /** Connect (Dropbox: browser sign-in; MYBOX: {token}; WebDAV: {url,user,pass}); answer via __gnvCloudResult. */
        @JavascriptInterface
        public void cloudConnect(String callbackId, String cloud, String json) {
            String cb = callbackId == null ? "" : callbackId;
            if (cloud == null || !Cloud.known(cloud)) { sendCloud(cb, errorJson("failed")); return; }
            runOnUiThread(() -> Cloud.connect(MainActivity.this, cloud, json, r -> sendCloud(cb, r)));
        }

        /** One read operation (see Cloud.call); answer via __gnvCloudResult. */
        @JavascriptInterface
        public void cloudCall(String callbackId, String cloud, String op, String json) {
            String cb = callbackId == null ? "" : callbackId;
            if (cloud == null || !Cloud.known(cloud) || op == null) { sendCloud(cb, errorJson("failed")); return; }
            Cloud.call(getApplicationContext(), cloud, op, json, r -> sendCloud(cb, r));
        }

        /** Forget the cloud on this phone. */
        @JavascriptInterface
        public void cloudSignOut(String cloud) {
            if (cloud != null && Cloud.known(cloud)) Cloud.signOut(getApplicationContext(), cloud);
        }

        /** Whether the background check announced OneDrive changes since the page last asked. */
        @JavascriptInterface
        public boolean takeOnedriveChanged() {
            return SyncWorker.takeOnedriveChanged(getApplicationContext());
        }

        /** Whether the background check announced GitHub changes since the page last asked. */
        @JavascriptInterface
        public boolean takeGithubChanged() {
            return SyncWorker.takeGithubChanged(getApplicationContext());
        }

        /** Notes the background check found changed: [{id,name,modifiedTime,size,parent,url?}]. */
        @JavascriptInterface
        public String takeBackgroundUpdates() {
            Context ctx = getApplicationContext();
            SyncWorker.clearNotice(ctx);
            JSONArray arr = new JSONArray();
            JSONObject index = SyncWorker.readIndex(ctx);
            for (Iterator<String> it = index.keys(); it.hasNext(); ) {
                JSONObject e = index.optJSONObject(it.next());
                if (e == null) continue;
                try {
                    String id = e.optString("id");
                    if (e.optBoolean("downloaded") && SyncWorker.pdfFile(ctx, id).exists()) {
                        e.put("url", ORIGIN + "/bg/" + Uri.encode(id));
                    }
                    arr.put(e);
                } catch (Exception ignored) {
                    // skip
                }
            }
            return arr.toString();
        }

        /** The page has imported an update: drop the file and the index entry. */
        @JavascriptInterface
        public void doneBackgroundUpdate(String id, String modifiedTime) {
            SyncWorker.done(getApplicationContext(), id, modifiedTime);
        }

        /** "granted", or "asking" (the answer then arrives via window.__gnvNotifPerm). */
        @JavascriptInterface
        public String requestNotifications() {
            if (Build.VERSION.SDK_INT < 33
                    || checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
                return "granted";
            }
            runOnUiThread(() -> notifPermLauncher.launch(Manifest.permission.POST_NOTIFICATIONS));
            return "asking";
        }

        /** Called by the page once it has read /shared/i, so the grant can be dropped. */
        @JavascriptInterface
        public void doneShare(int index) {
            synchronized (sharedUris) {
                if (index >= 0 && index < sharedUris.size()) sharedUris.set(index, null);
            }
        }
    }
}
