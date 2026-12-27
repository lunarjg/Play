package io.github.lunarjg.winterplanner;

import android.app.*;
import android.content.*;
import android.graphics.*;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.*;
import android.util.AtomicFile;
import android.view.*;
import android.widget.*;
import java.io.*;
import java.time.*;
import java.util.*;
import java.util.concurrent.*;
import org.json.*;
import static java.nio.charset.StandardCharsets.UTF_8;
import static android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION;
import static android.content.Intent.FLAG_GRANT_WRITE_URI_PERMISSION;

public final class Planner extends Activity {
    private static final int READ=FLAG_GRANT_READ_URI_PERMISSION, BOTH=READ|FLAG_GRANT_WRITE_URI_PERMISSION;
    private static final int LIMIT=12*1024*1024;
    private final ExecutorService io=Executors.newSingleThreadExecutor(),updates=Executors.newSingleThreadExecutor();
    private final Handler handler=new Handler(Looper.getMainLooper());
    SharedPreferences prefs;
    private AtomicFile store;
    JSONObject local=Sync.empty(), projection=new JSONObject();
    LocalDate day=LocalDate.now();
    int tab,mode;
    private boolean active,busy,again,blocked,checking;
    private String action,export,committed;
    private String message="";
    private int picking;
    private LocalDate requestedDay;
    int green=0xff196b54,ink=0xff182e29,muted=0xff536961,pale=0xffdef1e7,paper=0xffffffff;
    private int canvas=0xfff3f6f3;
    LinearLayout body,nav,header;
    ScrollView scroll;
    CalendarScreen calendar;
    private final Runnable periodic=new Runnable(){
        public void run(){
            if(!active)return;
            if(automatic())sync(false);
            handler.postDelayed(this,60000);
        }
    };

    @Override public void onCreate(Bundle state){
        super.onCreate(state);
        prefs=getSharedPreferences("links",MODE_PRIVATE);
        store=new AtomicFile(new File(getNoBackupFilesDir(),"native-planner.json"));
        if(store.getBaseFile().exists()||new File(store.getBaseFile()+".bak").exists()){
            try {local=new JSONObject(new String(store.readFully(),UTF_8));}
            catch(Exception e){blocked=true;message="저장 파일을 읽지 못해 쓰기를 중단했습니다. 기존 앱을 삭제하지 마세요.";tab=4;}
        }
        committed=local.toString();
        mode=prefs.getInt("view",0);
        green=prefs.getInt("accent",green);
        calendar=new CalendarScreen(this);
        LinearLayout root=column();
        root.setBackgroundColor(canvas);
        root.setOnApplyWindowInsetsListener((v,i)->{
            v.setPadding(i.getSystemWindowInsetLeft(),i.getSystemWindowInsetTop(),
                         i.getSystemWindowInsetRight(),i.getSystemWindowInsetBottom());return i;
        });
        header=row();header.setPadding(dp(18),dp(10),dp(14),dp(6));root.addView(header);
        scroll=new ScrollView(this);scroll.setFillViewport(true);
        body=column();body.setPadding(dp(12),0,dp(12),dp(28));scroll.addView(body);
        root.addView(scroll,new LinearLayout.LayoutParams(-1,0,1));
        nav=row();nav.setPadding(dp(5),dp(6),dp(5),dp(7));nav.setBackgroundColor(paper);root.addView(nav);
        setContentView(root);
        render();route(getIntent());
        if(prefs.getBoolean("checkDaily",true)&&System.currentTimeMillis()-prefs.getLong("checked",0)>86400000L)
            update(false,true);
    }
    @Override protected void onNewIntent(Intent i){super.onNewIntent(i);setIntent(i);route(i);}
    private void route(Intent i){
        String a=i.getAction();
        if(a==null||!a.startsWith(Widgets.OPEN))return;
        String s=a.substring(Widgets.OPEN.length());
        try{
            LocalDate date=s.equals("add")||s.equals("today")?LocalDate.now():LocalDate.parse(s);
            if(date.getYear()<1900||date.getYear()>2200)return;
            day=date;go(0);
            if(s.equals("add"))calendar.editor(null,day,null);
        }catch(Exception e){toast("날짜를 확인하세요.");}
        i.setAction(Intent.ACTION_MAIN);
    }
    @Override protected void onResume(){
        super.onResume();active=true;handler.removeCallbacks(periodic);handler.postDelayed(periodic,900);
    }
    @Override protected void onPause(){active=false;handler.removeCallbacks(periodic);super.onPause();}
    @Override protected void onDestroy(){handler.removeCallbacksAndMessages(null);io.shutdown();updates.shutdown();super.onDestroy();}
    @Override public void onBackPressed(){if(tab!=0)go(0);else super.onBackPressed();}
    int dp(int n){return Math.round(n*getResources().getDisplayMetrics().density);}
    LinearLayout column(){LinearLayout l=new LinearLayout(this);l.setOrientation(LinearLayout.VERTICAL);return l;}
    LinearLayout row(){LinearLayout l=new LinearLayout(this);l.setGravity(Gravity.CENTER_VERTICAL);return l;}
    GradientDrawable rounded(int c,int r){GradientDrawable g=new GradientDrawable();g.setColor(c);g.setCornerRadius(dp(r));return g;}
    LinearLayout card(){
        LinearLayout c=column();c.setPadding(dp(14),dp(12),dp(14),dp(12));c.setBackground(rounded(paper,19));
        LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,-2);lp.topMargin=dp(10);body.addView(c,lp);return c;
    }
    TextView label(String text,int size,boolean bold){
        TextView t=new TextView(this);t.setText(text);t.setTextSize(size);t.setTextColor(ink);
        t.setPadding(dp(3),dp(4),dp(3),dp(4));if(bold)t.setTypeface(Typeface.DEFAULT_BOLD);return t;
    }
    TextView button(String text,Runnable task){
        TextView t=label(text,14,true);t.setGravity(Gravity.CENTER);t.setTextColor(green);
        t.setBackground(rounded(pale,14));t.setMinHeight(dp(44));t.setPadding(dp(8),dp(6),dp(8),dp(6));
        t.setFocusable(true);t.setOnClickListener(v->task.run());return t;
    }
    TextView primary(String text,Runnable task){
        TextView t=button(text,task);t.setTextColor(Color.WHITE);t.setBackground(rounded(green,16));return t;
    }
    EditText input(String hint,String value){
        EditText e=new EditText(this);e.setSingleLine();e.setTextColor(ink);e.setHintTextColor(muted);
        e.setHint(hint);e.setText(value);e.setTextSize(16);return e;
    }
    void weight(LinearLayout r,View v){LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(0,-2,1);p.setMargins(dp(2),dp(2),dp(2),dp(2));r.addView(v,p);}
    void toast(String text){Toast.makeText(this,text,Toast.LENGTH_LONG).show();}
    void problem(Exception e){toast(e.getMessage()==null?"작업을 완료하지 못했습니다.":e.getMessage());}
    JSONObject snapshot(){JSONObject s=local.optJSONObject("snapshot");return s==null?new JSONObject():s;}
    boolean paired(){return local.optJSONObject("snapshot")!=null;}
    boolean automatic(){return local.optBoolean("automatic")&&prefs.contains("mac")&&prefs.contains("phone");}
    void go(int n){tab=n;render();scroll.scrollTo(0,0);}
    void render(){
        if(isDestroyed())return;
        body.removeAllViews();nav.removeAllViews();header.removeAllViews();
        String[] names={"일정","집중","목표","통계","연결"};
        TextView title=label(tab==0?"Winter Planner":names[tab],23,true);weight(header,title);
        int pending=local.optJSONArray("ops")==null?0:local.optJSONArray("ops").length();
        if(pending>0)header.addView(button(pending+"건 대기",()->go(4)));
        if(tab==0)header.addView(primary("＋ 일정",()->calendar.editor(null,day,null)));
        for(int i=0;i<names.length;i++){
            final int n=i;
            TextView t=button(names[i]+(n==4&&prefs.contains("available")?" •":""),()->go(n));
            if(i!=tab){t.setBackgroundColor(paper);t.setTextColor(muted);}else t.setSelected(true);
            weight(nav,t);
        }
        try{
            if(tab==4)settings();
            else if(tab==0){projection=Events.project(local,day);calendar.render();}
            else Study.render(this,tab);
        }catch(Exception e){body.addView(label("화면을 여는 중 오류가 발생했습니다. "+e.getMessage(),14,false));}
    }
    void enqueue(JSONObject op) throws Exception {
        JSONArray ops=local.getJSONArray("ops");
        if(ops.length()>=1000)throw new IOException("먼저 Mac에서 동기화하세요.");
        if(!op.has("id"))op.put("id",UUID.randomUUID().toString().toUpperCase(Locale.ROOT));
        ops.put(op);persist();
    }
    void persist() throws Exception {save();render();if(automatic())sync(false);}
    private void save() throws Exception {
        try{
            if(blocked)throw new IOException("저장 파일 오류로 변경할 수 없습니다.");
            String next=local.toString();
            byte[] bytes=next.getBytes(UTF_8);
            if(bytes.length>32*1024*1024)throw new IOException("저장 공간 한도를 초과했습니다.");
            FileOutputStream out=store.startWrite();
            try{out.write(bytes);store.finishWrite(out);}catch(Exception e){store.failWrite(out);throw e;}
            committed=next;
        }catch(Exception e){local=new JSONObject(committed);throw e;}
        refreshWidgets();
    }
    private void refreshWidgets(){
        final String data=committed;
        io.execute(()->{
            try{
                JSONObject copy=new JSONObject(data);
                Widgets.save(this,Events.widget(copy,Events.project(copy,LocalDate.now()),prefs.getBoolean("hide",false)).toString());
            }catch(Exception err){
                try{Widgets.save(this,"{}");}catch(Exception ignored){}
            }
        });
    }
    private void toggle(LinearLayout parent,String name,boolean checked,Runnable task){
        CheckBox c=new CheckBox(this);c.setText(name);c.setTextColor(ink);c.setChecked(checked);
        c.setOnClickListener(v->task.run());parent.addView(c);
    }
    private void settings() throws Exception {
        LinearLayout link=card();
        link.addView(label("Mac 동기화",19,true));
        link.addView(label(paired()?"연결된 일정 · "+snapshot().optString("zone"):"Mac 없이도 일정을 만들 수 있습니다. 처음 연결하면 로컬 변경도 함께 보냅니다.",14,false));
        link.addView(label(busy?"동기화 중…":message,14,false));
        link.addView(button((prefs.contains("mac")?"✓ ":"① ")+"WinterPlanner-Mac.json",()->pick("mac",null)));
        link.addView(button((prefs.contains("phone")?"✓ ":"② ")+"WinterPlanner-Android.json",()->pick("phone",null)));
        link.addView(primary("지금 동기화",()->sync(true)));
        toggle(link,"앱이 열려 있을 때 자동 동기화",local.optBoolean("automatic"),()->{
            try{local.put("automatic",!local.optBoolean("automatic"));persist();}catch(Exception e){problem(e);}
        });
        if(prefs.contains("mac")||prefs.contains("phone"))link.addView(button("파일 연결 해제",()->{
            if(busy){toast("동기화 완료 후 다시 시도하세요.");return;}
            try{release("mac");release("phone");local.put("automatic",false);message="기기 데이터는 유지됩니다.";persist();}catch(Exception e){problem(e);}
        }));
        JSONArray rejected=local.optJSONArray("rejected");
        if(rejected!=null&&rejected.length()>0){
            link.addView(label("Mac에서 받지 못한 변경 "+rejected.length()+"건",16,true));
            for(int i=Math.max(0,rejected.length()-5);i<rejected.length();i++)
                link.addView(label(rejected.getJSONObject(i).optString("reason"),13,false));
        }
        LinearLayout file=card();file.addView(label("파일 교환 · 복구",18,true));
        file.addView(button("Mac 일정 또는 이전 세션 가져오기",()->pick("import",null)));
        file.addView(button("Android 변경 파일 저장",()->backup(false)));
        file.addView(button("세션 백업",()->backup(true)));
        LinearLayout widget=card();widget.addView(label("홈 화면 위젯",18,true));
        LinearLayout buttons=row();widget.addView(buttons);
        weight(buttons,button("오늘 추가",()->pin("agenda")));weight(buttons,button("월간 추가",()->pin("month")));
        toggle(widget,"위젯에서 일정 제목 숨기기",prefs.getBoolean("hide",false),()->{
            prefs.edit().putBoolean("hide",!prefs.getBoolean("hide",false)).apply();refreshWidgets();
        });
        LinearLayout colors=card();colors.addView(label("강조 색상",18,true));LinearLayout swatch=row();colors.addView(swatch);
        for(int color:new int[]{0xff196b54,0xff235ab3,0xff7544a4,0xffaf4141,0xff7a5724}){
            TextView t=primary(color==green?"✓":"",()->{green=color;prefs.edit().putInt("accent",color).apply();render();});
            t.setBackground(rounded(color,22));t.setContentDescription("강조 색상 "+Integer.toHexString(color));weight(swatch,t);
        }
        LinearLayout updates=card();updates.addView(label("Android "+getPackageManager().getPackageInfo(getPackageName(),0).versionName,18,true));
        toggle(updates,"하루 한 번 확인 및 다운로드",prefs.getBoolean("checkDaily",true),()->prefs.edit().putBoolean("checkDaily",!prefs.getBoolean("checkDaily",true)).apply());
        updates.addView(button(checking?"확인 중…":"업데이트 확인",()->update(false,false)));
        if(prefs.contains("available"))updates.addView(primary(prefs.getString("available","")+" 설치",()->update(true,false)));
    }
    private void pin(String mode){
        refreshWidgets();
        try{if(Widgets.pin(this,mode))return;}catch(Exception ignored){}
        toast("홈 화면을 길게 누르고 위젯 → Winter Planner를 선택하세요.");
    }
    private void update(boolean install,boolean quiet){
        if(checking)return;
        checking=true;
        updates.execute(()->{
            try{
                String version=Update.check(this,install);
                prefs.edit().putLong("checked",System.currentTimeMillis()).putString("available",version.isEmpty()?null:version).apply();
                runOnUiThread(()->{if(!quiet&&!isDestroyed())toast(version.isEmpty()?"최신 버전입니다.":install?"권한 허용 후 설치를 다시 눌러 주세요.":"다운로드 완료");});
            }catch(Exception e){if(!quiet)runOnUiThread(()->toast("업데이트를 확인하지 못했습니다."));}
            finally{runOnUiThread(()->{checking=false;if(tab==4)render();});}
        });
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
    }
    private void backup(boolean session){
        try{
            JSONObject doc=session?new JSONObject(committed).put("kind","mobile-session").put("format",1):
                Sync.merge(local,snapshot(),new JSONObject().put("format",1).put("kind","empty"));
            String text=doc.toString();
            if(text.getBytes(UTF_8).length>LIMIT)throw new IOException("12 MB를 초과합니다.");
            pick("save",new String[]{session?"WinterPlanner-Session.json":"WinterPlanner-Android.json",text});
        }catch(Exception e){toast(paired()?e.getMessage():"먼저 Mac 파일을 연결하거나 세션 백업을 이용하세요.");}
    }
    private void pick(String method,String[] file){
        if(busy||picking!=0){toast("진행 중인 파일 작업을 마친 뒤 다시 시도하세요.");return;}
        Intent i=new Intent(file==null?Intent.ACTION_OPEN_DOCUMENT:Intent.ACTION_CREATE_DOCUMENT);
        i.addCategory(Intent.CATEGORY_OPENABLE).setType(file==null?"*/*":"application/json");
        if(file!=null){i.putExtra(Intent.EXTRA_TITLE,file[0]);export=file[1];}
        else i.addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION|("phone".equals(method)?BOTH:READ));
        action=method;picking=1;
        try{startActivityForResult(i,1);}catch(Exception e){picking=0;export=null;problem(e);}
    }
    @Override protected void onActivityResult(int code,int result,Intent intent){
        super.onActivityResult(code,result,intent);
        if(code!=1||picking==0)return;
        picking=0;
        final String operation=action, text=export;export=null;
        Uri uri=result==RESULT_OK&&intent!=null?intent.getData():null;
        if(uri==null||!"content".equals(uri.getScheme()))return;
        busy=true;
        io.execute(()->{
            try{
                if("save".equals(operation)){
                    if(uri.toString().equals(prefs.getString("mac",null))||uri.toString().equals(prefs.getString("phone",null)))
                        throw new IOException("연결 중인 파일을 덮어쓸 수 없습니다.");
                    write(uri,text);
                    done(null,"저장했습니다.",false,true);
                }else{
                    boolean phone="phone".equals(operation);
                    JSONObject data=new JSONObject(new String(phone?readQueue(uri):read(uri),UTF_8));
                    if("import".equals(operation)){done(data,"파일을 불러왔습니다.",false,true);return;}
                    String kind=data.optString("kind");
                    if(data.optInt("format")!=1||!(phone?kind.equals("phone-edits")||(kind.equals("empty")&&data.length()==2):kind.equals("mobile-snapshot")))
                        throw new IOException(phone?"WinterPlanner-Android.json을 선택하세요.":"Mac에서 동기화한 WinterPlanner-Mac.json을 선택하세요.");
                    if(uri.toString().equals(prefs.getString(phone?"mac":"phone",null)))throw new IOException("서로 다른 파일을 선택하세요.");
                    getContentResolver().takePersistableUriPermission(uri,phone?BOTH:READ);
                    if(!uri.toString().equals(prefs.getString(operation,null)))release(operation);
                    prefs.edit().putString(operation,uri.toString()).commit();
                    done(null,"파일을 연결했습니다. 두 파일을 선택한 뒤 동기화하세요.",false,true);
                }
            }catch(Exception e){done(null,"파일 작업 실패 · "+e.getMessage(),false,true);}
        });
    }
    private void done(JSONObject doc,String notice,boolean synced,boolean manual){
        runOnUiThread(()->{
            if(isDestroyed())return;
            busy=false;message=notice;
            if(doc!=null)try{
                local=Sync.restore(local,doc);
                if(synced)local.put("lastCheck",System.currentTimeMillis());
                save();
                int n=local.optJSONArray("rejected").length();
                if(n>0)message+=" · 거절된 변경 "+n+"건";
            }catch(Exception e){message="기존 데이터 유지 · "+e.getMessage();}
            if(manual)toast(message);
            if(tab==4||doc!=null)render();
            if(again){again=false;if(automatic())sync(false);}
        });
    }
    private void sync(boolean manual){
        if(blocked||picking!=0)return;
        if(busy){again=true;return;}
        if(!prefs.contains("mac")||!prefs.contains("phone")){if(manual)toast("두 파일을 먼저 선택하세요.");return;}
        busy=true;

        String saved=committed;
        if(manual)render();
        io.execute(()->{
            try{
                JSONObject base=new JSONObject(saved);
                JSONObject snap=new JSONObject(new String(read(link("mac")),UTF_8));
                Sync.receive(base,snap);
                Uri target=link("phone");
                byte[] prior=readQueue(target);
                JSONObject queue=new JSONObject(new String(prior,UTF_8));
                JSONObject merged=Sync.merge(base,snap,queue);
                // Persist the validated pairing before publishing any mutable offline IDs.
                if(base.isNull("snapshot")){
                    runOnUiThread(()->{
                        if(isDestroyed())return;
                        busy=false;
                        try{
                            Sync.merge(local,snap,queue);
                            local=Sync.receive(local,snap);
                            save();
                            render();
                            sync(manual);
                        }catch(Exception e){problem(e);}
                    });
                    return;
                }
                if(!merged.toString().equals(queue.toString())&&(!"empty".equals(queue.optString("kind"))||merged.getJSONArray("operations").length()>0)){
                    String text=merged.toString();
                    byte[] next=text.getBytes(UTF_8);
                    if(!Arrays.equals(prior,read(target)))throw new IOException("파일이 바뀌었습니다. 다시 동기화하세요.");
                    remember(target,prior,next);
                    write(target,text);
                    if(!Arrays.equals(next,readQueue(target)))throw new IOException("쓰기 확인 실패");
                }
                done(snap,"확인 완료 · "+LocalTime.now().withNano(0),true,manual);
            }catch(Exception e){done(null,"동기화 보류 · "+e.getMessage(),false,manual);}
        });
    }
    void device(){
        requestedDay=day;
        if(checkSelfPermission(android.Manifest.permission.READ_CALENDAR)!=0)
            requestPermissions(new String[]{android.Manifest.permission.READ_CALENDAR},2);
        else loadDevice();
    }
    @Override public void onRequestPermissionsResult(int code,String[] names,int[] grants){
        super.onRequestPermissionsResult(code,names,grants);
        if(code==2&&requestedDay!=null){
            if(grants.length>0&&grants[0]==0)loadDevice();else toast("기기 캘린더 읽기 권한이 필요합니다.");
        }
    }
    private void loadDevice(){
        final String d=requestedDay.toString();
        io.execute(()->{
            try{
                JSONArray rows=new JSONArray(DeviceCalendar.read(this,d));
                runOnUiThread(()->{if(!isDestroyed()&&active)calendar.external(rows);});
            }catch(Exception e){runOnUiThread(()->toast("캘린더 권한과 선택한 달을 확인하세요."));}
        });
    }
}
