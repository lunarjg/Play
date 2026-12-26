package io.github.lunarjg.winterplanner;

import android.app.Activity;
import android.content.*;
import android.content.pm.*;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.provider.*;
import java.io.*;
import java.net.*;
import java.security.MessageDigest;
import java.util.Arrays;
import org.json.JSONObject;

public final class Update extends ContentProvider {
    private static final String ROOT="https://raw.githubusercontent.com/lunarjg/Play/winter-planner-standalone/PlannerAndroid/";
    private static final Uri APK=Uri.parse("content://io.github.lunarjg.winterplanner.update/planner.apk");
    private static File file(Context c) { return new File(c.getCacheDir(),"planner.apk"); }
    @Override public boolean onCreate(){return true;}
    @Override public String getType(Uri uri){return "application/vnd.android.package-archive";}
    @Override public ParcelFileDescriptor openFile(Uri uri,String mode) throws FileNotFoundException {
        if(!APK.equals(uri)||!"r".equals(mode))throw new FileNotFoundException();
        return ParcelFileDescriptor.open(file(getContext()),ParcelFileDescriptor.MODE_READ_ONLY);
    }
    @Override public Cursor query(Uri uri,String[] fields,String where,String[] args,String sort){
        if(!APK.equals(uri))return null;
        MatrixCursor rows=new MatrixCursor(new String[]{OpenableColumns.DISPLAY_NAME,OpenableColumns.SIZE});
        rows.addRow(new Object[]{"WinterPlanner.apk",file(getContext()).length()});
        return rows;
    }
    @Override public Uri insert(Uri uri, ContentValues v){throw new UnsupportedOperationException();}
    @Override public int delete(Uri uri,String where,String[] args){throw new UnsupportedOperationException();}
    @Override public int update(Uri uri,ContentValues v,String where,String[] args){throw new UnsupportedOperationException();}

    private static void fetch(String name,OutputStream out,int max) throws IOException {
        HttpURLConnection c=(HttpURLConnection)new URL(ROOT+name).openConnection();
        c.setInstanceFollowRedirects(false);
        c.setConnectTimeout(10000);c.setReadTimeout(15000);
        try {
            if(c.getResponseCode()!=200)throw new IOException();
            try(InputStream in=c.getInputStream()){
                byte[] buf=new byte[16384];
                int n;
                while((n=in.read(buf))!=-1){
                    if((max-=n)<0)throw new IOException();
                    out.write(buf,0,n);
                }
            }
        } finally { c.disconnect(); }
    }
    @SuppressWarnings("deprecation")
    private static long code(PackageInfo info) {
        return android.os.Build.VERSION.SDK_INT>=28 ? info.getLongVersionCode() : info.versionCode;
    }

    @SuppressWarnings("deprecation")
    private static PackageInfo verified(PackageManager pm, PackageInfo own, File candidate, JSONObject meta) throws Exception {
        if (!candidate.isFile() || candidate.length()>16*1024*1024) throw new IOException();
        MessageDigest digest=MessageDigest.getInstance("SHA-256");
        try(FileInputStream in=new FileInputStream(candidate)){
            byte[] buf=new byte[16384];
            int n;while((n=in.read(buf))!=-1)digest.update(buf,0,n);
        }
        StringBuilder hex=new StringBuilder();
        for(byte b:digest.digest())hex.append(String.format("%02x",b&255));
        if(!hex.toString().equals(meta.getString("sha256")))throw new IOException();
        PackageInfo next=pm.getPackageArchiveInfo(candidate.getPath(),PackageManager.GET_SIGNATURES);
        if(next==null || !own.packageName.equals(next.packageName) || code(next)!=meta.getLong("code") ||
           code(next)<=code(own) || next.versionName==null || next.versionName.isEmpty() ||
           own.signatures==null || own.signatures.length==0 || !Arrays.equals(next.signatures,own.signatures))
            throw new IOException();
        return next;
    }

    // Activities can be recreated with a download still running. Serialize all
    // writes to the shared APK and never install an unverified cache entry.
    @SuppressWarnings("deprecation")
    static synchronized String check(Activity activity,boolean install) throws Exception {
        PackageManager pm=activity.getPackageManager();
        PackageInfo own=pm.getPackageInfo(activity.getPackageName(),PackageManager.GET_SIGNATURES);
        SharedPreferences prefs=activity.getSharedPreferences("updates",Context.MODE_PRIVATE);
        File apk=file(activity), tmp=new File(activity.getCacheDir(),"download.apk");
        String cached=prefs.getString("verified",null);
        PackageInfo next=null;
        if(install && cached!=null){
            try {
                next=verified(pm,own,apk,new JSONObject(cached));
            } catch(Exception stale){
                // Interrupted cache replacement or eviction. Fetch fresh metadata
                // below, but require a new tap before installing a replacement.
                prefs.edit().remove("verified").apply();
            }
        }
        if(next==null){
            ByteArrayOutputStream manifest=new ByteArrayOutputStream();
            fetch("version.json",manifest,2048);
            JSONObject meta=new JSONObject(manifest.toString("UTF-8"));
            long remote=meta.getLong("code");
            if(remote<=code(own)){
                prefs.edit().remove("verified").apply();
                return "";
            }
            try {
                try(FileOutputStream out=new FileOutputStream(tmp)){
                    fetch("planner-"+remote+".apk",out,16*1024*1024);
                }
                next=verified(pm,own,tmp,meta);
                if(!tmp.renameTo(apk))throw new IOException();
                prefs.edit().putString("verified",meta.toString()).apply();
                return next.versionName;
            } finally {
                if(tmp.exists())tmp.delete();
            }
        }
        if(install)activity.runOnUiThread(()->{
            if(activity.isFinishing()||activity.isDestroyed())return;
            try {
                if(!pm.canRequestPackageInstalls()){
                    activity.startActivity(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:"+own.packageName)));
                }else activity.startActivity(new Intent(Intent.ACTION_VIEW)
                    .setDataAndType(APK,"application/vnd.android.package-archive")
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION));
            } catch(ActivityNotFoundException|SecurityException e){
                android.widget.Toast.makeText(activity,"설치 화면을 열지 못했습니다.",1).show();
            }
        });
        return next.versionName;
    }
}
