package io.github.lunarjg.noteviewer;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.os.Bundle;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyPermanentlyInvalidatedException;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import android.util.Xml;

import org.json.JSONArray;
import org.json.JSONObject;
import org.xmlpull.v1.XmlPullParser;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLDecoder;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.security.UnrecoverableKeyException;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.regex.Pattern;

import javax.crypto.AEADBadTagException;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/**
 * Read-only access to more clouds, all through the app: the page never sees a password or token,
 * and can ask only for the listed read operations (no upload, delete or share).
 * <ul>
 * <li><b>dropbox</b>: OAuth 2.0 code flow + PKCE in the browser (like OneDrive), back through
 *   {@link #DROPBOX_REDIRECT}; scopes files.metadata.read, files.content.read, account_info.read.</li>
 * <li><b>mybox</b>: NAVER MYBOX Open API with a personal access token the user makes in MYBOX.</li>
 * <li><b>webdav</b>: a WebDAV server (Nextcloud, ownCloud, Synology, pCloud, Koofr…) over https
 *   with a user name and (app) password.</li>
 * </ul>
 * Secrets are encrypted with a key from the Android Keystore (one per cloud) and kept in the
 * app's private storage, which is excluded from backups.
 */
final class Cloud {
    private Cloud() {}

    static final String DROPBOX_REDIRECT = "io.github.lunarjg.noteviewer://dropbox/auth";
    private static final String DBX_API = "https://api.dropboxapi.com/2/";
    private static final String DBX_CONTENT = "https://content.dropboxapi.com/2/files/download";
    private static final String DBX_SCOPES = "files.metadata.read files.content.read account_info.read";
    private static final String MYBOX = "https://open-api.mybox.naver.com/v1";

    /** Dropbox file ids ("id:…"), MYBOX resource ids. */
    private static final Pattern DBX_ID = Pattern.compile("id:[A-Za-z0-9_-]{1,200}");
    // MYBOX doesn't publish the form of its ids: any visible ASCII but what would change the path
    // (/ \\ ? # %, "." and ".."); each id is still encoded where it goes into the path (mbSeg).
    private static final Pattern MB_ID = Pattern.compile("(?!\\.\\.?$)[!-~&&[^/\\\\?#%]]{1,300}");

    /** A MYBOX id as one path segment. */
    private static String mbSeg(String id) {
        return Uri.encode(id, ":@$&+,="); // ";" too is encoded: "..;" must not read as ".."
    }

    /** One queue per cloud: a slow server of one cloud doesn't hold up the others. */
    private static final ExecutorService[] EXECS = {
        Executors.newSingleThreadExecutor(), Executors.newSingleThreadExecutor(), Executors.newSingleThreadExecutor(),
    };

    private static ExecutorService exec(String cloud) {
        return EXECS[slot(cloud)];
    }

    interface Callback { void done(JSONObject result); }
    /** Told when Dropbox sign-in finishes with no page call waiting (the app was restarted meanwhile). */
    interface Listener { void accountChanged(String cloud); }
    static volatile Listener listener;

    static boolean known(String cloud) {
        return "dropbox".equals(cloud) || "mybox".equals(cloud) || "webdav".equals(cloud);
    }

    static boolean available(Context ctx, String cloud) {
        if ("dropbox".equals(cloud)) return !ctx.getString(R.string.dropbox_app_key).trim().isEmpty();
        return "mybox".equals(cloud) || "webdav".equals(cloud);
    }

    private static SharedPreferences prefs(Context ctx, String cloud) {
        return ctx.getApplicationContext().getSharedPreferences("cloud_" + cloud, Context.MODE_PRIVATE);
    }

    /** {name, email, reauth} of the account, or null. (email: the account's address, or the server.) */
    static synchronized JSONObject account(Context ctx, String cloud) {
        if (!known(cloud)) return null;
        SharedPreferences sp = prefs(ctx, cloud);
        if (!sp.contains("secret") && !sp.getBoolean("reauth", false)) return null;
        try {
            JSONObject o = new JSONObject();
            o.put("name", sp.getString("name", ""));
            o.put("email", sp.getString("email", ""));
            o.put("reauth", sp.getBoolean("reauth", false) || !sp.contains("secret"));
            if (sp.contains("url")) o.put("url", sp.getString("url", "")); // WebDAV: the server, to connect again
            return o;
        } catch (Exception e) {
            return null;
        }
    }

    // ------------------------------------------------------------------ connecting

    private static Callback pendingCallback;
    private static Object pendingOwner;
    private static boolean redirectArrived;
    private static final long[] gens = new long[3];

    private static int slot(String cloud) {
        return "dropbox".equals(cloud) ? 0 : "mybox".equals(cloud) ? 1 : 2;
    }

    /**
     * Connect: Dropbox opens the browser; MYBOX takes {token}; WebDAV takes {url, user, pass}.
     * The credentials are checked with one read before they are kept.
     */
    static void connect(Activity activity, String cloud, String json, Callback cb) {
        if (!available(activity, cloud)) { fail(cb, "not_configured"); return; }
        if ("dropbox".equals(cloud)) { dropboxSignIn(activity, cb); return; }
        JSONObject args;
        try {
            args = new JSONObject(json == null ? "{}" : json);
        } catch (Exception e) {
            fail(cb, "failed");
            return;
        }
        if ("webdav".equals(cloud)) {
            // The app itself asks before sending a login anywhere: a script in the page could
            // otherwise make the app send data to any server.
            String url = davBase(args.optString("url", ""));
            if (url == null) { fail(cb, "bad_url"); return; }
            Uri u = Uri.parse(url);
            String where = u.getEncodedAuthority() + u.getEncodedPath();
            new android.app.AlertDialog.Builder(activity)
                    .setTitle(R.string.dav_confirm_title)
                    .setMessage(activity.getString(R.string.dav_confirm_msg, where, args.optString("user", "")))
                    .setPositiveButton(R.string.dav_confirm_ok, (d, w) -> connectChecked(activity, cloud, args, cb))
                    .setNegativeButton(android.R.string.cancel, (d, w) -> fail(cb, "canceled"))
                    .setOnCancelListener((d) -> fail(cb, "canceled"))
                    .show();
            return;
        }
        connectChecked(activity, cloud, args, cb);
    }

    private static void connectChecked(Activity activity, String cloud, JSONObject args, Callback cb) {
        Context app = activity.getApplicationContext();
        long started;
        synchronized (Cloud.class) { started = gens[slot(cloud)]; }
        exec(cloud).execute(() -> {
            try {
                String name;
                String label;
                String secret;
                if ("mybox".equals(cloud)) {
                    String token = args.optString("token", "").trim();
                    if (!token.matches("[A-Za-z0-9_.~+/=-]{8,512}")) { fail(cb, "bad_token"); return; }
                    getJson(myboxOpen(token, MYBOX + "/drive/storage"));
                    name = "";
                    label = ""; // a token names no account
                    secret = token;
                } else {
                    String url = davBase(args.optString("url", ""));
                    if (url == null) { fail(cb, "bad_url"); return; }
                    String user = args.optString("user", "");
                    String pass = args.optString("pass", "");
                    if (user.isEmpty() || pass.isEmpty() || user.length() > 200 || pass.length() > 500) { fail(cb, "bad_login"); return; }
                    JSONObject login = new JSONObject();
                    login.put("url", url);
                    login.put("user", user);
                    login.put("pass", pass);
                    davList(login, "", true); // the folder itself: checks the address and login
                    name = user;
                    Uri u = Uri.parse(url);
                    label = u.getEncodedAuthority() + u.getEncodedPath();
                    secret = login.toString();
                }
                String sealed = seal(cloud, secret);
                synchronized (Cloud.class) {
                    if (gens[slot(cloud)] != started) { fail(cb, "canceled"); return; }
                    SharedPreferences.Editor e = prefs(app, cloud).edit().putString("secret", sealed).putString("name", name)
                            .putString("email", label).putBoolean("reauth", false);
                    if ("webdav".equals(cloud)) e.putString("url", args.optString("url", "").trim().replaceFirst("(?i)^https://", "https://"));
                    e.apply();
                }
                JSONObject r = new JSONObject();
                r.put("ok", true);
                r.put("name", name);
                r.put("email", label);
                cb.done(r);
            } catch (HttpError e) {
                fail(cb, e.code == 401 || e.code == 403 ? "unauthorized" : e.code == 404 ? "not_found" : "http_" + e.code);
            } catch (javax.net.ssl.SSLException e) {
                fail(cb, "tls");
            } catch (IOException e) {
                fail(cb, "network_error");
            } catch (Exception e) {
                fail(cb, "failed");
            }
        });
    }

    private static synchronized void dropboxSignIn(Activity activity, Callback cb) {
        if (pendingCallback != null) fail(pendingCallback, "canceled");
        String verifier = random(48);
        String state = random(24);
        String challenge;
        try {
            challenge = Base64.encodeToString(MessageDigest.getInstance("SHA-256")
                    .digest(verifier.getBytes(StandardCharsets.US_ASCII)), Base64.URL_SAFE | Base64.NO_WRAP | Base64.NO_PADDING);
        } catch (Exception e) {
            fail(cb, "failed");
            return;
        }
        prefs(activity, "dropbox").edit().putString("pendingState", state).putString("pendingVerifier", verifier).apply();
        pendingCallback = cb;
        pendingOwner = activity;
        redirectArrived = false;
        Uri u = Uri.parse("https://www.dropbox.com/oauth2/authorize").buildUpon()
                .appendQueryParameter("client_id", activity.getString(R.string.dropbox_app_key).trim())
                .appendQueryParameter("response_type", "code")
                .appendQueryParameter("redirect_uri", DROPBOX_REDIRECT)
                .appendQueryParameter("token_access_type", "offline")
                .appendQueryParameter("scope", DBX_SCOPES)
                .appendQueryParameter("state", state)
                .appendQueryParameter("code_challenge", challenge)
                .appendQueryParameter("code_challenge_method", "S256")
                .build();
        Intent i = new Intent(Intent.ACTION_VIEW, u);
        i.addCategory(Intent.CATEGORY_BROWSABLE);
        Bundle extras = new Bundle();
        extras.putBinder("android.support.customtabs.extra.SESSION", null);
        i.putExtras(extras);
        try {
            activity.startActivity(i);
        } catch (ActivityNotFoundException e) {
            pendingCallback = null;
            pendingOwner = null;
            prefs(activity, "dropbox").edit().remove("pendingState").remove("pendingVerifier").apply();
            fail(cb, "no_browser");
        }
    }

    static synchronized void detach(Object owner) {
        if (pendingOwner != owner) return;
        pendingOwner = null;
        pendingCallback = null;
    }

    static synchronized void appResumed() {
        if (pendingCallback == null || redirectArrived) return;
        Callback cb = pendingCallback;
        pendingCallback = null;
        pendingOwner = null;
        fail(cb, "canceled");
    }

    /** The browser came back to DROPBOX_REDIRECT. Anyone can send this: checked by state. */
    static void onDropboxRedirect(Context ctx, Uri u) {
        Callback cb;
        String verifier;
        long started;
        synchronized (Cloud.class) {
            SharedPreferences sp = prefs(ctx, "dropbox");
            String state = sp.getString("pendingState", null);
            verifier = sp.getString("pendingVerifier", null);
            if (state == null || verifier == null || u == null || !state.equals(u.getQueryParameter("state"))) return;
            sp.edit().remove("pendingState").remove("pendingVerifier").apply();
            redirectArrived = true;
            cb = pendingCallback;
            pendingCallback = null;
            pendingOwner = null;
            started = gens[0];
        }
        String code = u.getQueryParameter("code");
        String error = u.getQueryParameter("error");
        if (code == null || code.isEmpty()) {
            fail(cb, "access_denied".equals(error) ? "canceled" : "failed");
            return;
        }
        Context app = ctx.getApplicationContext();
        exec("dropbox").execute(() -> {
            try {
                JSONObject tok = dbxToken(app, "grant_type=authorization_code&code=" + enc(code)
                        + "&redirect_uri=" + enc(DROPBOX_REDIRECT) + "&code_verifier=" + enc(verifier));
                String at = tok.getString("access_token");
                String rt = tok.optString("refresh_token", "");
                if (rt.isEmpty()) throw new IOException("no refresh token");
                JSONObject me = getJson(dbxPost(at, DBX_API + "users/get_current_account", "null"));
                String email = me.optString("email", "");
                JSONObject nm = me.optJSONObject("name");
                String name = nm == null ? "" : nm.optString("display_name", "");
                String sealed = seal("dropbox", rt);
                synchronized (Cloud.class) {
                    if (gens[0] != started) { fail(cb, "canceled"); return; }
                    prefs(app, "dropbox").edit().putString("secret", sealed).putString("name", name)
                            .putString("email", email).putBoolean("reauth", false).apply();
                    dbxAccess = at;
                    dbxUntil = System.currentTimeMillis() + tok.optLong("expires_in", 14400) * 1000L;
                }
                JSONObject r = new JSONObject();
                r.put("ok", true);
                r.put("name", name);
                r.put("email", email);
                if (cb != null) cb.done(r);
                else if (listener != null) listener.accountChanged("dropbox");
            } catch (IOException e) {
                fail(cb, e instanceof HttpError ? "failed" : "network_error");
            } catch (Exception e) {
                fail(cb, "failed");
            }
        });
    }

    /** Forget the cloud on this phone. Dropbox also revokes the token (best effort). */
    static void signOut(Context ctx, String cloud) {
        if (!known(cloud)) return;
        Context app = ctx.getApplicationContext();
        String revoke = null;
        String refresh = null;
        if ("dropbox".equals(cloud)) {
            // Taken before the key goes: without a working access token, one is made from it to revoke.
            try {
                String sealed = prefs(app, cloud).getString("secret", null);
                if (sealed != null) refresh = open(cloud, sealed);
            } catch (Exception ignored) {
                // key already gone
            }
        }
        synchronized (Cloud.class) {
            gens[slot(cloud)]++;
            if ("dropbox".equals(cloud)) {
                revoke = dbxAccess;
                dbxAccess = null;
                dbxUntil = 0;
            }
            prefs(app, cloud).edit().clear().apply();
            try {
                KeyStore ks = KeyStore.getInstance("AndroidKeyStore");
                ks.load(null);
                ks.deleteEntry("cloud-" + cloud);
            } catch (Exception ignored) {
                // no key yet
            }
        }
        if (revoke != null || refresh != null) {
            String t = revoke;
            String rt = refresh;
            exec(cloud).execute(() -> {
                try {
                    String access = t;
                    if (access == null) access = dbxToken(app, "grant_type=refresh_token&refresh_token=" + enc(rt)).getString("access_token");
                    HttpURLConnection c = dbxPost(access, DBX_API + "auth/token/revoke", "null");
                    c.getResponseCode();
                    c.disconnect();
                } catch (Exception ignored) {
                    // offline: the app stays listed under Dropbox's connected apps (the policy says so)
                }
            });
        }
    }

    // ------------------------------------------------------------------ secrets and tokens

    private static final Object REFRESH = new Object();
    private static String dbxAccess;
    private static long dbxUntil;

    /** The stored secret, or null when the user must connect again. */
    private static String secret(Context ctx, String cloud) throws IOException {
        SharedPreferences sp = prefs(ctx, cloud);
        String sealed;
        long started;
        synchronized (Cloud.class) {
            sealed = sp.getString("secret", null);
            started = gens[slot(cloud)];
        }
        if (sealed == null) return null;
        try {
            return open(cloud, sealed);
        } catch (AEADBadTagException | UnrecoverableKeyException | KeyPermanentlyInvalidatedException | IllegalArgumentException e) {
            lost(ctx, cloud, started);
            return null;
        } catch (Exception e) {
            throw new IOException("keystore busy");
        }
    }

    private static synchronized void lost(Context ctx, String cloud, long started) {
        if (gens[slot(cloud)] != started) return;
        prefs(ctx, cloud).edit().remove("secret").putBoolean("reauth", true).apply();
        if ("dropbox".equals(cloud)) { dbxAccess = null; dbxUntil = 0; }
    }

    /** A working Dropbox access token, or null (connect again). Blocks: not on the UI thread. */
    private static String dropboxToken(Context ctx) throws IOException {
        synchronized (REFRESH) {
            long started;
            synchronized (Cloud.class) {
                if (dbxAccess != null && dbxUntil - System.currentTimeMillis() > 120_000) return dbxAccess;
                started = gens[0];
            }
            String rt = secret(ctx, "dropbox");
            if (rt == null) return null;
            JSONObject tok;
            try {
                tok = dbxToken(ctx, "grant_type=refresh_token&refresh_token=" + enc(rt));
            } catch (HttpError e) {
                if (e.code == 400 || e.code == 401) { lost(ctx, "dropbox", started); return null; }
                throw e;
            }
            try {
                String at = tok.getString("access_token");
                synchronized (Cloud.class) {
                    if (gens[0] != started) return null;
                    dbxAccess = at;
                    dbxUntil = System.currentTimeMillis() + tok.optLong("expires_in", 14400) * 1000L;
                    return at;
                }
            } catch (Exception e) {
                throw new IOException("token answer");
            }
        }
    }

    private static synchronized void dropAccess(String token) {
        if (token != null && token.equals(dbxAccess)) { dbxAccess = null; dbxUntil = 0; }
    }

    private static JSONObject dbxToken(Context ctx, String body) throws IOException {
        HttpURLConnection c = (HttpURLConnection) new URL("https://api.dropboxapi.com/oauth2/token").openConnection();
        try {
            c.setConnectTimeout(20_000);
            c.setReadTimeout(30_000);
            c.setInstanceFollowRedirects(false);
            c.setRequestMethod("POST");
            c.setDoOutput(true);
            c.setRequestProperty("Content-Type", "application/x-www-form-urlencoded");
            byte[] data = ("client_id=" + enc(ctx.getString(R.string.dropbox_app_key).trim()) + "&" + body).getBytes(StandardCharsets.UTF_8);
            try (OutputStream out = c.getOutputStream()) { out.write(data); }
            int code = c.getResponseCode();
            if (code != 200) throw new HttpError(code);
            try (InputStream in = c.getInputStream()) { return new JSONObject(new String(readAll(in, 1 << 20), StandardCharsets.UTF_8)); }
        } catch (IOException e) {
            throw e;
        } catch (Exception e) {
            throw new IOException("token answer");
        } finally {
            c.disconnect();
        }
    }

    // ------------------------------------------------------------------ reading

    /**
     * One read operation for the page, answered at cb with {data} or {error, status}.
     * dropbox: list_folder, list_folder_continue, latest_cursor, get_metadata, search (args = the
     * Dropbox call's JSON). mybox: list {id?, cursor?}, info {id}. webdav: list {path}.
     */
    static void call(Context ctx, String cloud, String op, String json, Callback cb) {
        Context app = ctx.getApplicationContext();
        exec(cloud).execute(() -> {
            try {
                JSONObject args = new JSONObject(json == null || json.isEmpty() ? "{}" : json);
                Object data = run(app, cloud, op, args, false);
                JSONObject r = new JSONObject();
                r.put("data", data);
                cb.done(r);
            } catch (HttpError e) {
                try {
                    JSONObject r = new JSONObject();
                    r.put("error", e.code == 401 ? "reauth" : "http");
                    r.put("status", e.code);
                    if (e.detail != null) r.put("detail", e.detail);
                    cb.done(r);
                } catch (Exception ignored) {
                    // put never throws here
                }
            } catch (IOException e) {
                fail(cb, "network_error");
            } catch (Exception e) {
                fail(cb, "failed");
            }
        });
    }

    private static Object run(Context ctx, String cloud, String op, JSONObject args, boolean retried) throws Exception {
        if ("dropbox".equals(cloud)) {
            String path;
            switch (op) {
                case "list_folder": path = "files/list_folder"; break;
                case "list_folder_continue": path = "files/list_folder/continue"; break;
                case "latest_cursor": path = "files/list_folder/get_latest_cursor"; break;
                case "get_metadata": path = "files/get_metadata"; break;
                case "search": path = "files/search_v2"; break;
                default: throw new HttpError(400);
            }
            String token = dropboxToken(ctx);
            if (token == null) throw new HttpError(401);
            HttpURLConnection c = dbxPost(token, DBX_API + path, args.toString());
            try {
                return getJson(c);
            } catch (HttpError e) {
                if (e.code == 401 && !retried) { dropAccess(token); return run(ctx, cloud, op, args, true); }
                throw e;
            }
        }
        if ("mybox".equals(cloud)) {
            String token = secret(ctx, "mybox");
            if (token == null) throw new HttpError(401);
            String url;
            if ("list".equals(op)) {
                String id = args.optString("id", "");
                if (!id.isEmpty() && !MB_ID.matcher(id).matches()) throw new HttpError(400);
                url = MYBOX + (id.isEmpty() ? "/drive/resources" : "/drive/folders/" + mbSeg(id) + "/resources") + "?count=1000";
                String cursor = args.optString("cursor", "");
                if (!cursor.isEmpty()) url += "&cursor=" + enc(cursor);
            } else if ("info".equals(op)) {
                String id = args.optString("id", "");
                if (!MB_ID.matcher(id).matches()) throw new HttpError(400);
                url = MYBOX + "/drive/resources/" + mbSeg(id);
            } else {
                throw new HttpError(400);
            }
            try {
                return getJson(myboxOpen(token, url));
            } catch (HttpError e) {
                if (e.code == 401) lost(ctx, "mybox", currentGen("mybox")); // expired or deleted token: make a new one
                throw e;
            }
        }
        if ("webdav".equals(cloud)) {
            if (!"list".equals(op)) throw new HttpError(400);
            String s = secret(ctx, "webdav");
            if (s == null) throw new HttpError(401);
            return davList(new JSONObject(s), args.optString("path", ""), false);
        }
        throw new HttpError(400);
    }

    private static synchronized long currentGen(String cloud) {
        return gens[slot(cloud)];
    }

    /** A file's content for the page (MainActivity's /cloud route). */
    static HttpURLConnection openContent(Context ctx, String cloud, String id) throws IOException {
        if ("dropbox".equals(cloud)) {
            if (id == null || !DBX_ID.matcher(id).matches()) throw new IOException("bad id");
            for (int attempt = 0; attempt < 2; attempt++) {
                String token = dropboxToken(ctx);
                if (token == null) throw new HttpError(401);
                HttpURLConnection c = (HttpURLConnection) new URL(DBX_CONTENT).openConnection();
                c.setConnectTimeout(20_000);
                c.setReadTimeout(60_000);
                c.setInstanceFollowRedirects(false);
                c.setRequestMethod("POST");
                c.setRequestProperty("Authorization", "Bearer " + token);
                c.setRequestProperty("Dropbox-API-Arg", "{\"path\":\"" + id + "\"}");
                c.setRequestProperty("Content-Type", "application/octet-stream"); // Dropbox refuses the form default
                c.setDoOutput(true);
                c.setFixedLengthStreamingMode(0);
                c.getOutputStream().close();
                int code = c.getResponseCode();
                if (code == 200) return c;
                c.disconnect();
                if (code == 401) { dropAccess(token); continue; }
                throw new HttpError(code == 409 ? 404 : code);
            }
            throw new HttpError(401);
        }
        if ("mybox".equals(cloud)) {
            if (id == null || !MB_ID.matcher(id).matches()) throw new IOException("bad id");
            String token = secret(ctx, "mybox");
            if (token == null) throw new HttpError(401);
            JSONObject ticket;
            try {
                ticket = getJson(myboxOpen(token, MYBOX + "/drive/files/" + mbSeg(id) + "/download"));
            } catch (IOException e) {
                throw e;
            } catch (Exception e) {
                throw new IOException("ticket");
            }
            String url = ticket.optString("downloadUrl", "");
            // A signed, single-use address: the token is not sent there.
            return openPlain(url, null);
        }
        if ("webdav".equals(cloud)) {
            String s = secret(ctx, "webdav");
            if (s == null) throw new HttpError(401);
            try {
                JSONObject login = new JSONObject(s);
                return openPlain(davUrl(login.getString("url"), id), basic(login));
            } catch (IOException e) {
                throw e;
            } catch (Exception e) {
                throw new IOException("login");
            }
        }
        throw new IOException("unknown cloud");
    }

    /** An https URL's origin: its host and port (443 when it names none). */
    private static String origin(Uri u) {
        return String.valueOf(u.getHost()).toLowerCase(java.util.Locale.ROOT) + ":" + (u.getPort() == -1 ? 443 : u.getPort());
    }

    /**
     * GET over https, following up to 4 redirects to https. The login goes only to the origin the
     * user approved (same host and port): another port on the same host is another service.
     */
    private static HttpURLConnection openPlain(String url, String auth) throws IOException {
        String home = origin(Uri.parse(url));
        for (int hops = 0; hops < 5; hops++) {
            Uri u = Uri.parse(url);
            if (!"https".equals(u.getScheme()) || u.getHost() == null) throw new IOException("not https");
            HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
            c.setConnectTimeout(20_000);
            c.setReadTimeout(60_000);
            c.setInstanceFollowRedirects(false);
            if (auth != null && origin(u).equals(home)) c.setRequestProperty("Authorization", auth);
            int code = c.getResponseCode();
            if (code == 200) return c;
            String loc = code >= 300 && code < 400 ? c.getHeaderField("Location") : null;
            c.disconnect();
            if (loc == null) throw new HttpError(code);
            url = new URL(new URL(url), loc).toString();
        }
        throw new IOException("too many redirects");
    }

    // ------------------------------------------------------------------ Dropbox / MYBOX plumbing

    private static HttpURLConnection dbxPost(String token, String url, String body) throws IOException {
        HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
        c.setConnectTimeout(20_000);
        c.setReadTimeout(60_000);
        c.setInstanceFollowRedirects(false);
        c.setRequestMethod("POST");
        c.setRequestProperty("Authorization", "Bearer " + token);
        c.setRequestProperty("Content-Type", "application/json");
        c.setDoOutput(true);
        try (OutputStream out = c.getOutputStream()) { out.write(body.getBytes(StandardCharsets.UTF_8)); }
        return c;
    }

    private static long myboxLast;
    private static final Object MYBOX_PACE = new Object();

    /** MYBOX allows about 60 calls a minute: at most one a second from here. */
    private static HttpURLConnection myboxOpen(String token, String url) throws IOException {
        synchronized (MYBOX_PACE) {
            for (long w; (w = myboxLast + 1050 - System.currentTimeMillis()) > 0; ) {
                try { MYBOX_PACE.wait(w); } catch (InterruptedException e) { Thread.currentThread().interrupt(); break; }
            }
            myboxLast = System.currentTimeMillis();
        }
        HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
        c.setConnectTimeout(20_000);
        c.setReadTimeout(60_000);
        c.setInstanceFollowRedirects(false);
        c.setRequestProperty("Authorization", "Bearer " + token);
        c.setRequestProperty("Accept", "application/json");
        return c;
    }

    private static JSONObject getJson(HttpURLConnection c) throws Exception {
        try {
            int code = c.getResponseCode();
            if (code != 200) {
                String detail = null;
                try (InputStream in = c.getErrorStream()) {
                    if (in != null) detail = new String(readAll(in, 4096), StandardCharsets.UTF_8);
                } catch (Exception ignored) {
                    // no body
                }
                throw new HttpError(code, detail);
            }
            try (InputStream in = c.getInputStream()) { return new JSONObject(new String(readAll(in, 32 << 20), StandardCharsets.UTF_8)); }
        } finally {
            c.disconnect();
        }
    }

    // ------------------------------------------------------------------ WebDAV

    /** The server address as given, normalized (https only, ends with /), or null. */
    private static String davBase(String raw) {
        String s = raw.trim();
        if (!s.matches("(?i)https://[^\\s]{3,500}")) return null;
        Uri u = Uri.parse(s);
        if (u.getHost() == null || u.getHost().isEmpty() || u.getUserInfo() != null || u.getQuery() != null || u.getFragment() != null) return null;
        s = "https://" + s.substring("https://".length()); // the scheme in lower case (downloads check it)
        return s.endsWith("/") ? s : s + "/";
    }

    /** base + a path below it ("a/b.pdf"), each part encoded; no "..". */
    private static String davUrl(String base, String path) throws IOException {
        StringBuilder b = new StringBuilder(base);
        if (path != null && !path.isEmpty()) {
            String p = path.startsWith("/") ? path.substring(1) : path;
            String[] parts = p.split("/", -1);
            for (int i = 0; i < parts.length; i++) {
                String seg = parts[i];
                if (seg.isEmpty() && i == parts.length - 1) { b.append(""); continue; } // trailing slash
                if (seg.isEmpty() || seg.equals(".") || seg.equals("..")) throw new IOException("bad path");
                b.append(URLEncoder.encode(seg, "UTF-8").replace("+", "%20"));
                if (i < parts.length - 1) b.append('/');
            }
        }
        return b.toString();
    }

    private static String basic(JSONObject login) {
        String up = login.optString("user") + ":" + login.optString("pass");
        return "Basic " + Base64.encodeToString(up.getBytes(StandardCharsets.UTF_8), Base64.NO_WRAP);
    }

    /**
     * The folder's entries: [{path, name, dir, size, modified, etag}], paths relative to the base
     * (folders end with /). self: the folder itself only (Depth 0).
     */
    private static JSONArray davList(JSONObject login, String path, boolean self) throws Exception {
        String base = login.getString("url");
        String url = davUrl(base, path == null || path.isEmpty() ? "" : (path.endsWith("/") ? path : path + "/"));
        byte[] body = ("<?xml version=\"1.0\" encoding=\"utf-8\"?><d:propfind xmlns:d=\"DAV:\"><d:prop>"
                + "<d:resourcetype/><d:getcontentlength/><d:getlastmodified/><d:getetag/><d:displayname/>"
                + "</d:prop></d:propfind>").getBytes(StandardCharsets.UTF_8);
        // (HttpURLConnection can't send PROPFIND; OkHttp can.)
        okhttp3.Request req = new okhttp3.Request.Builder()
                .url(url)
                .header("Authorization", basic(login))
                .header("Depth", self ? "0" : "1")
                .method("PROPFIND", okhttp3.RequestBody.create(body, okhttp3.MediaType.parse("application/xml; charset=utf-8")))
                .build();
        try (okhttp3.Response r = DAV.newCall(req).execute()) {
            if (r.code() != 207) throw new HttpError(r.code());
            okhttp3.ResponseBody b = r.body();
            if (b == null) throw new IOException("empty");
            byte[] xml;
            try (InputStream in = b.byteStream()) {
                xml = readAll(in, 16 << 20); // a listing is never this big
            }
            // No document type declarations (entities could blow a small answer up).
            String head = new String(xml, 0, Math.min(xml.length, 4096), StandardCharsets.ISO_8859_1).toUpperCase(Locale.ROOT);
            if (head.contains("<!DOCTYPE") || head.contains("<!ENTITY")) throw new IOException("doctype");
            return parseMultistatus(new java.io.ByteArrayInputStream(xml), Uri.parse(base).getEncodedPath(), path);
        }
    }

    private static final okhttp3.OkHttpClient DAV = new okhttp3.OkHttpClient.Builder()
            .followRedirects(false)
            .followSslRedirects(false)
            .connectTimeout(20, java.util.concurrent.TimeUnit.SECONDS)
            .readTimeout(60, java.util.concurrent.TimeUnit.SECONDS)
            .callTimeout(3, java.util.concurrent.TimeUnit.MINUTES)
            .build();

    /**
     * The entries of a PROPFIND answer. Each <response> may hold several <propstat>s: properties
     * come only from the ones whose status is 2xx (servers list the properties they don't have
     * under a 404). Paths are compared decoded, since servers encode them their own way.
     */
    private static JSONArray parseMultistatus(InputStream in, String basePath, String requested) throws Exception {
        XmlPullParser p = Xml.newPullParser();
        p.setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, true);
        p.setInput(in, null);
        String base = decodePath(basePath);
        if (base == null) base = "/";
        if (!base.endsWith("/")) base += "/";
        String want = trimSlash(requested == null ? "" : requested);
        JSONArray out = new JSONArray();
        String href = null;
        String respStatus = null;
        // the propstat being read, and the properties kept from 2xx ones
        String stStatus = null;
        boolean stDir = false;
        String stName = null, stModified = null, stEtag = null;
        long stSize = -1;
        boolean dir = false;
        String name = null, modified = null, etag = null;
        long size = -1;
        boolean inPropstat = false;
        StringBuilder text = new StringBuilder();
        for (int ev = p.getEventType(); ev != XmlPullParser.END_DOCUMENT; ev = p.next()) {
            String ns = p.getNamespace();
            String tag = p.getName();
            if (ev == XmlPullParser.START_TAG && "DAV:".equals(ns)) {
                text.setLength(0);
                if ("response".equals(tag)) {
                    href = null; respStatus = null; dir = false; name = null; modified = null; etag = null; size = -1;
                } else if ("propstat".equals(tag)) {
                    inPropstat = true;
                    stStatus = null; stDir = false; stName = null; stModified = null; stEtag = null; stSize = -1;
                } else if ("collection".equals(tag) && inPropstat) {
                    stDir = true;
                }
            } else if (ev == XmlPullParser.TEXT) {
                if (text.length() < 8192) text.append(p.getText());
            } else if (ev == XmlPullParser.END_TAG && "DAV:".equals(ns)) {
                String t = text.toString().trim();
                switch (tag) {
                    case "href": if (href == null) href = t; break;
                    case "displayname": if (inPropstat) stName = t; break;
                    case "getlastmodified": if (inPropstat) stModified = t; break;
                    case "getetag": if (inPropstat) stEtag = t; break;
                    case "getcontentlength":
                        if (inPropstat) { try { stSize = Long.parseLong(t); } catch (NumberFormatException ignored) { stSize = -1; } }
                        break;
                    case "status": if (inPropstat) stStatus = t; else respStatus = t; break;
                    case "propstat":
                        inPropstat = false;
                        if (stStatus != null && stStatus.matches("(?s).*\\s2\\d\\d(\\s.*)?")) {
                            if (stDir) dir = true;
                            if (stName != null && !stName.isEmpty()) name = stName;
                            if (stModified != null && !stModified.isEmpty()) modified = stModified;
                            if (stEtag != null && !stEtag.isEmpty()) etag = stEtag;
                            if (stSize >= 0) size = stSize;
                        }
                        break;
                    case "response":
                        if (href != null && (respStatus == null || respStatus.matches("(?s).*\\s2\\d\\d(\\s.*)?"))) {
                            JSONObject o = entry(href, base, want, dir, name, modified, etag, size);
                            if (o != null) {
                                out.put(o);
                                // (past the limit: say the listing is incomplete, so the notes not
                                // seen aren't taken for deleted ones)
                                if (out.length() > 20000) {
                                    out.put(new JSONObject().put("more", true));
                                    return out;
                                }
                            }
                        }
                        break;
                    default: break;
                }
            }
        }
        return out;
    }

    /** One listing entry, its path relative to the base (folders end with /), or null to skip it. */
    private static JSONObject entry(String href, String base, String want, boolean dir, String name, String modified, String etag, long size) {
        try {
            String raw = href.matches("(?i)https?://.*") ? Uri.parse(href).getEncodedPath() : href;
            String path = decodePath(raw);
            if (path == null || !path.startsWith(base)) return null; // outside the folder that was given
            String rel = trimSlash(path.substring(base.length()));
            for (String seg : rel.split("/")) if (seg.equals("..") || seg.equals(".")) return null;
            boolean self = rel.equals(want);
            String last = rel.contains("/") ? rel.substring(rel.lastIndexOf('/') + 1) : rel;
            JSONObject o = new JSONObject();
            o.put("path", rel + (dir && !rel.isEmpty() ? "/" : ""));
            o.put("name", name != null && !name.isEmpty() ? name : last);
            o.put("dir", dir);
            o.put("self", self);
            if (size >= 0) o.put("size", size);
            if (modified != null) o.put("modified", modified);
            if (etag != null) o.put("etag", etag);
            return o;
        } catch (Exception e) {
            return null; // a name the server didn't encode right: skip that one
        }
    }

    /** A URL path decoded (%XX only; "+" is a plus in paths). */
    private static String decodePath(String p) {
        if (p == null) return null;
        try {
            return URLDecoder.decode(p.replace("+", "%2B"), "UTF-8");
        } catch (Exception e) {
            return null;
        }
    }

    private static String trimSlash(String s) {
        String r = s;
        while (r.startsWith("/")) r = r.substring(1);
        while (r.endsWith("/")) r = r.substring(0, r.length() - 1);
        return r;
    }

    // ------------------------------------------------------------------ helpers

    static final class HttpError extends IOException {
        final int code;
        final String detail;
        HttpError(int code) { this(code, null); }
        HttpError(int code, String detail) { super("HTTP " + code); this.code = code; this.detail = detail; }
    }

    private static void fail(Callback cb, String error) {
        if (cb == null) return;
        try {
            JSONObject r = new JSONObject();
            r.put("error", error);
            cb.done(r);
        } catch (Exception ignored) {
            // put with a String key never throws here
        }
    }

    private static String random(int bytes) {
        byte[] b = new byte[bytes];
        new SecureRandom().nextBytes(b);
        return Base64.encodeToString(b, Base64.URL_SAFE | Base64.NO_WRAP | Base64.NO_PADDING);
    }

    private static String enc(String s) {
        try {
            return URLEncoder.encode(s, "UTF-8");
        } catch (Exception e) {
            return "";
        }
    }

    private static byte[] readAll(InputStream in, int max) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buf = new byte[8192];
        int n;
        while ((n = in.read(buf)) > 0) {
            out.write(buf, 0, n);
            if (out.size() > max) throw new IOException("too large");
        }
        return out.toByteArray();
    }

    private static SecretKey key(String cloud) throws Exception {
        String alias = "cloud-" + cloud;
        KeyStore ks = KeyStore.getInstance("AndroidKeyStore");
        ks.load(null);
        KeyStore.Entry e = ks.getEntry(alias, null);
        if (e instanceof KeyStore.SecretKeyEntry) return ((KeyStore.SecretKeyEntry) e).getSecretKey();
        KeyGenerator kg = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
        kg.init(new KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build());
        return kg.generateKey();
    }

    private static String seal(String cloud, String plain) throws Exception {
        Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.ENCRYPT_MODE, key(cloud));
        byte[] ct = c.doFinal(plain.getBytes(StandardCharsets.UTF_8));
        return Base64.encodeToString(c.getIV(), Base64.NO_WRAP) + ":" + Base64.encodeToString(ct, Base64.NO_WRAP);
    }

    private static String open(String cloud, String sealed) throws Exception {
        int i = sealed.indexOf(':');
        if (i < 0) throw new IllegalArgumentException();
        Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.DECRYPT_MODE, key(cloud), new GCMParameterSpec(128, Base64.decode(sealed.substring(0, i), Base64.NO_WRAP)));
        return new String(c.doFinal(Base64.decode(sealed.substring(i + 1), Base64.NO_WRAP)), StandardCharsets.UTF_8);
    }

    static String lower(String s) {
        return s == null ? "" : s.toLowerCase(Locale.ROOT);
    }
}
