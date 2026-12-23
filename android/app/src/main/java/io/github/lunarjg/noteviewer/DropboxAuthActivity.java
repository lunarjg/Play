package io.github.lunarjg.noteviewer;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;

/**
 * Where the browser comes back after Dropbox sign-in (Cloud.DROPBOX_REDIRECT). Any app could open
 * this address: Cloud.onDropboxRedirect only accepts the answer to the sign-in it started (state).
 */
public class DropboxAuthActivity extends Activity {
    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        Intent in = getIntent();
        if (savedInstanceState == null && in != null && Intent.ACTION_VIEW.equals(in.getAction())) {
            Cloud.onDropboxRedirect(this, in.getData());
        }
        Intent back = new Intent(this, MainActivity.class);
        back.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        startActivity(back);
        finish();
    }
}
