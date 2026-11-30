package io.github.lunarjg.noteviewer;

import android.Manifest;
import android.accounts.Account;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.os.Build;
import android.text.TextUtils;

import androidx.annotation.NonNull;
import androidx.work.Constraints;
import androidx.work.ExistingPeriodicWorkPolicy;
import androidx.work.NetworkType;
import androidx.work.PeriodicWorkRequest;
import androidx.work.WorkManager;
import androidx.work.Worker;
import androidx.work.WorkerParameters;

import com.google.android.gms.auth.GoogleAuthUtil;
import com.google.android.gms.auth.api.identity.AuthorizationRequest;
import com.google.android.gms.auth.api.identity.AuthorizationResult;
import com.google.android.gms.auth.api.identity.Identity;
import com.google.android.gms.common.api.Scope;
import com.google.android.gms.tasks.Tasks;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.TimeUnit;

/**
 * Background sync: about every 15 minutes (whenever Android lets it run) asks Google Drive what
 * changed since last time, downloads updated PDFs from the notes folder into app storage and
 * posts a notification. The page imports those files the next time the app opens. Public GitHub
 * repositories are checked too (see GitHub.check); the app downloads their files itself.
 */
public class SyncWorker extends Worker {
    static final String WORK_NAME = "drive-background-sync";
    private static final String PREFS = "background-sync";
    private static final String CHANNEL = "note-updates";
    private static final int NOTIFICATION_ID = 1001;
    private static final String API = "https://www.googleapis.com/drive/v3";
    private static final String SCOPE = "https://www.googleapis.com/auth/drive.readonly";
    private static final String FOLDER_MIME = "application/vnd.google-apps.folder";
    private static final int MAX_DOWNLOADS_PER_RUN = 25;
    private static final int MAX_CHANGES = 20_000;
    /** The page's settings version when this run started (see configure). */
    private long genAtStart;

    private boolean configChanged() {
        return prefs(getApplicationContext()).getLong("configGen", 0) != genAtStart;
    }
    private static final long MAX_FILE_BYTES = 80L * 1024 * 1024;

    public SyncWorker(@NonNull Context context, @NonNull WorkerParameters params) {
        super(context, params);
    }

    // ------------------------------------------------------------------ configuration (from the page)

    static SharedPreferences prefs(Context ctx) {
        return ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    /**
     * Store the page's settings and schedule (or cancel) the periodic check. Each entry of
     * "accounts" is {acct (e-mail, "" = Play services' default), roots, folderIds}: the note
     * folders of that Google account and the folders below them the page knows of. "github" lists
     * the GitHub repositories (see GitHub.check).
     */
    static void configure(Context ctx, JSONObject cfg) {
        synchronized (LOCK) {
            configureLocked(ctx, cfg);
        }
    }

    /** Guards the stored settings shared by the page (configure) and the worker. */
    private static final Object LOCK = new Object();
    /** In "tree": a folder that left the notes folders (moved out or trashed). */
    private static final String OUT = "";

    private static void configureLocked(Context ctx, JSONObject cfg) {
        SharedPreferences sp = prefs(ctx);
        // Disconnected from Google: drop what was fetched first (GitHub checks may go on).
        if (cfg.optBoolean("clear", false)) clearAll(ctx);
        JSONArray accounts = cfg.optJSONArray("accounts");
        if (accounts == null) accounts = new JSONArray();
        JSONArray github = cfg.optJSONArray("github");
        if (github == null) github = new JSONArray();
        JSONObject onedrive = cfg.optJSONObject("onedrive");
        boolean enabled = cfg.optBoolean("enabled", false) && (accounts.length() > 0 || github.length() > 0 || onedrive != null);
        boolean wifiOnly = cfg.optBoolean("syncWifiOnly", false);

        // An account whose note folders changed starts a new baseline; one no longer listed is forgotten.
        JSONObject tokens = json(sp.getString("pageTokens", "{}"));
        JSONObject oldRoots = json(sp.getString("roots", "{}"));
        JSONObject oldTree = json(sp.getString("tree", "{}"));
        JSONObject roots = new JSONObject();
        JSONObject keep = new JSONObject();
        JSONObject keepTree = new JSONObject(); // folders learnt from changes, only while the roots stay
        for (int i = 0; i < accounts.length(); i++) {
            try {
                JSONObject a = accounts.optJSONObject(i);
                if (a == null) continue;
                String acct = a.optString("acct", "");
                JSONArray r = a.optJSONArray("roots");
                String sig = r != null ? r.toString() : "[]";
                roots.put(acct, sig);
                if (!sig.equals(oldRoots.optString(acct, null))) continue;
                if (tokens.has(acct)) keep.put(acct, tokens.getString(acct));
                // The page has just read every folder ("listed"): its list replaces what was learnt
                // here; otherwise what was learnt here is newer than the page's list.
                if (oldTree.has(acct) && !a.optBoolean("listed")) keepTree.put(acct, oldTree.get(acct));
            } catch (Exception ignored) {
                // malformed entry: it simply gets a new baseline
            }
        }

        // Other OneDrive folders or account: the changes are counted from a new starting point.
        String odSig = onedrive == null ? "" : onedrive.optString("acct", "") + "\n" + onedrive.optString("sig", "");
        boolean odNew = !odSig.equals(sp.getString("odSig", ""));
        SharedPreferences.Editor e = sp.edit()
                .putBoolean("enabled", enabled)
                .putString("odSig", odSig)
                .putString("accounts", accounts.toString())
                .putString("github", github.toString())
                .putLong("githubWait", cfg.optLong("githubWait", 0))
                .putString("onedrive", onedrive == null ? "" : onedrive.toString())
                .putString("roots", roots.toString())
                .putString("pageTokens", keep.toString())
                .putString("tree", keepTree.toString())
                .putLong("configGen", sp.getLong("configGen", 0) + 1)
                .remove("found") // 1.15.0 and before: a plain list of folders
                .putBoolean("download", cfg.optBoolean("download", true))
                .putBoolean("downloadWifiOnly", cfg.optBoolean("downloadWifiOnly", true))
                .putBoolean("notify", cfg.optBoolean("notify", true))
                .putString("notifTitle", cfg.optString("notifTitle", "{n} notes updated"))
                .putString("channelName", cfg.optString("channelName", "Note updates"))
                .remove("rootId").remove("folders").remove("pageToken"); // single-folder settings before 1.13
        if (odNew) e.remove("odLink").remove("odTold");
        boolean scheduleChanged = enabled != sp.getBoolean("scheduled", false)
                || wifiOnly != sp.getBoolean("scheduledWifiOnly", false);
        e.putBoolean("scheduled", enabled).putBoolean("scheduledWifiOnly", wifiOnly).apply();

        WorkManager wm = WorkManager.getInstance(ctx);
        if (!enabled) {
            wm.cancelUniqueWork(WORK_NAME);
            return;
        }
        Constraints constraints = new Constraints.Builder()
                .setRequiredNetworkType(wifiOnly ? NetworkType.UNMETERED : NetworkType.CONNECTED)
                .build();
        PeriodicWorkRequest req = new PeriodicWorkRequest.Builder(SyncWorker.class, 15, TimeUnit.MINUTES)
                .setConstraints(constraints)
                .build();
        // KEEP leaves a running schedule alone; UPDATE only when the network rule changed.
        wm.enqueueUniquePeriodicWork(WORK_NAME,
                scheduleChanged ? ExistingPeriodicWorkPolicy.UPDATE : ExistingPeriodicWorkPolicy.KEEP, req);
    }

    // ------------------------------------------------------------------ results handed to the page

    static File dir(Context ctx) {
        File d = new File(ctx.getFilesDir(), "background-sync");
        if (!d.exists()) d.mkdirs();
        return d;
    }

    static synchronized JSONObject readIndex(Context ctx) {
        try {
            File f = new File(dir(ctx), "index.json");
            if (!f.exists()) return new JSONObject();
            return new JSONObject(new String(readAll(new java.io.FileInputStream(f)), StandardCharsets.UTF_8));
        } catch (Exception e) {
            return new JSONObject();
        }
    }

    static synchronized void writeIndex(Context ctx, JSONObject index) {
        File tmp = new File(dir(ctx), "index.json.tmp");
        try (OutputStream os = new FileOutputStream(tmp)) {
            os.write(index.toString().getBytes(StandardCharsets.UTF_8));
        } catch (IOException e) {
            return;
        }
        //noinspection ResultOfMethodCallIgnored
        tmp.renameTo(new File(dir(ctx), "index.json"));
    }

    static File pdfFile(Context ctx, String id) {
        return new File(dir(ctx), id.replaceAll("[^A-Za-z0-9_-]", "_") + ".pdf");
    }

    /**
     * Forget an update once the page has imported it. Only the version the page took: if a newer
     * one arrived meanwhile (same id, other modifiedTime) it stays for the next import.
     */
    static synchronized void done(Context ctx, String id, String modifiedTime) {
        JSONObject index = readIndex(ctx);
        JSONObject cur = index.optJSONObject(id);
        if (cur != null && modifiedTime != null && !modifiedTime.isEmpty()
                && !modifiedTime.equals(cur.optString("modifiedTime"))) {
            return;
        }
        index.remove(id);
        writeIndex(ctx, index);
        //noinspection ResultOfMethodCallIgnored
        pdfFile(ctx, id).delete();
    }

    /** Add or replace one entry, re-reading the index so a concurrent done() is not undone. */
    private static synchronized boolean putEntry(Context ctx, String id, JSONObject entry) {
        JSONObject index = readIndex(ctx);
        JSONObject prev = index.optJSONObject(id);
        if (prev != null && prev.optString("modifiedTime").equals(entry.optString("modifiedTime"))
                && (prev.optBoolean("downloaded") || !entry.optBoolean("downloaded"))) {
            return false; // already known
        }
        try {
            index.put(id, entry);
        } catch (Exception e) {
            return false;
        }
        writeIndex(ctx, index);
        return true;
    }

    private static synchronized boolean known(Context ctx, String id, String modifiedTime) {
        JSONObject prev = readIndex(ctx).optJSONObject(id);
        return prev != null && prev.optString("modifiedTime").equals(modifiedTime);
    }

    /** Disconnected: delete the downloaded files and start over next time. */
    static synchronized void clearAll(Context ctx) {
        File[] files = dir(ctx).listFiles();
        if (files != null) {
            //noinspection ResultOfMethodCallIgnored
            for (File f : files) f.delete();
        }
        prefs(ctx).edit().remove("pageTokens").remove("found").remove("tree").remove("pendingNames").apply();
    }

    /** Whether OneDrive changes were announced since the last call (then cleared). */
    static synchronized boolean takeOnedriveChanged(Context ctx) {
        SharedPreferences sp = prefs(ctx);
        boolean changed = sp.getBoolean("odChanged", false);
        if (changed) sp.edit().remove("odChanged").apply();
        return changed;
    }

    /** Signed out of OneDrive: its starting point goes too. */
    static void forgetOneDrive(Context ctx) {
        synchronized (LOCK) {
            SharedPreferences sp = prefs(ctx);
            // A check still running finds the settings changed and keeps nothing.
            sp.edit().remove("onedrive").remove("odLink").remove("odTold").remove("odSig").remove("odChanged")
                    .putLong("configGen", sp.getLong("configGen", 0) + 1).apply();
        }
    }

    /** Whether GitHub changes were announced since the last call (then cleared). */
    static synchronized boolean takeGithubChanged(Context ctx) {
        SharedPreferences sp = prefs(ctx);
        boolean changed = sp.getBoolean("ghChanged", false);
        if (changed) sp.edit().remove("ghChanged").apply();
        return changed;
    }

    /** The app was opened: the notification has served its purpose. */
    static void clearNotice(Context ctx) {
        prefs(ctx).edit().remove("pendingNames").apply();
        NotificationManager nm = ctx.getSystemService(NotificationManager.class);
        if (nm != null) nm.cancel(NOTIFICATION_ID);
    }

    // ------------------------------------------------------------------ the periodic work

    @NonNull
    @Override
    public Result doWork() {
        Context ctx = getApplicationContext();
        SharedPreferences sp = prefs(ctx);
        if (!sp.getBoolean("enabled", false)) return Result.success();
        // "Wi-Fi only" means Wi-Fi (or Ethernet), as in the app: an unmetered mobile network
        // satisfies the UNMETERED constraint but is not Wi-Fi. Try again at the next run.
        if (sp.getBoolean("scheduledWifiOnly", false) && !onWifi(ctx)) return Result.success();
        // One consistent snapshot of the page's settings and their version (configure writes
        // them together under the same lock); results are kept only if the version still holds.
        JSONArray accounts;
        JSONObject tokens;
        JSONObject tree;
        JSONObject legacyFound;
        synchronized (LOCK) {
            genAtStart = sp.getLong("configGen", 0);
            accounts = jsonArray(sp.getString("accounts", "[]"));
            tokens = json(sp.getString("pageTokens", "{}"));
            tree = json(sp.getString("tree", "{}")); // per account: {folder id: parent id or OUT}
            legacyFound = json(sp.getString("found", "{}")); // from 1.15 until the app sends its folders
        }
        // The app is open and syncing by itself; leave the changes for the next run. Only start
        // counting changes from now for accounts that have no starting point yet, or the changes
        // made before the first run with the app closed would never be noticed.
        if (MainActivity.onScreen) {
            // OneDrive too: a starting point now, so later changes with the app closed are noticed.
            JSONObject od = json(sp.getString("onedrive", ""));
            if (od.length() > 0 && !sp.contains("odLink")) OneDrive.check(ctx, sp, od, new ArrayList<>(), this::isStopped, LOCK, this::configChanged);
            boolean added = false;
            for (int i = 0; i < accounts.length(); i++) {
                JSONObject a = accounts.optJSONObject(i);
                String acct = a == null ? "" : a.optString("acct", "");
                if (a == null || tokens.has(acct)) continue;
                try {
                    String token = fetchToken(ctx, acct);
                    if (token == null) continue;
                    tokens.put(acct, getJson(token, API + "/changes/startPageToken").getString("startPageToken"));
                    added = true;
                } catch (Exception ignored) {
                    // next run
                }
            }
            if (added) {
                synchronized (LOCK) { // only add starting points; the page may have changed others meanwhile
                    if (configChanged()) return Result.success(); // new settings: the next run starts from them
                    try {
                        JSONObject now = json(sp.getString("pageTokens", "{}"));
                        JSONObject roots = json(sp.getString("roots", "{}"));
                        for (java.util.Iterator<String> it = tokens.keys(); it.hasNext(); ) {
                            String k = it.next();
                            if (!now.has(k) && roots.has(k)) now.put(k, tokens.opt(k));
                        }
                        sp.edit().putString("pageTokens", now.toString()).apply();
                    } catch (Exception ignored) {
                        // next run
                    }
                }
            }
            return Result.success();
        }
        boolean download = sp.getBoolean("download", true)
                && !(sp.getBoolean("downloadWifiOnly", true) && !onWifi(ctx));
        List<String> names = new ArrayList<>();
        int[] downloads = {0};
        boolean retry = false;
        for (int i = 0; i < accounts.length() && !isStopped(); i++) {
            JSONObject a = accounts.optJSONObject(i);
            if (a == null) continue;
            String acct = a.optString("acct", "");
            String token;
            try {
                token = fetchToken(ctx, acct);
            } catch (Exception e) {
                continue; // not signed in or offline; try again next period
            }
            if (token == null) continue; // needs the user to reconnect in the app
            try {
                checkAccount(ctx, acct, a, token, tokens, tree, legacyFound, download, downloads, names);
            } catch (HttpError err) {
                if (err.code == 401) {
                    try {
                        GoogleAuthUtil.clearToken(ctx, token);
                    } catch (Exception ignored) {
                        // already invalid
                    }
                    retry = true;
                } else if (err.code == 400 || err.code == 404 || err.code == 410) {
                    tokens.remove(acct); // stale page token: start a new baseline
                    tree.remove(acct); // and take the page's folders again
                }
            } catch (IOException e) {
                retry = true;
            } catch (Exception e) {
                // malformed answer: skip this account this time
            }
        }
        synchronized (LOCK) {
            // The page sent new settings meanwhile: they win; the next run starts from them.
            if (!configChanged()) {
                sp.edit().putString("pageTokens", tokens.toString()).putString("tree", tree.toString()).apply();
            }
        }
        JSONArray github = jsonArray(sp.getString("github", "[]"));
        if (github.length() > 0 && !isStopped()) {
            int before = names.size();
            GitHub.check(sp, github, names, this::isStopped);
            if (names.size() > before) sp.edit().putBoolean("ghChanged", true).apply(); // the app checks at once
        }
        JSONObject onedrive = json(sp.getString("onedrive", ""));
        if (onedrive.length() > 0 && !isStopped()) {
            if (OneDrive.check(ctx, sp, onedrive, names, this::isStopped, LOCK, this::configChanged)) sp.edit().putBoolean("odChanged", true).apply();
        }
        if (!names.isEmpty() && sp.getBoolean("notify", true) && !MainActivity.onScreen) {
            notifyUpdates(ctx, sp, names);
        }
        return retry ? Result.retry() : Result.success();
    }

    /** Changes in one account since its last check: record (and download) updated PDFs. */
    private void checkAccount(Context ctx, String acct, JSONObject a, String token, JSONObject tokens,
                              JSONObject trees, JSONObject legacyFound, boolean download, int[] downloads,
                              List<String> names) throws Exception {
        String pageToken = tokens.optString(acct, null);
        if (pageToken == null) {
            // First run: remember "now" and report changes from here on.
            JSONObject r = getJson(token, API + "/changes/startPageToken");
            tokens.put(acct, r.getString("startPageToken"));
            return;
        }
        Set<String> roots = new java.util.LinkedHashSet<>(toSet(a.optJSONArray("roots")));
        Set<String> hidden = toSet(a.optJSONArray("hidden")); // folders deleted in the app
        // Every known folder with its parent: the page's list, then what changes taught here.
        JSONObject tree = trees.optJSONObject(acct);
        // Settings from 1.15 (before the app was opened after the update) have no parents: count
        // their folders as inside the first notes folder for now, and don't keep that guess.
        boolean legacy = tree == null && !a.has("folders");
        if (tree == null) {
            tree = new JSONObject();
            JSONObject listed = a.optJSONObject("folders");
            for (java.util.Iterator<String> it = listed == null ? null : listed.keys(); it != null && it.hasNext(); ) {
                String id = it.next();
                tree.put(id, listed.optString(id));
            }
            if (legacy && !roots.isEmpty()) {
                String root = roots.iterator().next();
                Set<String> old = toSet(a.optJSONArray("folderIds"));
                old.addAll(toSet(legacyFound.optJSONArray(acct)));
                for (String id : old) if (!roots.contains(id)) tree.put(id, root);
            }
        }
        List<JSONObject> changes = new ArrayList<>();
        String next = pageToken;
        String newStart = null;
        while (next != null) {
            JSONObject r = getJson(token, API + "/changes?pageToken=" + enc(next)
                    + "&pageSize=1000&spaces=drive&includeRemoved=false&fields="
                    + enc("nextPageToken,newStartPageToken,changes(fileId,file(id,name,mimeType,modifiedTime,size,parents,trashed))"));
            JSONArray page = r.optJSONArray("changes");
            for (int i = 0; page != null && i < page.length(); i++) {
                JSONObject f = page.getJSONObject(i).optJSONObject("file");
                String mime = f == null ? "" : f.optString("mimeType");
                if (FOLDER_MIME.equals(mime) || "application/pdf".equals(mime)) changes.add(f); // only what matters
            }
            if (changes.size() > MAX_CHANGES) { // too far behind: start again from now, the app reads in full
                tokens.remove(acct);
                trees.remove(acct);
                return;
            }
            if (isStopped()) return; // time is up: these changes are read again next run
            next = r.has("nextPageToken") ? r.getString("nextPageToken") : null;
            if (r.has("newStartPageToken")) newStart = r.getString("newStartPageToken");
        }
        // Folders first, until nothing moves (a folder may be listed before the one it moved into).
        for (int pass = 0; pass < 20; pass++) {
            boolean moved = false;
            for (JSONObject f : changes) {
                if (!FOLDER_MIME.equals(f.optString("mimeType"))) continue;
                String id = f.optString("id");
                if (roots.contains(id)) continue;
                String parent = f.optBoolean("trashed") ? null : firstParentIn(f.optJSONArray("parents"), tree, roots);
                String now = parent == null ? (tree.has(id) ? OUT : null) : parent;
                if (now != null && !now.equals(tree.optString(id, null))) {
                    tree.put(id, now);
                    moved = true;
                }
            }
            if (!moved) break;
        }
        Map<String, JSONObject> updated = new LinkedHashMap<>();
        for (JSONObject f : changes) {
            if (f.optBoolean("trashed") || !"application/pdf".equals(f.optString("mimeType"))) continue;
            JSONArray parents = f.optJSONArray("parents");
            for (int i = 0; parents != null && i < parents.length(); i++) {
                String p = parents.optString(i);
                if (tracked(p, tree, roots, hidden)) {
                    f.put("parent", p);
                    updated.put(f.optString("id"), f);
                    break;
                }
            }
        }

        boolean finished = true;
        for (JSONObject f : updated.values()) {
            // Time limit / network lost, or the app changed the settings (e.g. disconnected): next run.
            if (isStopped() || configChanged()) { finished = false; break; }
            String id = f.optString("id");
            if (known(ctx, id, f.optString("modifiedTime"))) continue;
            JSONObject entry = new JSONObject()
                    .put("id", id)
                    .put("name", f.optString("name"))
                    .put("modifiedTime", f.optString("modifiedTime"))
                    .put("size", f.optLong("size", 0))
                    .put("parent", f.optString("parent"))
                    .put("acct", acct)
                    .put("downloaded", false);
            // Downloaded beside its final name first: it becomes the note only if the app's
            // settings are still the same (not disconnected or changed while it was coming).
            File staged = new File(pdfFile(ctx, id).getPath() + ".new");
            boolean got = false;
            if (download && downloads[0] < MAX_DOWNLOADS_PER_RUN && f.optLong("size", 0) <= MAX_FILE_BYTES) {
                try {
                    downloadTo(token, id, staged);
                    got = true;
                    downloads[0]++;
                } catch (IOException ignored) {
                    // keep the metadata; the app downloads it when the note is opened
                }
            }
            boolean added;
            synchronized (LOCK) {
                if (configChanged()) {
                    //noinspection ResultOfMethodCallIgnored
                    staged.delete();
                    finished = false;
                    break;
                }
                if (got && staged.renameTo(pdfFile(ctx, id))) entry.put("downloaded", true);
                else if (got) {
                    //noinspection ResultOfMethodCallIgnored
                    staged.delete();
                }
                added = putEntry(ctx, id, entry);
            }
            if (added) names.add(f.optString("name").replaceAll("(?i)\\.pdf$", ""));
        }
        if (!legacy) trees.put(acct, tree);
        if (newStart != null && finished) tokens.put(acct, newStart); // else re-read these changes
    }

    private static String fetchToken(Context ctx, String acct) throws Exception {
        AuthorizationRequest.Builder b = AuthorizationRequest.builder()
                .setRequestedScopes(Collections.singletonList(new Scope(SCOPE)));
        if (!acct.isEmpty()) b.setAccount(new Account(acct, "com.google"));
        AuthorizationResult r = Tasks.await(Identity.getAuthorizationClient(ctx).authorize(b.build()), 30, TimeUnit.SECONDS);
        return r.hasResolution() ? null : r.getAccessToken();
    }

    private static void notifyUpdates(Context ctx, SharedPreferences sp, List<String> names) {
        if (Build.VERSION.SDK_INT >= 33
                && ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            return;
        }
        NotificationManager nm = ctx.getSystemService(NotificationManager.class);
        if (nm == null) return;
        nm.createNotificationChannel(new NotificationChannel(
                CHANNEL, sp.getString("channelName", "Note updates"), NotificationManager.IMPORTANCE_DEFAULT));

        // Accumulate names until the user opens the app, newest first, without duplicates.
        Set<String> before = toSet(sp.getString("pendingNames", "[]"));
        Set<String> all = new java.util.LinkedHashSet<>(names);
        all.addAll(before);
        if (before.containsAll(all)) return; // nothing new: don't ring again for the same notes
        List<String> kept = new ArrayList<>(all);
        if (kept.size() > 100) kept = kept.subList(0, 100);
        sp.edit().putString("pendingNames", new JSONArray(kept).toString()).apply();

        String title = sp.getString("notifTitle", "{n} notes updated").replace("{n}", String.valueOf(all.size()));
        String text = TextUtils.join(", ", all);
        Intent open = new Intent(ctx, MainActivity.class)
                .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        PendingIntent pi = PendingIntent.getActivity(ctx, 0, open,
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        // On the lock screen only the count shows; note names appear once the phone is unlocked.
        Notification publicVersion = new Notification.Builder(ctx, CHANNEL)
                .setSmallIcon(R.drawable.ic_stat_notes)
                .setContentTitle(title)
                .build();
        Notification n = new Notification.Builder(ctx, CHANNEL)
                .setSmallIcon(R.drawable.ic_stat_notes)
                .setContentTitle(title)
                .setContentText(text)
                .setStyle(new Notification.BigTextStyle().bigText(text))
                .setContentIntent(pi)
                .setAutoCancel(true)
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .setPublicVersion(publicVersion)
                .build();
        nm.notify(NOTIFICATION_ID, n);
    }

    // ------------------------------------------------------------------ small helpers

    private static final class HttpError extends IOException {
        final int code;

        HttpError(int code) {
            super("HTTP " + code);
            this.code = code;
        }
    }

    private static HttpURLConnection open(String token, String url) throws IOException {
        HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
        c.setConnectTimeout(20_000);
        c.setReadTimeout(60_000);
        c.setRequestProperty("Authorization", "Bearer " + token);
        int code = c.getResponseCode();
        if (code != 200) {
            c.disconnect();
            throw new HttpError(code);
        }
        return c;
    }

    private static JSONObject getJson(String token, String url) throws Exception {
        HttpURLConnection c = open(token, url);
        try (InputStream in = c.getInputStream()) {
            return new JSONObject(new String(readAll(in), StandardCharsets.UTF_8));
        } finally {
            c.disconnect();
        }
    }

    private static void downloadTo(String token, String id, File out) throws IOException {
        HttpURLConnection c = open(token, API + "/files/" + enc(id) + "?alt=media");
        File tmp = new File(out.getPath() + ".part");
        try (InputStream in = c.getInputStream(); OutputStream os = new FileOutputStream(tmp)) {
            byte[] buf = new byte[64 * 1024];
            long total = 0;
            for (int n; (n = in.read(buf)) > 0; ) {
                total += n;
                if (total > MAX_FILE_BYTES) throw new IOException("too large");
                os.write(buf, 0, n);
            }
        } catch (IOException e) {
            //noinspection ResultOfMethodCallIgnored
            tmp.delete();
            throw e;
        } finally {
            c.disconnect();
        }
        if (!tmp.renameTo(out)) throw new IOException("rename failed");
    }

    private static byte[] readAll(InputStream in) throws IOException {
        try (InputStream src = in) {
            ByteArrayOutputStream bos = new ByteArrayOutputStream();
            byte[] buf = new byte[16 * 1024];
            for (int n; (n = src.read(buf)) > 0; ) bos.write(buf, 0, n);
            return bos.toByteArray();
        }
    }

    /** The first of `parents` that is a notes folder or a folder known to be inside one. */
    private static String firstParentIn(JSONArray parents, JSONObject tree, Set<String> roots) {
        for (int i = 0; parents != null && i < parents.length(); i++) {
            String p = parents.optString(i);
            if (roots.contains(p) || (tree.has(p) && !OUT.equals(tree.optString(p)))) return p;
        }
        return null;
    }

    /**
     * Whether a folder is inside the notes folders now: its chain of parents reaches a notes
     * folder without passing a folder that left them or that the user deleted in the app.
     */
    private static boolean tracked(String id, JSONObject tree, Set<String> roots, Set<String> hidden) {
        for (int depth = 0; depth < 64 && id != null; depth++) {
            if (hidden.contains(id)) return false;
            if (roots.contains(id)) return true;
            String parent = tree.optString(id, null);
            if (parent == null || OUT.equals(parent)) return false;
            id = parent;
        }
        return false;
    }

    private static Set<String> toSet(String json) {
        return toSet(jsonArray(json));
    }

    private static Set<String> toSet(JSONArray a) {
        Set<String> out = new HashSet<>();
        for (int i = 0; a != null && i < a.length(); i++) {
            String v = a.optString(i, "");
            if (!v.isEmpty()) out.add(v);
        }
        return out;
    }

    private static JSONArray jsonArray(String json) {
        try {
            return new JSONArray(json);
        } catch (Exception e) {
            return new JSONArray();
        }
    }

    private static JSONObject json(String json) {
        try {
            return new JSONObject(json);
        } catch (Exception e) {
            return new JSONObject();
        }
    }

    /** On Wi-Fi or Ethernet, the same test the app uses (MainActivity.isWifi) for "Wi-Fi only". */
    private static boolean onWifi(Context ctx) {
        ConnectivityManager cm = ctx.getSystemService(ConnectivityManager.class);
        if (cm == null) return false;
        Network n = cm.getActiveNetwork();
        if (n == null) return false;
        NetworkCapabilities c = cm.getNetworkCapabilities(n);
        return c != null && (c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
                || c.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET));
    }

    private static String enc(String s) {
        try {
            return URLEncoder.encode(s, "UTF-8");
        } catch (Exception e) {
            return s;
        }
    }
}
