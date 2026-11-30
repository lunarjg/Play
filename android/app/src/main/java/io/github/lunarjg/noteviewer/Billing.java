package io.github.lunarjg.noteviewer;

import android.app.Activity;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;
import android.util.Base64;

import com.android.billingclient.api.AcknowledgePurchaseParams;
import com.android.billingclient.api.BillingClient;
import com.android.billingclient.api.BillingClientStateListener;
import com.android.billingclient.api.BillingFlowParams;
import com.android.billingclient.api.BillingResult;
import com.android.billingclient.api.PendingPurchasesParams;
import com.android.billingclient.api.ProductDetails;
import com.android.billingclient.api.Purchase;
import com.android.billingclient.api.PurchasesUpdatedListener;
import com.android.billingclient.api.QueryProductDetailsParams;
import com.android.billingclient.api.QueryPurchasesParams;

import org.json.JSONObject;

import java.security.KeyFactory;
import java.security.PublicKey;
import java.security.Signature;
import java.security.spec.X509EncodedKeySpec;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * Note Viewer Pro: one Google Play in-app product ("pro"), bought once. The last state Google Play
 * reported is kept on the phone, so the app knows it offline and at once when it starts. Nothing
 * about the purchase leaves the phone: Google Play handles the payment. Everything here runs on
 * the main thread (the Billing Library calls back there; the bridge posts to it).
 */
final class Billing implements PurchasesUpdatedListener {
    static final String PRODUCT = "pro";

    interface Listener {
        /** The state changed; event: "", "bought", "pending", "canceled", "restored", "notOwned" or "error". */
        void changed(String event);
    }

    private final Context ctx;
    private final SharedPreferences sp;
    private final Listener listener;
    private final String licenseKey;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final BillingClient client;
    private ProductDetails details;
    private boolean connecting;
    private final List<Runnable> waiting = new ArrayList<>();
    private final List<Runnable> failed = new ArrayList<>();
    private boolean ended;
    /** Bumped by each purchase update: a query started before it may hold an older answer. */
    private int updates;
    /** The newest ownership question (an older answer arriving after a newer question is dropped). */
    private int querySeq;
    /** "Restore purchase" asked: the newest answer says how it went. */
    private boolean manualWaiting;

    Billing(Context ctx, String licenseKey, Listener listener) {
        this.ctx = ctx.getApplicationContext();
        this.sp = this.ctx.getSharedPreferences("billing", Context.MODE_PRIVATE);
        this.listener = listener;
        this.licenseKey = licenseKey == null ? "" : licenseKey.trim();
        client = BillingClient.newBuilder(this.ctx)
                .setListener(this)
                .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
                .build();
        sentOwned = sp.getBoolean("owned", false); // (what the page reads when it starts)
        sentPending = sp.getBoolean("pending", false);
    }

    /** {"owned", "pending", "price"} as last known ("price" "" until Google Play answered). */
    String state() {
        JSONObject o = new JSONObject();
        try {
            o.put("owned", sp.getBoolean("owned", false));
            o.put("pending", sp.getBoolean("pending", false));
            o.put("price", sp.getString("price", ""));
        } catch (Exception ignored) {
            // never
        }
        return o.toString();
    }

    /** Ask Google Play what is owned (and the price). manual: say so even when nothing changed. */
    void refresh(boolean manual) {
        connect(() -> {
            queryOwned(manual);
            queryDetails(null, true);
        }, () -> { if (manual) tell("error"); });
    }

    /** Google Play's purchase screen for Pro. */
    void buy(Activity activity) {
        if (sp.getBoolean("owned", false)) { tell("restored"); return; }
        // (the product as Google Play has it now: a price or purchase option changed since is used)
        connect(() -> queryDetails(() -> {
            if (details == null || activity.isFinishing() || activity.isDestroyed()) { tell("error"); return; }
            BillingFlowParams params = BillingFlowParams.newBuilder()
                    .setProductDetailsParamsList(Collections.singletonList(
                            BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(details).build()))
                    .build();
            BillingResult r = client.launchBillingFlow(activity, params);
            int code = r.getResponseCode();
            if (code == BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED) queryOwned(true);
            else if (code != BillingClient.BillingResponseCode.OK) tell("error");
        }, true), () -> tell("error"));
    }

    void end() {
        ended = true;
        main.removeCallbacksAndMessages(null); // (acknowledgements waiting to try again: the next start does)
        waiting.clear();
        failed.clear();
        try { client.endConnection(); } catch (Exception ignored) { /* already closed */ }
    }

    private void connect(Runnable then, Runnable orElse) {
        if (ended) return;
        if (client.isReady()) { then.run(); return; }
        waiting.add(then);
        failed.add(orElse);
        if (connecting) return;
        connecting = true;
        client.startConnection(new BillingClientStateListener() {
            @Override
            public void onBillingSetupFinished(BillingResult result) {
                main.post(() -> {
                    connecting = false;
                    boolean ok = result.getResponseCode() == BillingClient.BillingResponseCode.OK;
                    List<Runnable> run = new ArrayList<>(ok ? waiting : failed);
                    waiting.clear();
                    failed.clear();
                    if (!ended) for (Runnable r : run) r.run();
                });
            }

            @Override
            public void onBillingServiceDisconnected() {
                // The next call connects again.
                main.post(() -> {
                    connecting = false;
                    List<Runnable> run = new ArrayList<>(failed);
                    waiting.clear();
                    failed.clear();
                    if (!ended) for (Runnable r : run) r.run();
                });
            }
        });
    }

    private void queryDetails(Runnable then, boolean fresh) {
        if (details != null && !fresh) { if (then != null) then.run(); return; }
        if (fresh) details = null; // (not found now: no purchase with what was found before)
        QueryProductDetailsParams params = QueryProductDetailsParams.newBuilder()
                .setProductList(Collections.singletonList(QueryProductDetailsParams.Product.newBuilder()
                        .setProductId(PRODUCT)
                        .setProductType(BillingClient.ProductType.INAPP)
                        .build()))
                .build();
        client.queryProductDetailsAsync(params, (result, found) -> main.post(() -> {
            if (result.getResponseCode() == BillingClient.BillingResponseCode.OK && found != null) {
                for (ProductDetails d : found.getProductDetailsList()) {
                    if (!PRODUCT.equals(d.getProductId())) continue;
                    details = d;
                    ProductDetails.OneTimePurchaseOfferDetails offer = d.getOneTimePurchaseOfferDetails();
                    String price = offer == null ? "" : offer.getFormattedPrice();
                    if (!price.equals(sp.getString("price", ""))) {
                        sp.edit().putString("price", price).apply();
                        tell("");
                    }
                }
            }
            if (then != null) then.run();
        }));
    }

    private void queryOwned(boolean manual) {
        if (manual) manualWaiting = true;
        final int seq = ++querySeq;
        final int at = updates;
        QueryPurchasesParams params = QueryPurchasesParams.newBuilder()
                .setProductType(BillingClient.ProductType.INAPP).build();
        client.queryPurchasesAsync(params, (result, purchases) -> main.post(() -> {
            if (ended || seq != querySeq) return; // (a newer question answers, for a "restore" too)
            if (result.getResponseCode() != BillingClient.BillingResponseCode.OK) {
                manualDone("error");
                return; // keep what was known
            }
            // A purchase arrived while this was asked: this answer may predate it. Ask again.
            if (at != updates) { connect(() -> queryOwned(false), () -> manualDone("error")); return; }
            apply(purchases, false);
            boolean owned = sp.getBoolean("owned", false);
            boolean pending = sp.getBoolean("pending", false);
            if (manualWaiting) manualDone(owned ? "restored" : pending ? "pending" : "notOwned");
            else if (owned != sentOwned || pending != sentPending) tell(""); // (also what BillingWorker wrote meanwhile)
        }));
    }

    /** What the page was last told (BillingWorker can change the stored state without telling it). */
    private boolean sentOwned;
    private boolean sentPending;

    private void tell(String event) {
        sentOwned = sp.getBoolean("owned", false);
        sentPending = sp.getBoolean("pending", false);
        listener.changed(event);
    }

    private void manualDone(String event) {
        if (!manualWaiting) return;
        manualWaiting = false;
        tell(event);
    }

    @Override
    public void onPurchasesUpdated(BillingResult result, List<Purchase> purchases) {
        main.post(() -> {
            if (ended) return;
            int code = result.getResponseCode();
            if (code == BillingClient.BillingResponseCode.OK && purchases != null) {
                updates++;
                apply(purchases, true);
            } else if (code == BillingClient.BillingResponseCode.USER_CANCELED) {
                tell("canceled");
            } else if (code == BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED) {
                connect(() -> queryOwned(true), () -> tell("error"));
            } else {
                tell("error");
            }
        });
    }

    /**
     * What Google Play says is owned. update false: the list holds every purchase (a query), so Pro
     * not in it is not owned (refunded); true: only these purchases changed (a purchase just made).
     */
    private void apply(List<Purchase> purchases, boolean update) {
        boolean owned = false;
        boolean pending = false;
        boolean about = false; // the list says something about Pro
        for (Purchase p : purchases == null ? Collections.<Purchase>emptyList() : purchases) {
            if (!p.getProducts().contains(PRODUCT) || !verified(licenseKey, p)) continue;
            about = true;
            int s = p.getPurchaseState();
            if (s == Purchase.PurchaseState.PURCHASED) {
                owned = true;
                if (!p.isAcknowledged()) {
                    acknowledge(p);
                    BillingWorker.schedule(ctx, 15); // (also if the app closes before that works)
                }
            } else if (s == Purchase.PurchaseState.PENDING) {
                pending = true;
                BillingWorker.schedule(ctx, 60); // (completed while the app is closed: acknowledged then)
            }
        }
        boolean wasOwned = sp.getBoolean("owned", false);
        if (update && (!about || (wasOwned && !owned))) return; // (an update about something else)
        sp.edit().putBoolean("owned", owned).putBoolean("pending", pending && !owned).apply();
        if (update) tell(owned ? (wasOwned ? "" : "bought") : pending ? "pending" : "error");
    }

    /**
     * Google Play wants each purchase acknowledged within three days, or it is refunded. A failure
     * is tried again here (after 10 s, 1 min, 5 min) and at every query (each time the app comes
     * to the front, the purchase is still unacknowledged until Google Play has it).
     */
    private void acknowledge(Purchase p) {
        acknowledge(p.getPurchaseToken(), 0);
    }

    private static final long[] ACK_RETRY_MS = {10_000, 60_000, 300_000};

    private void acknowledge(String token, int attempt) {
        if (ended) return;
        AcknowledgePurchaseParams params = AcknowledgePurchaseParams.newBuilder().setPurchaseToken(token).build();
        client.acknowledgePurchase(params, r -> main.post(() -> {
            if (ended || r.getResponseCode() == BillingClient.BillingResponseCode.OK) return;
            retryAcknowledge(token, attempt);
        }));
    }

    /** The next try after a failed one, whether the acknowledgement or the connection for it failed. */
    private void retryAcknowledge(String token, int attempt) {
        if (ended || attempt >= ACK_RETRY_MS.length) return;
        main.postDelayed(() -> connect(() -> acknowledge(token, attempt + 1), () -> retryAcknowledge(token, attempt + 1)),
                ACK_RETRY_MS[attempt]);
    }

    /** Signed by Google Play with this app's license key (Play Console → Monetization setup). */
    static boolean verified(String licenseKey, Purchase p) {
        if (licenseKey == null || licenseKey.trim().isEmpty()) return true; // (no key in this build: the Billing Library's answer is taken)
        try {
            PublicKey key = KeyFactory.getInstance("RSA")
                    .generatePublic(new X509EncodedKeySpec(Base64.decode(licenseKey.trim(), Base64.DEFAULT)));
            Signature sig = Signature.getInstance("SHA1withRSA");
            sig.initVerify(key);
            sig.update(p.getOriginalJson().getBytes("UTF-8"));
            return sig.verify(Base64.decode(p.getSignature(), Base64.DEFAULT));
        } catch (Exception e) {
            return false;
        }
    }
}
