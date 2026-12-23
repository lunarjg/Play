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

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.security.UnrecoverableKeyException;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.function.BooleanSupplier;
import java.util.regex.Pattern;

import javax.crypto.AEADBadTagException;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/**
 * Microsoft OneDrive, read only. Sign-in is the OAuth 2.0 authorization code flow with PKCE in
 * the browser (a Custom Tab); the answer comes back to OneDriveAuthActivity through our own URL
 * scheme. The refresh token never reaches the page: it is kept here, encrypted with a key from
 * the Android Keystore. The page asks for short-lived access tokens (msToken) to read the
 * Microsoft Graph API, and downloads go through MainActivity's /od route.
 */
final class OneDrive {
    private OneDrive() {}

    static final String REDIRECT = "io.github.lunarjg.noteviewer://onedrive/auth";
    private static final String AUTHORITY = "https://login.microsoftonline.com/common/oauth2/v2.0/";
    static final String GRAPH = "https://graph.microsoft.com/v1.0";
    /** Read-only access to the user's files, their name and e-mail, and staying signed in. */
    private static final String SCOPES = "https://graph.microsoft.com/Files.Read https://graph.microsoft.com/User.Read offline_access";
    private static final String KEY_ALIAS = "onedrive-token";
    /** What an item id from Graph looks like (personal "ABC!123", work "01ABC…"). */
    static final Pattern ITEM_ID = Pattern.compile("[A-Za-z0-9!_-][A-Za-z0-9!._-]{0,199}");

    static final ExecutorService EXEC = Executors.newSingleThreadExecutor();

    interface Callback { void done(JSONObject result); }
    /** Told when the account changes without a page call waiting (sign-in finished after a restart). */
    interface Listener { void accountChanged(); }

    private static Callback pendingCallback;
    private static Object pendingOwner; // the activity that asked: its page gets the answer
    private static boolean redirectArrived;
    static volatile Listener listener;

    // In memory only: the access token and until when it works.
    private static String access;
    private static long accessUntil;
    /** Bumped on sign-out: an answer that arrives later is dropped. */
    private static long gen;

    static String clientId(Context ctx) {
        return ctx.getString(R.string.ms_client_id).trim();
    }

    static boolean available(Context ctx) {
        return !clientId(ctx).isEmpty();
    }

    private static SharedPreferences prefs(Context ctx) {
        return ctx.getApplicationContext().getSharedPreferences("onedrive", Context.MODE_PRIVATE);
    }

    /** {name, email, reauth} of the signed-in account, or null. */
    static synchronized JSONObject account(Context ctx) {
        SharedPreferences sp = prefs(ctx);
        if (!sp.contains("rt") && !sp.getBoolean("reauth", false)) return null;
        try {
            JSONObject o = new JSONObject();
            o.put("name", sp.getString("name", ""));
            o.put("email", sp.getString("email", ""));
            o.put("reauth", sp.getBoolean("reauth", false) || !sp.contains("rt"));
            return o;
        } catch (Exception e) {
            return null;
        }
    }

    // ------------------------------------------------------------------ sign-in

    /** Open Microsoft's sign-in page. The result arrives at cb (also "canceled"). */
    static synchronized void signIn(Activity activity, Callback cb) {
        pendingOwner = activity;
        if (!available(activity)) { fail(cb, "not_configured"); return; }
        if (pendingCallback != null) fail(pendingCallback, "canceled"); // an older attempt left open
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
        // Kept on disk too: Android may close the app while the browser is open.
        prefs(activity).edit().putString("pendingState", state).putString("pendingVerifier", verifier).apply();
        pendingCallback = cb;
        redirectArrived = false;
        Uri u = Uri.parse(AUTHORITY + "authorize").buildUpon()
                .appendQueryParameter("client_id", clientId(activity))
                .appendQueryParameter("response_type", "code")
                .appendQueryParameter("redirect_uri", REDIRECT)
                .appendQueryParameter("response_mode", "query")
                .appendQueryParameter("scope", SCOPES)
                .appendQueryParameter("state", state)
                .appendQueryParameter("code_challenge", challenge)
                .appendQueryParameter("code_challenge_method", "S256")
                .appendQueryParameter("prompt", "select_account")
                .build();
        Intent i = new Intent(Intent.ACTION_VIEW, u);
        i.addCategory(Intent.CATEGORY_BROWSABLE); // only to apps that are browsers
        // A Custom Tab when the browser has them (Chrome and most others): the sign-in page is
        // the browser's own, shown over the app.
        Bundle extras = new Bundle();
        extras.putBinder("android.support.customtabs.extra.SESSION", null);
        i.putExtras(extras);
        try {
            activity.startActivity(i);
        } catch (ActivityNotFoundException e) {
            pendingCallback = null;
            prefs(activity).edit().remove("pendingState").remove("pendingVerifier").apply();
            fail(cb, "no_browser");
        }
    }

    /**
     * The activity that asked is going away (rotated into a new one, dark mode switched): the
     * answer then goes to the listener, i.e. the new page.
     */
    static synchronized void detach(Object owner) {
        if (pendingOwner != owner) return;
        pendingOwner = null;
        pendingCallback = null;
    }

    /** The app came back to the front: without an answer from the browser, sign-in was closed. */
    static synchronized void appResumed() {
        if (pendingCallback == null || redirectArrived) return;
        Callback cb = pendingCallback;
        pendingCallback = null;
        fail(cb, "canceled");
    }

    /** The browser came back to REDIRECT (OneDriveAuthActivity). Anyone can send this: checked by state. */
    static void onRedirect(Context ctx, Uri u) {
        Callback cb;
        String verifier;
        synchronized (OneDrive.class) {
            SharedPreferences sp = prefs(ctx);
            String state = sp.getString("pendingState", null);
            verifier = sp.getString("pendingVerifier", null);
            if (state == null || verifier == null || u == null || !state.equals(u.getQueryParameter("state"))) return;
            sp.edit().remove("pendingState").remove("pendingVerifier").apply();
            redirectArrived = true;
            cb = pendingCallback;
            pendingCallback = null;
        }
        String code = u.getQueryParameter("code");
        String error = u.getQueryParameter("error");
        if (code == null || code.isEmpty()) {
            fail(cb, "access_denied".equals(error) ? "canceled" : (error == null ? "failed" : error));
            return;
        }
        Context app = ctx.getApplicationContext();
        long started;
        synchronized (OneDrive.class) { started = gen; }
        EXEC.execute(() -> {
            try {
                JSONObject tok = tokenRequest(app, "grant_type=authorization_code"
                        + "&code=" + enc(code)
                        + "&redirect_uri=" + enc(REDIRECT)
                        + "&code_verifier=" + enc(verifier));
                String at = tok.getString("access_token");
                String rt = tok.optString("refresh_token", "");
                if (rt.isEmpty()) throw new IOException("no refresh token");
                JSONObject me = getJson(at, GRAPH + "/me?$select=displayName,mail,userPrincipalName");
                String email = me.optString("mail", "");
                if (email.isEmpty() || "null".equals(email)) email = me.optString("userPrincipalName", "");
                String name = me.optString("displayName", "");
                synchronized (OneDrive.class) {
                    if (gen != started) { fail(cb, "canceled"); return; }
                    prefs(app).edit().putString("rt", seal(rt)).putString("name", name).putString("email", email)
                            .putBoolean("reauth", false).apply();
                    access = at;
                    accessUntil = System.currentTimeMillis() + tok.optLong("expires_in", 3600) * 1000L;
                }
                JSONObject r = new JSONObject();
                r.put("ok", true);
                r.put("name", name);
                r.put("email", email);
                if (cb != null) cb.done(r);
                else if (listener != null) listener.accountChanged();
            } catch (HttpError e) {
                fail(cb, "failed");
            } catch (IOException e) {
                fail(cb, "network_error");
            } catch (Exception e) {
                fail(cb, "failed");
            }
        });
    }

    /** Forget the account on this phone (Microsoft has no way to revoke the grant from the app). */
    static synchronized void signOut(Context ctx) {
        gen++;
        access = null;
        accessUntil = 0;
        prefs(ctx).edit().clear().apply();
        try {
            KeyStore ks = KeyStore.getInstance("AndroidKeyStore");
            ks.load(null);
            ks.deleteEntry(KEY_ALIAS);
        } catch (Exception ignored) {
            // no key yet
        }
    }

    // ------------------------------------------------------------------ tokens

    /** One renewal at a time; held without the class lock, so the screen never waits on the network. */
    private static final Object REFRESH = new Object();

    /** A working access token (renewed when needed), or null when the user must sign in again. Blocks: not on the UI thread. */
    static String accessToken(Context ctx) throws IOException {
        synchronized (REFRESH) {
            SharedPreferences sp = prefs(ctx);
            String sealed;
            long started;
            synchronized (OneDrive.class) {
                if (access != null && accessUntil - System.currentTimeMillis() > 120_000) return access;
                sealed = sp.getString("rt", null);
                started = gen;
            }
            if (sealed == null) return null;
            String rt;
            try {
                rt = open(sealed);
            } catch (AEADBadTagException | UnrecoverableKeyException | KeyPermanentlyInvalidatedException | IllegalArgumentException e) {
                lost(sp, started); // the key is gone or changed (e.g. the phone was restored): sign in again
                return null;
            } catch (Exception e) {
                throw new IOException("keystore busy"); // passes (e.g. just after a restart): next time
            }
            JSONObject tok;
            try {
                tok = tokenRequest(ctx, "grant_type=refresh_token&refresh_token=" + enc(rt));
            } catch (HttpError e) {
                if (e.code == 400 || e.code == 401) { // revoked, expired, password changed
                    lost(sp, started);
                    return null;
                }
                throw new IOException("token " + e.code);
            } catch (IOException e) {
                throw e;
            } catch (Exception e) {
                throw new IOException("token answer");
            }
            try {
                String at = tok.getString("access_token");
                String next = tok.optString("refresh_token", "");
                String sealedNext = !next.isEmpty() && !next.equals(rt) ? seal(next) : null;
                synchronized (OneDrive.class) {
                    if (gen != started) return null; // signed out meanwhile
                    access = at;
                    accessUntil = System.currentTimeMillis() + tok.optLong("expires_in", 3600) * 1000L;
                    if (sealedNext != null) sp.edit().putString("rt", sealedNext).apply();
                    return access;
                }
            } catch (Exception e) {
                throw new IOException("token answer");
            }
        }
    }

    private static synchronized void lost(SharedPreferences sp, long started) {
        if (gen != started) return;
        sp.edit().remove("rt").putBoolean("reauth", true).apply();
        access = null;
        accessUntil = 0;
    }

    /** The access token was refused: get a new one next time. */
    static synchronized void dropAccess(String token) {
        if (token != null && token.equals(access)) { access = null; accessUntil = 0; }
    }

    /** For the page: {token, expiresIn} or {error}. */
    static void tokenForPage(Context ctx, String refused, Callback cb) {
        Context app = ctx.getApplicationContext();
        EXEC.execute(() -> {
            try {
                if (refused != null && !refused.isEmpty()) dropAccess(refused); // Graph said no: a new one
                String t = accessToken(app);
                if (t == null) { fail(cb, "reauth"); return; }
                JSONObject r = new JSONObject();
                r.put("token", t);
                long left;
                synchronized (OneDrive.class) { left = (accessUntil - System.currentTimeMillis()) / 1000; }
                r.put("expiresIn", Math.max(60, left));
                cb.done(r);
            } catch (IOException e) {
                fail(cb, "network_error");
            } catch (Exception e) {
                fail(cb, "failed");
            }
        });
    }

    private static JSONObject tokenRequest(Context ctx, String body) throws Exception {
        HttpURLConnection c = (HttpURLConnection) new URL(AUTHORITY + "token").openConnection();
        try {
            c.setConnectTimeout(20_000);
            c.setReadTimeout(30_000);
            c.setInstanceFollowRedirects(false);
            c.setRequestMethod("POST");
            c.setDoOutput(true);
            c.setRequestProperty("Content-Type", "application/x-www-form-urlencoded");
            byte[] data = ("client_id=" + enc(clientId(ctx)) + "&scope=" + enc(SCOPES) + "&" + body).getBytes(StandardCharsets.UTF_8);
            try (OutputStream out = c.getOutputStream()) { out.write(data); }
            int code = c.getResponseCode();
            if (code != 200) throw new HttpError(code);
            try (InputStream in = c.getInputStream()) { return new JSONObject(new String(readAll(in, 1 << 20), StandardCharsets.UTF_8)); }
        } finally {
            c.disconnect();
        }
    }

    // ------------------------------------------------------------------ Graph

    static HttpURLConnection openGraph(String token, String url) throws IOException {
        if (!url.startsWith(GRAPH + "/")) throw new IOException("not Graph");
        HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
        c.setConnectTimeout(20_000);
        c.setReadTimeout(60_000);
        c.setInstanceFollowRedirects(false);
        c.setRequestProperty("Authorization", "Bearer " + token);
        return c;
    }

    static JSONObject getJson(String token, String url) throws Exception {
        HttpURLConnection c = openGraph(token, url);
        try {
            int code = c.getResponseCode();
            if (code != 200) throw new HttpError(code);
            try (InputStream in = c.getInputStream()) { return new JSONObject(new String(readAll(in, 16 << 20), StandardCharsets.UTF_8)); }
        } finally {
            c.disconnect();
        }
    }

    /**
     * A file's content: Graph answers with a redirect to a short-lived download address (on
     * Microsoft's storage, already signed). Only https, and the token goes to Graph only.
     */
    static HttpURLConnection openContent(Context ctx, String itemId) throws IOException {
        if (itemId == null || !ITEM_ID.matcher(itemId).matches()) throw new IOException("bad id");
        String url = GRAPH + "/me/drive/items/" + itemId + "/content";
        for (int attempt = 0; attempt < 2; attempt++) {
            String token = accessToken(ctx);
            if (token == null) throw new HttpError(401);
            HttpURLConnection c = openGraph(token, url);
            int code = c.getResponseCode();
            if (code == 401) { c.disconnect(); dropAccess(token); continue; }
            if (code == 200) return c;
            if (code != 302 && code != 301 && code != 303 && code != 307) { c.disconnect(); throw new HttpError(code); }
            String loc = c.getHeaderField("Location");
            c.disconnect();
            for (int hops = 0; hops < 4 && loc != null; hops++) {
                Uri u = Uri.parse(loc);
                if (!"https".equals(u.getScheme()) || u.getHost() == null) throw new IOException("bad redirect");
                HttpURLConnection d = (HttpURLConnection) new URL(loc).openConnection();
                d.setConnectTimeout(20_000);
                d.setReadTimeout(60_000);
                d.setInstanceFollowRedirects(false);
                int dc = d.getResponseCode();
                if (dc == 200) return d;
                loc = dc >= 300 && dc < 400 ? d.getHeaderField("Location") : null;
                d.disconnect();
                if (loc == null) throw new HttpError(dc);
            }
            throw new IOException("too many redirects");
        }
        throw new HttpError(401);
    }

    // ------------------------------------------------------------------ background check

    /**
     * New or changed PDFs in the chosen OneDrive folders since the last check (Graph's delta
     * list), added to `names`. cfg: {acct, folders: [item ids], known: [short hashes of
     * "id\nmodified" the app has]}. Returns whether something was found.
     */
    static boolean check(Context ctx, SharedPreferences sp, JSONObject cfg, List<String> names, BooleanSupplier stopped,
                         Object lock, BooleanSupplier configChanged) {
        JSONObject acc = account(ctx);
        if (acc == null || acc.optBoolean("reauth") || !acc.optString("email").equalsIgnoreCase(cfg.optString("acct"))) return false;
        Set<String> folders = new HashSet<>();
        JSONArray f = cfg.optJSONArray("folders");
        for (int i = 0; f != null && i < f.length(); i++) folders.add(f.optString(i));
        if (folders.isEmpty()) return false;
        Set<String> known = new HashSet<>();
        JSONArray k = cfg.optJSONArray("known");
        for (int i = 0; k != null && i < k.length(); i++) known.add(k.optString(i));
        Set<String> told = new LinkedHashSet<>(); // oldest first
        JSONArray tl = jsonArray(sp.getString("odTold", "[]"));
        for (int i = 0; i < tl.length(); i++) told.add(tl.optString(i));
        String token = null;
        try {
            token = accessToken(ctx);
            if (token == null) return false;
            String link = sp.getString("odLink", null);
            if (link == null || !link.startsWith(GRAPH + "/")) {
                // First run: changes are counted from now on.
                String latest = getJson(token, GRAPH + "/me/drive/root/delta?token=latest&$select=" + DELTA_SELECT).optString("@odata.deltaLink", "");
                if (latest.startsWith(GRAPH + "/")) save(sp, lock, configChanged, latest, null);
                return false;
            }
            JSONArray items = new JSONArray();
            String next = link;
            String newLink = null;
            int page = 0;
            for (; page < 20 && next != null; page++) {
                if (stopped.getAsBoolean()) return false; // the starting point stays for next time
                JSONObject r;
                try {
                    r = getJson(token, next);
                } catch (HttpError e) {
                    // Too old (410) or not valid any more: a new baseline next time.
                    if (e.code == 410 || e.code == 400 || e.code == 404) save(sp, lock, configChanged, null, null);
                    if (e.code == 401) dropAccess(token);
                    return false;
                }
                JSONArray v = r.optJSONArray("value");
                for (int i = 0; v != null && i < v.length(); i++) items.put(v.opt(i));
                String nl = r.optString("@odata.nextLink", "");
                String dl = r.optString("@odata.deltaLink", "");
                next = nl.startsWith(GRAPH + "/") ? nl : null;
                if (dl.startsWith(GRAPH + "/")) { newLink = dl; break; }
            }
            if (newLink == null) {
                // Very many changes: start again from now next time.
                if (next != null) save(sp, lock, configChanged, null, null);
                return false;
            }
            // Folders created below the chosen ones count too (their files may be in this list).
            boolean grew = true;
            while (grew) {
                grew = false;
                for (int i = 0; i < items.length(); i++) {
                    JSONObject it = items.optJSONObject(i);
                    if (it == null || !it.has("folder") || it.has("deleted")) continue;
                    String id = it.optString("id");
                    JSONObject p = it.optJSONObject("parentReference");
                    if (!folders.contains(id) && p != null && folders.contains(p.optString("id"))) { folders.add(id); grew = true; }
                }
            }
            List<String> found = new ArrayList<>();
            for (int i = 0; i < items.length(); i++) {
                JSONObject it = items.optJSONObject(i);
                if (it == null || !it.has("file") || it.has("deleted")) continue;
                String name = it.optString("name", "");
                if (!name.toLowerCase(Locale.ROOT).endsWith(".pdf")) continue;
                JSONObject p = it.optJSONObject("parentReference");
                if (p == null || !folders.contains(p.optString("id"))) continue;
                String h = GitHub.hash(it.optString("id") + "\n" + it.optString("lastModifiedDateTime"));
                if (known.contains(h) || told.contains(h)) continue;
                told.add(h);
                found.add(name.substring(0, name.length() - 4));
            }
            JSONArray keepTold = new JSONArray();
            int skip = Math.max(0, told.size() - 500); // the newest 500
            for (String h : told) { if (skip-- > 0) continue; keepTold.put(h); }
            // Settings changed or signed out meanwhile: nothing of this is kept or told.
            if (!save(sp, lock, configChanged, newLink, keepTold.toString())) return false;
            names.addAll(found);
            return !found.isEmpty();
        } catch (HttpError e) {
            if (e.code == 401 && token != null) dropAccess(token);
            return false;
        } catch (Exception e) {
            return false; // offline or a bad answer: next period
        }
    }

    /** Fields asked of the changes list: no more than the check needs. */
    static final String DELTA_SELECT = "id,name,file,folder,deleted,size,parentReference,lastModifiedDateTime";

    /** Store where the changes list stands (null: start again), unless the settings changed. */
    private static boolean save(SharedPreferences sp, Object lock, BooleanSupplier configChanged, String link, String told) {
        synchronized (lock) {
            if (configChanged.getAsBoolean()) return false;
            SharedPreferences.Editor e = sp.edit();
            if (link == null) e.remove("odLink"); else e.putString("odLink", link);
            if (told != null) e.putString("odTold", told);
            e.apply();
            return true;
        }
    }

    // ------------------------------------------------------------------ helpers

    static final class HttpError extends IOException {
        final int code;
        HttpError(int code) { super("HTTP " + code); this.code = code; }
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

    private static JSONArray jsonArray(String s) {
        try {
            return new JSONArray(s);
        } catch (Exception e) {
            return new JSONArray();
        }
    }

    private static SecretKey key() throws Exception {
        KeyStore ks = KeyStore.getInstance("AndroidKeyStore");
        ks.load(null);
        KeyStore.Entry e = ks.getEntry(KEY_ALIAS, null);
        if (e instanceof KeyStore.SecretKeyEntry) return ((KeyStore.SecretKeyEntry) e).getSecretKey();
        KeyGenerator kg = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
        kg.init(new KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build());
        return kg.generateKey();
    }

    private static String seal(String plain) throws Exception {
        Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.ENCRYPT_MODE, key());
        byte[] ct = c.doFinal(plain.getBytes(StandardCharsets.UTF_8));
        return Base64.encodeToString(c.getIV(), Base64.NO_WRAP) + ":" + Base64.encodeToString(ct, Base64.NO_WRAP);
    }

    private static String open(String sealed) throws Exception {
        int i = sealed.indexOf(':');
        if (i < 0) throw new IllegalArgumentException();
        Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.DECRYPT_MODE, key(), new GCMParameterSpec(128, Base64.decode(sealed.substring(0, i), Base64.NO_WRAP)));
        return new String(c.doFinal(Base64.decode(sealed.substring(i + 1), Base64.NO_WRAP)), StandardCharsets.UTF_8);
    }
}
