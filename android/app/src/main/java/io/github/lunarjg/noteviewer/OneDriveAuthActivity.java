package io.github.lunarjg.noteviewer;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;

/**
 * Where the browser comes back after Microsoft sign-in (OneDrive.REDIRECT). Any app could open
 * this address: OneDrive.onRedirect only accepts the answer to the sign-in it started (state).
 * Shows nothing; brings the app back to the front.
 */
public class OneDriveAuthActivity extends Activity {
    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        Intent in = getIntent();
        if (savedInstanceState == null && in != null && Intent.ACTION_VIEW.equals(in.getAction())) {
            OneDrive.onRedirect(this, in.getData());
        }
        Intent back = new Intent(this, MainActivity.class);
        back.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        startActivity(back);
        finish();
    }
}
