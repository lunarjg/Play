package io.github.lunarjg.noteviewer;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.os.Bundle;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.util.Base64;
import android.view.View;
import android.widget.RemoteViews;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.util.regex.Pattern;

/**
 * Home screen widget "이어 읽기": the note being read (cover, title, page and progress) and the two
 * notes read before it. The web app hands over what to show (Bridge.setWidget) whenever the user
 * leaves it; a tap opens that note at its page.
 */
public class ResumeWidget extends AppWidgetProvider {
    static final String ACTION_OPEN_NOTE = "io.github.lunarjg.noteviewer.OPEN_NOTE";
    /**
     * Note ids as the app makes them: Drive file ids, "local:…", "demo:…", and those of other clouds
     * (a WebDAV path, with slashes, spaces and any letters). No control characters; the id only goes
     * back to the app (JSON-encoded) to find that note.
     */
    static final Pattern NOTE_ID = Pattern.compile("[^\\p{Cntrl}]{1,1000}");
    private static final int MAX_COVER = 2 * 1024 * 1024;
    private static final int MAX_JSON = 4 * 1024 * 1024;
    private static final int[] ROWS = {R.id.row0, R.id.row1, R.id.row2};
    private static final int[] TITLES = {R.id.title0, R.id.title1, R.id.title2};
    private static final int[] SUBS = {R.id.sub0, R.id.sub1, R.id.sub2};

    @Override
    public void onUpdate(Context ctx, AppWidgetManager mgr, int[] ids) {
        update(ctx, mgr, ids);
    }

    /** Resized: show as many recent notes as fit. */
    @Override
    public void onAppWidgetOptionsChanged(Context ctx, AppWidgetManager mgr, int id, Bundle options) {
        update(ctx, mgr, new int[] {id});
    }

    private static SharedPreferences prefs(Context ctx) {
        return ctx.getSharedPreferences("widget", Context.MODE_PRIVATE);
    }

    private static File coverFile(Context ctx) {
        return new File(ctx.getFilesDir(), "widget-cover.jpg");
    }

    /**
     * Store what to show and redraw. {"items":[{"id","name","sub","page","pages"}],"cover":base64}
     * (cover = JPEG of the first note's first page, or empty). Malformed input shows nothing.
     */
    static void save(Context ctx, String json) {
        JSONArray clean = new JSONArray();
        String cover = "";
        if (json.length() > MAX_JSON) json = "{}";
        try {
            JSONObject o = new JSONObject(json);
            JSONArray items = o.optJSONArray("items");
            for (int i = 0; items != null && i < items.length() && clean.length() < ROWS.length; i++) {
                JSONObject it = items.optJSONObject(i);
                if (it == null || !NOTE_ID.matcher(it.optString("id")).matches()) continue;
                clean.put(new JSONObject()
                        .put("id", it.optString("id"))
                        .put("name", clip(it.optString("name"), 200))
                        .put("sub", clip(it.optString("sub"), 60))
                        .put("page", Math.max(1, it.optInt("page", 1)))
                        .put("pages", Math.max(0, it.optInt("pages", 0))));
            }
            cover = o.optString("cover", "");
            // The cover is the first note's: not when that note was left out above.
            String coverId = o.optString("coverId", "");
            if (!coverId.isEmpty() && (clean.length() == 0 || !coverId.equals(clean.getJSONObject(0).optString("id")))) cover = "";
            // Texts in the app's own language (it can differ from the phone's).
            prefs(ctx).edit()
                    .putString("title", clip(o.optString("title", ""), 40))
                    .putString("empty", clip(o.optString("empty", ""), 80))
                    .apply();
        } catch (JSONException e) {
            clean = new JSONArray();
        }
        prefs(ctx).edit().putString("items", clean.toString()).apply();
        writeCover(ctx, clean.length() > 0 ? cover : "");
        AppWidgetManager mgr = AppWidgetManager.getInstance(ctx);
        int[] ids = mgr.getAppWidgetIds(new ComponentName(ctx, ResumeWidget.class));
        if (ids.length > 0) update(ctx, mgr, ids);
    }

    /** A cover the launcher refuses (too much bitmap memory) must not break the widget for good. */
    private static void update(Context ctx, AppWidgetManager mgr, int[] ids) {
        for (int id : ids) {
            int height = mgr.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 110);
            try {
                mgr.updateAppWidget(id, build(ctx, height));
            } catch (RuntimeException e) {
                //noinspection ResultOfMethodCallIgnored
                coverFile(ctx).delete();
                mgr.updateAppWidget(id, build(ctx, height));
            }
        }
    }

    private static String clip(String s, int max) {
        return s.length() > max ? s.substring(0, max) : s;
    }

    private static void writeCover(Context ctx, String base64) {
        File f = coverFile(ctx);
        if (base64.isEmpty() || base64.length() > MAX_COVER) {
            //noinspection ResultOfMethodCallIgnored
            f.delete();
            return;
        }
        File tmp = new File(f.getPath() + ".tmp"); // the widget may read the old one meanwhile
        try (FileOutputStream out = new FileOutputStream(tmp)) {
            out.write(Base64.decode(base64, Base64.DEFAULT));
        } catch (IOException | IllegalArgumentException e) {
            //noinspection ResultOfMethodCallIgnored
            tmp.delete();
            return;
        }
        if (!tmp.renameTo(f)) {
            //noinspection ResultOfMethodCallIgnored
            tmp.delete();
        }
    }

    /** heightDp: the widget's height, deciding how many of the three notes fit. */
    private static RemoteViews build(Context ctx, int heightDp) {
        RemoteViews v = new RemoteViews(ctx.getPackageName(), R.layout.widget_resume);
        String title = prefs(ctx).getString("title", "");
        String empty = prefs(ctx).getString("empty", "");
        if (!title.isEmpty()) v.setTextViewText(R.id.header, title);
        if (!empty.isEmpty()) v.setTextViewText(R.id.empty, empty);
        int rows = heightDp >= 175 ? 3 : heightDp >= 145 ? 2 : 1;
        Intent launch = ctx.getPackageManager().getLaunchIntentForPackage(ctx.getPackageName());
        if (launch != null) {
            v.setOnClickPendingIntent(R.id.header, PendingIntent.getActivity(ctx, 0, launch,
                    PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT));
        }
        JSONArray items;
        try {
            items = new JSONArray(prefs(ctx).getString("items", "[]"));
        } catch (JSONException e) {
            items = new JSONArray();
        }
        v.setViewVisibility(R.id.empty, items.length() == 0 ? View.VISIBLE : View.GONE);
        for (int i = 0; i < ROWS.length; i++) {
            JSONObject it = i < rows ? items.optJSONObject(i) : null;
            if (it == null) {
                v.setViewVisibility(ROWS[i], View.GONE);
                continue;
            }
            v.setViewVisibility(ROWS[i], View.VISIBLE);
            v.setTextViewText(TITLES[i], it.optString("name"));
            v.setTextViewText(SUBS[i], it.optString("sub"));
            Intent open = new Intent(ctx, MainActivity.class)
                    .setAction(ACTION_OPEN_NOTE)
                    .putExtra("id", it.optString("id"))
                    .putExtra("page", it.optInt("page", 1))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            v.setOnClickPendingIntent(ROWS[i], PendingIntent.getActivity(ctx, i + 1, open,
                    PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT));
            if (i == 0) {
                int pages = it.optInt("pages", 0);
                v.setViewVisibility(R.id.progress, pages > 0 ? View.VISIBLE : View.GONE);
                if (pages > 0) v.setProgressBar(R.id.progress, pages, Math.min(pages, it.optInt("page", 1)), false);
                Bitmap cover = loadCover(ctx);
                if (cover != null) v.setImageViewBitmap(R.id.cover, cover);
                else v.setImageViewResource(R.id.cover, R.drawable.widget_cover_bg);
            }
        }
        return v;
    }

    private static Bitmap loadCover(Context ctx) {
        File f = coverFile(ctx);
        if (!f.exists()) return null;
        BitmapFactory.Options o = new BitmapFactory.Options();
        o.inJustDecodeBounds = true;
        BitmapFactory.decodeFile(f.getPath(), o);
        if (o.outWidth <= 0 || o.outHeight <= 0) return null;
        // Keep it small in both directions: widget bitmaps travel to the launcher process, which
        // refuses large ones (a very tall page would otherwise stay huge).
        int sample = 1;
        while (o.outWidth / (sample * 2) >= 200 || o.outHeight / sample > 400) sample *= 2;
        o = new BitmapFactory.Options();
        o.inSampleSize = sample;
        o.inPreferredConfig = Bitmap.Config.RGB_565;
        return BitmapFactory.decodeFile(f.getPath(), o);
    }
}
