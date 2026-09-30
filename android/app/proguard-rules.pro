# The web page calls these through window.GNVNative; R8 must keep their names.
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
