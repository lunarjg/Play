package io.github.lunarjg.winterplanner;

import android.app.Activity;
import android.util.AtomicFile;
import android.content.*;
import android.net.Uri;
import android.os.Bundle;
import android.webkit.*;
import java.io.*;
import java.util.*;
import java.util.concurrent.*;
import org.json.*;
import static java.nio.charset.StandardCharsets.UTF_8;
import static android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION;
import static android.content.Intent.FLAG_GRANT_WRITE_URI_PERMISSION;

public final class Planner extends Activity {
    private static final String HOME = "https://appassets.androidplatform.net/planner";
    private static final int READ = FLAG_GRANT_READ_URI_PERMISSION, BOTH = READ | FLAG_GRANT_WRITE_URI_PERMISSION;
    private static final int LIMIT = 12 * 1024 * 1024;
    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private final ExecutorService updates = Executors.newSingleThreadExecutor();
    private final ConcurrentMap<Integer,String> results = new ConcurrentHashMap<>();
    private SharedPreferences prefs;
    private WebView web;
    private boolean pageReady;
    private int reading;
    @Override public void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        if(pageReady)openWidget();
    }
    private void openWidget(){
        String action=getIntent().getAction();
        if(action==null||!action.startsWith(Widgets.OPEN))return;
        String route=action.substring(Widgets.OPEN.length());
        if(!route.equals("add")&&!route.equals("today")){
            try {java.time.LocalDate.parse(route);}
            catch(Exception invalid){return;}
        }
        getIntent().setAction(Intent.ACTION_MAIN);
        web.evaluateJavascript("widgetRoute("+JSONObject.quote(route)+")",null);
    }
    private String selectedDay;
    private int picking;
    private String action, export;
    private byte[] prior;
    private Uri priorUri;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        prefs = getSharedPreferences("links", MODE_PRIVATE);
        web = new WebView(this);
        android.widget.FrameLayout frame = new android.widget.FrameLayout(this);
        frame.addView(web);
        frame.setOnApplyWindowInsetsListener((v,i) -> {
            v.setPadding(i.getSystemWindowInsetLeft(),i.getSystemWindowInsetTop(),
                         i.getSystemWindowInsetRight(),i.getSystemWindowInsetBottom());
            return i;
        });
        setContentView(frame);
        WebSettings s = web.getSettings();
        s.setAllowFileAccess(false);
        s.setAllowContentAccess(false);
        s.setBlockNetworkLoads(true);
        s.setDomStorageEnabled(true);
        s.setJavaScriptEnabled(true);
        web.setWebChromeClient(new WebChromeClient());
        web.setWebViewClient(new WebViewClient(){
            @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) { return true; }
            @Override public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest r) {
                return new WebResourceResponse("text/plain","UTF-8",null);
            }
        });
        web.addJavascriptInterface(new Bridge(),"PlannerFiles");
        try (InputStream in=getAssets().open("index.html")) {
            ByteArrayOutputStream html=new ByteArrayOutputStream();
            byte[] buffer=new byte[8192];
            int n;
            while ((n=in.read(buffer))!=-1) html.write(buffer,0,n);
            web.loadDataWithBaseURL(HOME,html.toString("UTF-8"),"text/html","UTF-8",HOME);
        } catch(IOException e) { throw new IllegalStateException(e); }
    }
    @Override public void onPause() { web.onPause(); super.onPause(); }
    @Override public void onResume() { super.onResume(); web.onResume(); }
    @Override public void onDestroy() {
        io.shutdown();
        updates.shutdown();
        web.destroy();
        super.onDestroy();
    }

    private void reply(int id, String data, String error) {
        runOnUiThread(() -> {
            if (isDestroyed()) return;
            if (data != null) results.put(id,data);
            web.evaluateJavascript("plannerReply("+id+","+JSONObject.quote(error)+")",null);
        });
    }
    private final class Bridge {
        @JavascriptInterface public String take(int id) { return results.remove(id); }
        @JavascriptInterface public void request(int id, String method, String arg) {
            if ("mac".equals(method) || "phone".equals(method) || "import".equals(method) || "save".equals(method))
                runOnUiThread(() -> pick(id,method,arg));
            else if ("ready".equals(method)) runOnUiThread(()->{
                pageReady=true;openWidget();reply(id,"","");
            });
            else if ("pin".equals(method)) runOnUiThread(()->{
                try {reply(id,Boolean.toString(Widgets.pin(Planner.this,arg)),"");}
                catch(RuntimeException e){reply(id,null,"위젯을 추가할 수 없습니다.");}
            });
            else if ("calendar".equals(method)) runOnUiThread(()->{
                if(checkSelfPermission(android.Manifest.permission.READ_CALENDAR)==0){
                    io.execute(()->perform(id,method,arg,null));
                }else if(reading==0){
                    reading=id;selectedDay=arg;
                    requestPermissions(new String[]{android.Manifest.permission.READ_CALENDAR},2);
                }else reply(id,null,"권한 요청 중입니다.");
            });
            else if ("exportEvent".equals(method)) runOnUiThread(()->{
                try { startActivity(DeviceCalendar.draft(arg));reply(id,"",""); }
                catch(Exception e){reply(id,null,"기기에서 일정을 저장할 캘린더 앱을 확인하세요.");}
            });
            else if ("update".equals(method)||"install".equals(method)) updates.execute(()->{
                try { reply(id,Update.check(Planner.this,method.equals("install")),""); }
                catch(Exception e) { reply(id,null,"업데이트 검증 실패"); }
            });
            else io.execute(() -> perform(id,method,arg,null));
        }
    }
    @Override public void onRequestPermissionsResult(int code,String[] names,int[] grants){
        super.onRequestPermissionsResult(code,names,grants);
        if(code!=2||reading==0)return;
        int id=reading;String day=selectedDay;reading=0;
        if(grants.length>0 && grants[0]==0)io.execute(()->perform(id,"calendar",day,null));
        else reply(id,null,"기기 캘린더를 읽으려면 앱 설정에서 캘린더 권한을 허용하세요.");
    }
    private void pick(int id, String method, String arg) {
        if (picking != 0) { reply(id,null,"열린 파일 선택 창을 먼저 닫아 주세요."); return; }
        boolean save = method.equals("save");
        Intent i = new Intent(save ? Intent.ACTION_CREATE_DOCUMENT : Intent.ACTION_OPEN_DOCUMENT);
        i.addCategory(Intent.CATEGORY_OPENABLE).setType(save ? "application/json" : "*/*");
        try {
            if (save) {
                JSONObject file = new JSONObject(arg);
                i.putExtra(Intent.EXTRA_TITLE,file.getString("name"));
                export = file.getString("text");
            } else i.addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION | (method.equals("phone") ? BOTH : READ));
            picking=id; action=method;
            startActivityForResult(i,1);
        } catch (Exception e) { picking=0; export=null; reply(id,null,"파일 선택기를 열 수 없습니다."); }
    }
    @Override protected void onActivityResult(int code,int result,Intent intent) {
        super.onActivityResult(code,result,intent);
        if(code!=1 || picking==0) return;
        int id=picking;
        String method=action, text=export;
        picking=0; export=null;
        Uri uri=result==RESULT_OK && intent!=null ? intent.getData() : null;
        if(uri==null || !"content".equals(uri.getScheme())) { reply(id,null,"파일 선택을 취소했습니다."); return; }
        io.execute(() -> perform(id,method,text,uri));
    }
    private Uri link(String key) throws IOException {
        String v=prefs.getString(key,null);
        if(v==null) throw new IOException();
        return Uri.parse(v);
    }
    private byte[] read(Uri uri) throws IOException {
        try (InputStream in=getContentResolver().openInputStream(uri)) {
            ByteArrayOutputStream out=new ByteArrayOutputStream();
            byte[] buf=new byte[16384];
            int n;
            while ((n=in.read(buf))!=-1) {
                if(out.size()+n>LIMIT) throw new IOException();
                out.write(buf,0,n);
            }
            return out.toByteArray();
        }
    }
    private void write(Uri uri,String text) throws IOException {
        byte[] data=text.getBytes(UTF_8);
        if(data.length>LIMIT) throw new IOException();
        try (OutputStream out=getContentResolver().openOutputStream(uri,"wt")) { out.write(data); }
    }
    // A provider may truncate its document before a write fails. Save both
    // versions privately and repair only a byte prefix of our own interrupted write.
    private AtomicFile journal() {
        return new AtomicFile(new File(getNoBackupFilesDir(),"pending-write"));
    }
    private void remember(Uri uri,byte[] before,byte[] after) throws IOException {
        AtomicFile log=journal();
        FileOutputStream stream=log.startWrite();
        try {
            DataOutputStream out=new DataOutputStream(stream);
            out.writeUTF(uri.toString());
            out.writeInt(before.length);out.write(before);
            out.writeInt(after.length);out.write(after);
            out.flush();
            log.finishWrite(stream);
        } catch(IOException e){ log.failWrite(stream);throw e; }
    }
    private byte[] readQueue(Uri uri) throws Exception {
        byte[] current=read(uri);
        AtomicFile log=journal();
        if(!log.getBaseFile().exists())return current;
        try(DataInputStream in=new DataInputStream(new BufferedInputStream(log.openRead()))){
            if(!in.readUTF().equals(uri.toString()))return current;
            int size=in.readInt();
            if(size<1||size>LIMIT)throw new IOException();
            byte[] before=new byte[size];in.readFully(before);
            int length=in.readInt();
            if(length<1||length>LIMIT)throw new IOException();
            if(current.length<length){
                for(byte b:current)if(in.readByte()!=b)return current;
                if(current.length>0){
                    try {new JSONObject(new String(current,UTF_8));return current;}
                    catch(JSONException truncated){}
                }
                if(!Arrays.equals(current,read(uri)))throw new IOException();
                write(uri,new String(before,UTF_8));
                current=read(uri);
                if(!Arrays.equals(current,before))throw new IOException();
            }
        }
        log.delete();
        return current;
    }
    private void release(String key) {
        int rights=key.equals("phone") ? BOTH : READ;
        try { getContentResolver().releasePersistableUriPermission(link(key),rights); }
        catch (Exception ignored) {}
        prefs.edit().remove(key).commit();
        prior=null;
    }
    // Only user-selected documents are accessible. Never accept a URI from JavaScript.
    private void perform(int id,String method,String arg,Uri uri) {
        String data="";
        try {
            switch (method) {
                case "widget": Widgets.save(this,arg); break;
                case "calendar":
                    try { data=DeviceCalendar.read(this,arg); }
                    catch(Exception e){reply(id,null,"캘린더 권한과 날짜를 확인하세요. 한 달 최대 1,500건입니다.");return;}
                    break;
                case "mac": case "phone": {
                    boolean phone=method.equals("phone");
                    JSONObject obj=new JSONObject(new String(phone?readQueue(uri):read(uri),UTF_8));
                    String kind=obj.getString("kind");
                    if (obj.getInt("format")!=1 || !(phone ?
                        kind.equals("phone-edits") || (kind.equals("empty") && obj.length()==2)
                        : kind.equals("mobile-snapshot"))) {
                        reply(id,null,phone?"WinterPlanner-Android.json을 선택하세요.":"Mac에서 먼저 동기화한 뒤 WinterPlanner-Mac.json을 선택하세요.");
                        return;
                    }
                    if (uri.toString().equals(prefs.getString(phone?"mac":"phone",null))) throw new IOException();
                    getContentResolver().takePersistableUriPermission(uri,phone?BOTH:READ);
                    if (!uri.toString().equals(prefs.getString(method,null))) release(method);
                    prefs.edit().putString(method,uri.toString()).commit();
                    break;
                }
                case "status": data=new JSONObject().put("mac",prefs.contains("mac")).put("phone",prefs.contains("phone")).toString(); break;
                case "disconnect": release("mac"); release("phone"); break;
                case "import": data=new String(read(uri),UTF_8); break;
                case "save":
                    if (uri.toString().equals(prefs.getString("mac",null)) || uri.toString().equals(prefs.getString("phone",null))) throw new IOException();
                    write(uri,arg); break;
                case "snapshot": data=new String(read(link("mac")),UTF_8); break;
                case "queue":
                    priorUri=link("phone"); prior=readQueue(priorUri);
                    data=new String(prior,UTF_8); break;
                case "commit": {
                    Uri target=link("phone");
                    if (prior==null || !target.equals(priorUri) || !Arrays.equals(prior,read(target))) {
                        reply(id,null,"변경 파일이 갱신됐습니다. 다시 동기화하세요."); return;
                    }
                    if (!"phone-edits".equals(new JSONObject(arg).getString("kind"))) throw new IOException();
                    byte[] next=arg.getBytes(UTF_8);
                    if(next.length>LIMIT)throw new IOException();
                    remember(target,prior,next);
                    write(target,arg);
                    prior=null;
                    if(!Arrays.equals(readQueue(target),next)) throw new IOException();
                    break;
                }
                default: throw new IOException();
            }
            reply(id,data,"");
        } catch(Exception e) { reply(id,null,"JSON 파일과 읽기·쓰기 권한, 인터넷 연결을 확인하세요. 편집 내용은 기기에 남습니다."); }
    }
}
