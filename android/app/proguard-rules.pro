# The web page calls these through window.GNVNative; R8 must keep their names.
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}

# WorkManager creates the background sync worker by reflection.
-keep class io.github.lunarjg.noteviewer.SyncWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}

# WorkManager also creates the Pro purchase check by reflection.
-keep class io.github.lunarjg.noteviewer.BillingWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}
