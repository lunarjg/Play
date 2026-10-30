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
import java.util.Iterator;
import java.util.List;
import java.util.Locale;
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
        List<String> p = u.getPathSegments();
        if (host.equals("raw.githubusercontent.com")) {
            return p.size() >= 4 && repo(p.get(0), p.get(1)) && SHA.matcher(p.get(2)).matches();
        }
        if (host.equals("media.githubusercontent.com")) {
            return p.size() >= 5 && p.get(0).equals("media") && repo(p.get(1), p.get(2)) && SHA.matcher(p.get(3)).matches();
        }
        if (host.equals("github.com")) {
            return p.size() == 6 && repo(p.get(0), p.get(1)) && p.get(2).equals("releases") && p.get(3).equals("download");
        }
        return false;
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
     * {key, owner, repo, ref, path, only, head, releases, known: {path: blob sha | "quiet"},
     * assets: {name: updated_at}} (see backgroundRepos() in app.js). Names of changed notes are
     * added to `names`. One call per repository when nothing changed.
     */
    static void check(SharedPreferences sp, JSONArray repos, List<String> names) {
        if (System.currentTimeMillis() < sp.getLong("ghWaitUntil", 0)) return;
        JSONObject seen = json(sp.getString("ghSeen", "{}")); // what this check already reported
        JSONObject next = new JSONObject();
        try {
            for (int i = 0; i < repos.length(); i++) {
                JSONObject r = repos.optJSONObject(i);
                if (r == null) continue;
                String key = r.optString("key");
                String owner = r.optString("owner");
                String repo = r.optString("repo");
                if (key.isEmpty() || !repo(owner, repo)) continue;
                String base = API + "/repos/" + owner + "/" + repo;
                try {
                    if (!"releases".equals(r.optString("only"))) {
                        checkBranch(r, base, seen, next, key, names);
                    }
                    if (r.optBoolean("releases")) checkRelease(r, base, seen, next, key, names);
                } catch (NotFound e) {
                    // gone or private now: the app says so when it opens
                }
            }
        } catch (RateLimited e) {
            sp.edit().putLong("ghWaitUntil", System.currentTimeMillis() + 3_600_000L).apply();
            // keep what the repositories not reached yet had
            for (Iterator<String> it = seen.keys(); it.hasNext(); ) {
                String k = it.next();
                if (!next.has(k)) put(next, k, seen.opt(k));
            }
        } catch (Exception e) {
            return; // offline or a malformed answer: try again next period, nothing recorded
        }
        sp.edit().putString("ghSeen", next.toString()).apply();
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
        put(next, key, sha);
        // The app already has this commit, or this check already reported it.
        if (sha.equals(r.optString("head")) || sha.equals(seen.optString(key))) return;
        Object tree = getJson(base + "/git/trees/" + sha + "?recursive=1");
        if (!(tree instanceof JSONObject)) return;
        JSONArray items = ((JSONObject) tree).optJSONArray("tree");
        JSONObject known = r.optJSONObject("known");
        if (known == null) known = new JSONObject();
        String prefix = path.isEmpty() ? "" : path + "/";
        for (int i = 0; items != null && i < items.length() && names.size() < MAX_NAMES; i++) {
            JSONObject it = items.optJSONObject(i);
            if (it == null || !"blob".equals(it.optString("type"))) continue;
            String p = it.optString("path");
            if (!p.toLowerCase(Locale.ROOT).endsWith(".pdf")) continue;
            if (!path.isEmpty() && !p.equals(path) && !p.startsWith(prefix)) continue;
            String had = known.optString(p, "");
            if ("quiet".equals(had) || had.equals(it.optString("sha"))) continue;
            names.add(fileName(p));
        }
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
