package io.github.lunarjg.noteviewer;

import android.content.Context;
import android.content.SharedPreferences;

import androidx.annotation.NonNull;
import androidx.work.BackoffPolicy;
import androidx.work.Constraints;
import androidx.work.ExistingWorkPolicy;
import androidx.work.NetworkType;
import androidx.work.OneTimeWorkRequest;
import androidx.work.WorkManager;
import androidx.work.Worker;
import androidx.work.WorkerParameters;

import com.android.billingclient.api.AcknowledgePurchaseParams;
import com.android.billingclient.api.BillingClient;
import com.android.billingclient.api.BillingClientStateListener;
import com.android.billingclient.api.BillingResult;
import com.android.billingclient.api.PendingPurchasesParams;
import com.android.billingclient.api.Purchase;
import com.android.billingclient.api.QueryPurchasesParams;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

/**
 * Finishes a Pro purchase without the app open: Google Play refunds a purchase that isn't
 * acknowledged within three days, and a pending payment may complete while the app is closed. Asks
 * Google Play what is owned, acknowledges what isn't yet, and keeps the answer where Billing reads
 * it. Tried again (with growing waits, on a network) until nothing is left unacknowledged or pending.
 */
public class BillingWorker extends Worker {
    private static final String NAME = "pro-purchase";

    public BillingWorker(@NonNull Context context, @NonNull WorkerParameters params) {
        super(context, params);
    }

    /**
     * Check in about `minutes`. One check at a time; a new request replaces one waiting or running
     * (so a purchase seen now is never left to a check that already looked and found nothing).
     */
    static void schedule(Context ctx, long minutes) {
        try {
            OneTimeWorkRequest req = new OneTimeWorkRequest.Builder(BillingWorker.class)
                    .setInitialDelay(minutes, TimeUnit.MINUTES)
                    .setConstraints(new Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                    .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 10, TimeUnit.MINUTES)
                    .build();
            WorkManager.getInstance(ctx.getApplicationContext()).enqueueUniqueWork(NAME, ExistingWorkPolicy.REPLACE, req);
        } catch (Exception ignored) {
            // the app's own checks at each start still do it
        }
    }

    @NonNull
    @Override
    public Result doWork() {
        Context ctx = getApplicationContext();
        BillingClient client = BillingClient.newBuilder(ctx)
                .setListener((r, p) -> { /* nothing bought here */ })
                .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
                .build();
        try {
            CountDownLatch ready = new CountDownLatch(1);
            AtomicBoolean ok = new AtomicBoolean(false);
            client.startConnection(new BillingClientStateListener() {
                @Override
                public void onBillingSetupFinished(@NonNull BillingResult result) {
                    ok.set(result.getResponseCode() == BillingClient.BillingResponseCode.OK);
                    ready.countDown();
                }

                @Override
                public void onBillingServiceDisconnected() {
                    ready.countDown();
                }
            });
            if (!ready.await(60, TimeUnit.SECONDS) || !ok.get()) return Result.retry();

            CountDownLatch answered = new CountDownLatch(1);
            AtomicReference<List<Purchase>> found = new AtomicReference<>(null);
            client.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.INAPP).build(),
                    (result, purchases) -> {
                        if (result.getResponseCode() == BillingClient.BillingResponseCode.OK) {
                            found.set(purchases == null ? new ArrayList<>() : purchases);
                        }
                        answered.countDown();
                    });
            if (!answered.await(60, TimeUnit.SECONDS) || found.get() == null) return Result.retry();

            String key = ctx.getString(R.string.play_license_key);
            boolean owned = false;
            boolean pending = false;
            boolean unacknowledged = false;
            for (Purchase p : found.get()) {
                if (!p.getProducts().contains(Billing.PRODUCT) || !Billing.verified(key, p)) continue;
                if (p.getPurchaseState() == Purchase.PurchaseState.PENDING) { pending = true; continue; }
                if (p.getPurchaseState() != Purchase.PurchaseState.PURCHASED) continue;
                owned = true;
                if (p.isAcknowledged()) continue;
                CountDownLatch acked = new CountDownLatch(1);
                AtomicBoolean done = new AtomicBoolean(false);
                client.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(p.getPurchaseToken()).build(), r -> {
                    done.set(r.getResponseCode() == BillingClient.BillingResponseCode.OK);
                    acked.countDown();
                });
                if (!acked.await(60, TimeUnit.SECONDS) || !done.get()) unacknowledged = true;
            }
            // Only good news is stored here (a completed purchase): what isn't owned (a refund) is
            // the app's own check at its next start, which knows what it told the page.
            if (owned) {
                SharedPreferences sp = ctx.getSharedPreferences("billing", Context.MODE_PRIVATE);
                sp.edit().putBoolean("owned", true).putBoolean("pending", false).apply();
            }
            if (isStopped()) return Result.retry();
            return unacknowledged || (pending && !owned) ? Result.retry() : Result.success();
        } catch (InterruptedException e) {
            return Result.retry();
        } finally {
            try { client.endConnection(); } catch (Exception ignored) { /* closed */ }
        }
    }
}
