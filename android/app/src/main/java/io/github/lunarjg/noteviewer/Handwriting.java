package io.github.lunarjg.noteviewer;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Rect;
import android.util.Base64;

import com.google.mlkit.common.MlKitException;
import com.google.mlkit.vision.common.InputImage;
import com.google.mlkit.vision.text.Text;
import com.google.mlkit.vision.text.TextRecognition;
import com.google.mlkit.vision.text.TextRecognizer;
import com.google.mlkit.vision.text.korean.KoreanTextRecognizerOptions;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * Handwriting search: reads the text on a page image with ML Kit text recognition (the Korean
 * model, which also reads Latin script). It runs on the phone; Google Play services provides the
 * recognizer and fetches it the first time it is used.
 */
final class Handwriting {
    interface Callback {
        void done(String json);
    }

    /** Page images are ~1600 px wide JPEGs; anything far larger is not ours. */
    private static final int MAX_BASE64 = 16 * 1024 * 1024;
    private static final long MAX_PIXELS = 12_000_000L;

    private TextRecognizer recognizer;

    private synchronized TextRecognizer client() {
        if (recognizer == null) {
            recognizer = TextRecognition.getClient(new KoreanTextRecognizerOptions.Builder().build());
        }
        return recognizer;
    }

    /**
     * Answers {"lines":[{"t":text,"b":[x,y,w,h]}]} with boxes as fractions of the image, or
     * {"error":"model"} while the recognizer is still being downloaded, or {"error":…}.
     */
    void read(String base64Jpeg, Callback cb) {
        if (base64Jpeg == null || base64Jpeg.length() > MAX_BASE64) {
            cb.done(error("bad_image"));
            return;
        }
        Bitmap bmp;
        try {
            byte[] bytes = Base64.decode(base64Jpeg, Base64.DEFAULT);
            BitmapFactory.Options bounds = new BitmapFactory.Options();
            bounds.inJustDecodeBounds = true;
            BitmapFactory.decodeByteArray(bytes, 0, bytes.length, bounds);
            // Pages arrive ~1600 px wide (≤ 5 MP); refuse anything far bigger before allocating it.
            bmp = bounds.outWidth > 0 && bounds.outHeight > 0 && (long) bounds.outWidth * bounds.outHeight <= MAX_PIXELS
                    ? BitmapFactory.decodeByteArray(bytes, 0, bytes.length) : null;
        } catch (IllegalArgumentException | OutOfMemoryError e) {
            bmp = null;
        }
        if (bmp == null) {
            cb.done(error("bad_image"));
            return;
        }
        final Bitmap image = bmp;
        final int w = image.getWidth();
        final int h = image.getHeight();
        client().process(InputImage.fromBitmap(image, 0))
                .addOnSuccessListener(text -> {
                    image.recycle();
                    cb.done(lines(text, w, h));
                })
                .addOnFailureListener(e -> {
                    image.recycle();
                    boolean downloading = e instanceof MlKitException
                            && ((MlKitException) e).getErrorCode() == MlKitException.UNAVAILABLE;
                    cb.done(error(downloading ? "model" : "failed"));
                });
    }

    synchronized void close() {
        if (recognizer != null) {
            recognizer.close();
            recognizer = null;
        }
    }

    private static String lines(Text text, int w, int h) {
        try {
            JSONArray arr = new JSONArray();
            for (Text.TextBlock block : text.getTextBlocks()) {
                for (Text.Line line : block.getLines()) {
                    JSONObject o = new JSONObject();
                    o.put("t", line.getText());
                    Rect r = line.getBoundingBox();
                    if (r != null && w > 0 && h > 0) {
                        JSONArray b = new JSONArray();
                        b.put(frac(r.left, w));
                        b.put(frac(r.top, h));
                        b.put(frac(r.width(), w));
                        b.put(frac(r.height(), h));
                        o.put("b", b);
                    }
                    arr.put(o);
                }
            }
            return new JSONObject().put("lines", arr).toString();
        } catch (JSONException e) {
            return error("failed");
        }
    }

    private static double frac(int v, int total) {
        return Math.round(Math.max(0, Math.min(1, (double) v / total)) * 10000) / 10000.0;
    }

    private static String error(String code) {
        try {
            return new JSONObject().put("error", code).toString();
        } catch (JSONException e) {
            return "{\"error\":\"failed\"}";
        }
    }
}
