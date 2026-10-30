package io.github.lunarjg.noteviewer;

import android.content.SharedPreferences;
import android.net.Uri;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.function.BooleanSupplier;
import java.util.regex.Pattern;

/**
 * Public GitHub repositories, read without signing in (the page's side is
 * goodnotes-viewer/js/github.js): downloading their files for the page, and the background check
 * for changed PDFs.
 */
final class GitHub {
    private static final String API = "https://api.github.com";
    private static final Pattern OWNER = Pattern.compile("[A-Za-z0-9][A-Za-z0-9-]{0,38}");
    private static final Pattern REPO = Pattern.compile("[A-Za-z0-9._-]{1,100}");
    private static final Pattern SHA = Pattern.compile("[0-9a-f]{40}([0-9a-f]{24})?");
    private static final int MAX_JSON = 16 * 1024 * 1024;
    private static final int MAX_NAMES = 50;
    /** GitHub asks API clients to name themselves; this also keeps the phone model out of it. */
    private static final String USER_AGENT = "NoteViewer (Android)";
    private static final long MIN_INTERVAL = 30 * 60_000L;

    private GitHub() {
    }

    // ------------------------------------------------------------------ files for the page

    /**
     * Files the page may download through the app: a file of a commit (raw or Git LFS) or a
     * release download of a repository. Release downloads redirect to a host that doesn't allow
     * other origins, so the page can't fetch them itself.
     */
    static boolean isFileUrl(Uri u) {
        if (!"https".equals(u.getScheme()) || u.getHost() == null || u.getEncodedQuery() != null) return false;
        String host = u.getHost().toLowerCase(Locale.ROOT);
        if (host.equals("github.com")) {
            // /<owner>/<repo>/releases/download/<tag>/<file>; a tag may contain "/" (as is or encoded).
            String encoded = u.getEncodedPath();
            String[] e = encoded == null ? new String[0] : encoded.split("/", -1);
            if (e.length < 7 || !e[0].isEmpty() || !repo(e[1], e[2]) || !e[3].equals("releases") || !e[4].equals("download")) {
                return false;
            }
            StringBuilder tag = new StringBuilder();
            for (int i = 5; i < e.length - 1; i++) tag.append(i > 5 ? "/" : "").append(Uri.decode(e[i]));
            String file = Uri.decode(e[e.length - 1]);
            return plain(tag.toString()) && plain(file) && file.indexOf('/') < 0;
        }
        List<String> p = u.getPathSegments();
        // No way out of the file's own repository and commit (the connection would resolve "..").
        for (String seg : p) {
            if (seg.equals(".") || seg.equals("..") || seg.indexOf('/') >= 0 || seg.indexOf('\\') >= 0) return false;
        }
        if (host.equals("raw.githubusercontent.com")) {
            return p.size() >= 4 && repo(p.get(0), p.get(1)) && SHA.matcher(p.get(2)).matches();
        }
        if (host.equals("media.githubusercontent.com")) {
            return p.size() >= 5 && p.get(0).equals("media") && repo(p.get(1), p.get(2)) && SHA.matcher(p.get(3)).matches();
        }
        return false;
    }

    /** A tag or file name: not empty and no "." or ".." among its parts. */
    private static boolean plain(String s) {
        if (s == null || s.isEmpty() || s.indexOf('\\') >= 0) return false;
        for (String part : s.split("/", -1)) if (part.equals(".") || part.equals("..")) return false;
        return true;
    }

    private static boolean repo(String owner, String repo) {
        return OWNER.matcher(owner).matches() && REPO.matcher(repo).matches() && !repo.matches("\\.+");
    }

    /** GitHub and the hosts it serves files from. */
    private static boolean isGitHubHost(String host) {
        if (host == null) return false;
        host = host.toLowerCase(Locale.ROOT);
        return host.equals("github.com") || host.equals("api.github.com") || host.endsWith(".githubusercontent.com");
    }

    /**
     * Open a GitHub URL, following redirects by hand so they can only lead to GitHub's own hosts.
     * The caller checks the response code and disconnects.
     */
    static HttpURLConnection open(String url, String accept) throws IOException {
        for (int hop = 0; hop < 6; hop++) {
            URL u = new URL(url);
            if (!"https".equals(u.getProtocol()) || !isGitHubHost(u.getHost())) throw new IOException("not GitHub");
            HttpURLConnection c = (HttpURLConnection) u.openConnection();
            c.setInstanceFollowRedirects(false);
            c.setConnectTimeout(20_000);
            c.setReadTimeout(60_000);
            c.setRequestProperty("Accept", accept);
            c.setRequestProperty("User-Agent", USER_AGENT);
            int code = c.getResponseCode();
            if (code >= 300 && code < 400) {
                String location = c.getHeaderField("Location");
                c.disconnect();
                if (location == null) throw new IOException("redirect without a location");
                url = new URL(u, location).toString();
                continue;
            }
            return c;
        }
        throw new IOException("too many redirects");
    }

    // ------------------------------------------------------------------ background check

    /** GitHub asked us to wait (rate limit): no calls until then. */
    private static final class RateLimited extends IOException {
        RateLimited() {
            super("rate limited");
        }
    }

    private static final class NotFound extends IOException {
        NotFound() {
            super("not found");
        }
    }

    /**
     * Look for PDFs that changed since the app last saw them. Each of `repos` is
     * {key, owner, repo, ref, path, only, head, releases, known: [hash of path + blob sha],
     * quiet: [hash of path], quietDirs: [folder paths], quietRelease, assets: {name: updated_at}} (see backgroundRepos() in app.js; the
     * hashes keep the stored settings small). Names of changed notes are added to `names`.
     * Anonymous calls are scarce (about 60 an hour per network, shared with the app), so this runs
     * at most every 30 minutes and spends about 20 calls an hour at most.
     */
    static void check(SharedPreferences sp, JSONArray repos, List<String> names, BooleanSupplier stopped) {
        long now = System.currentTimeMillis();
        // GitHub's limit is per network: when it told the app to wait, this waits too.
        if (now < Math.max(sp.getLong("ghWaitUntil", 0), sp.getLong("githubWait", 0))) return;
        int calls = 0;
        for (int i = 0; i < repos.length(); i++) {
            JSONObject r = repos.optJSONObject(i);
            if (r != null) calls += r.optBoolean("releases") && !"releases".equals(r.optString("only")) ? 2 : 1;
        }
        if (now - sp.getLong("ghCheckedAt", 0) < Math.max(MIN_INTERVAL, calls * 3 * 60_000L)) return;
        JSONObject seen = json(sp.getString("ghSeen", "{}")); // what this check already reported
        JSONObject next = new JSONObject();
        boolean limited = false;
        for (int i = 0; i < repos.length(); i++) {
            JSONObject r = repos.optJSONObject(i);
            if (r == null) continue;
            String key = r.optString("key");
            String owner = r.optString("owner");
            String repo = r.optString("repo");
            if (key.isEmpty() || !repo(owner, repo)) continue;
            if (limited || stopped.getAsBoolean()) { // not reached this time: keep what it had
                keep(seen, next, key);
                continue;
            }
            String base = API + "/repos/" + owner + "/" + repo;
            try {
                if (!"releases".equals(r.optString("only"))) checkBranch(r, base, seen, next, key, names);
                if (r.optBoolean("releases") && !r.optBoolean("quietRelease")) checkRelease(r, base, seen, next, key, names);
            } catch (NotFound e) {
                // gone or private now: the app says so when it opens
            } catch (RateLimited e) {
                limited = true;
                keep(seen, next, key);
            } catch (Exception e) {
                keep(seen, next, key); // offline, a server error or a malformed answer: next time
            }
        }
        SharedPreferences.Editor e = sp.edit().putString("ghSeen", next.toString()).putLong("ghCheckedAt", now);
        if (limited) e.putLong("ghWaitUntil", now + 3_600_000L);
        e.apply();
    }

    /** A repository not checked this time keeps what was reported for it. */
    private static void keep(JSONObject seen, JSONObject next, String key) {
        for (String k : new String[] {key, key + "#release"}) {
            if (seen.has(k) && !next.has(k)) put(next, k, seen.opt(k));
        }
    }

    private static void checkBranch(JSONObject r, String base, JSONObject seen, JSONObject next, String key,
                                    List<String> names) throws Exception {
        String ref = r.optString("ref");
        String path = r.optString("path");
        String q = "per_page=1" + (ref.isEmpty() ? "" : "&sha=" + enc(ref)) + (path.isEmpty() ? "" : "&path=" + enc(path));
        Object answer = getJson(base + "/commits?" + q);
        if (!(answer instanceof JSONArray) || ((JSONArray) answer).length() == 0) return;
        String sha = ((JSONArray) answer).getJSONObject(0).optString("sha");
        if (!SHA.matcher(sha).matches()) return;
        // The app already has this commit, or this check already reported it.
        if (sha.equals(r.optString("head")) || sha.equals(seen.optString(key))) {
            put(next, key, sha);
            return;
        }
        Object tree = getJson(base + "/git/trees/" + sha + "?recursive=1");
        if (tree instanceof JSONObject) {
            JSONArray items = ((JSONObject) tree).optJSONArray("tree");
            Set<String> known = toSet(r.optJSONArray("known"));
            Set<String> quiet = toSet(r.optJSONArray("quiet"));
            JSONArray quietDirs = r.optJSONArray("quietDirs");
            String prefix = path.isEmpty() ? "" : path + "/";
            for (int i = 0; items != null && i < items.length() && names.size() < MAX_NAMES; i++) {
                JSONObject it = items.optJSONObject(i);
                if (it == null || !"blob".equals(it.optString("type"))) continue;
                String p = it.optString("path");
                if (!p.toLowerCase(Locale.ROOT).endsWith(".pdf")) continue;
                if (!path.isEmpty() && !p.equals(path) && !p.startsWith(prefix)) continue;
                if (quiet.contains(hash(p)) || known.contains(hash(p + "\n" + it.optString("sha")))) continue;
                if (inside(p, quietDirs)) continue; // a folder deleted in the app
                names.add(fileName(p));
            }
        }
        put(next, key, sha); // only once its changes were looked at
    }

    private static boolean inside(String path, JSONArray dirs) {
        for (int i = 0; dirs != null && i < dirs.length(); i++) {
            String d = dirs.optString(i);
            if (d.isEmpty() || path.equals(d) || path.startsWith(d + "/")) return true;
        }
        return false;
    }

    /** FNV-1a over UTF-16 code units, as hex: the same as shortHash() in github.js. */
    static String hash(String s) {
        int h = 0x811c9dc5;
        for (int i = 0; i < s.length(); i++) {
            h ^= s.charAt(i);
            h *= 0x01000193;
        }
        return Integer.toHexString(h);
    }

    private static Set<String> toSet(JSONArray a) {
        Set<String> out = new HashSet<>();
        for (int i = 0; a != null && i < a.length(); i++) out.add(a.optString(i));
        return out;
    }

    private static void checkRelease(JSONObject r, String base, JSONObject seen, JSONObject next, String key,
                                     List<String> names) throws Exception {
        Object answer;
        try {
            answer = getJson(base + "/releases/latest");
        } catch (NotFound e) {
            return; // no release (any more)
        }
        if (!(answer instanceof JSONObject)) return;
        JSONArray assets = ((JSONObject) answer).optJSONArray("assets");
        JSONObject known = r.optJSONObject("assets");
        if (known == null) known = new JSONObject();
        StringBuilder sig = new StringBuilder();
        for (int i = 0; assets != null && i < assets.length(); i++) {
            JSONObject a = assets.optJSONObject(i);
            if (a != null && a.optString("name").toLowerCase(Locale.ROOT).endsWith(".pdf")) {
                sig.append(a.optString("name")).append('\n').append(a.optString("updated_at")).append('\n');
            }
        }
        String relKey = key + "#release";
        String now = sig.toString();
        put(next, relKey, now);
        if (now.equals(seen.optString(relKey))) return; // reported already
        // (names are only collected after this point, so nothing is lost if this run stops here)
        for (int i = 0; assets != null && i < assets.length() && names.size() < MAX_NAMES; i++) {
            JSONObject a = assets.optJSONObject(i);
            if (a == null) continue;
            String name = a.optString("name");
            if (!name.toLowerCase(Locale.ROOT).endsWith(".pdf")) continue;
            if (a.optString("updated_at").equals(known.optString(name, null))) continue;
            names.add(fileName(name));
        }
    }

    private static String fileName(String path) {
        String name = path.substring(path.lastIndexOf('/') + 1);
        return name.replaceAll("(?i)\\.pdf$", "");
    }

    /** A JSONObject or JSONArray from the API; null for an empty repository. */
    private static Object getJson(String url) throws Exception {
        HttpURLConnection c = open(url, "application/vnd.github+json");
        try {
            int code = c.getResponseCode();
            if ((code == 403 || code == 429)
                    && ("0".equals(c.getHeaderField("X-RateLimit-Remaining")) || c.getHeaderField("Retry-After") != null)) {
                throw new RateLimited();
            }
            if (code == 404 || code == 451) throw new NotFound();
            if (code == 409) return null;
            if (code != 200) throw new IOException("HTTP " + code);
            String body = new String(readAll(c.getInputStream()), StandardCharsets.UTF_8).trim();
            return body.startsWith("[") ? new JSONArray(body) : new JSONObject(body);
        } finally {
            c.disconnect();
        }
    }

    private static byte[] readAll(InputStream in) throws IOException {
        try (InputStream src = in) {
            ByteArrayOutputStream bos = new ByteArrayOutputStream();
            byte[] buf = new byte[16 * 1024];
            for (int n; (n = src.read(buf)) > 0; ) {
                if (bos.size() + n > MAX_JSON) throw new IOException("too large");
                bos.write(buf, 0, n);
            }
            return bos.toByteArray();
        }
    }

    private static void put(JSONObject o, String k, Object v) {
        try {
            o.put(k, v);
        } catch (Exception ignored) {
            // a JSONObject only refuses a null key or a non-finite number
        }
    }

    private static JSONObject json(String s) {
        try {
            return new JSONObject(s);
        } catch (Exception e) {
            return new JSONObject();
        }
    }

    private static String enc(String s) {
        try {
            return URLEncoder.encode(s, "UTF-8");
        } catch (Exception e) {
            return s;
        }
    }
}
