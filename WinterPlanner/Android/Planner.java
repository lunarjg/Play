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
    LocalDate statsDay;
    int tab,mode,alertLead;
    String alertId;
    private boolean restoreAlarms=true;
    private boolean active,busy,again,blocked,checking;
    private String action,export,committed;
    private String message="";
    private int picking;
    private LocalDate requestedDay;
    int green=0xff7ad2b1,ink=0xffefeff0,muted=0xffb1b1b6,pale,paper=0xff2c2c2e;
    private int canvas=0xff212122;
    boolean dark;
    private int previous,settingsPage;
    Appearance appearance;
    boolean motion(){return prefs.getBoolean("motion",true)&&android.animation.ValueAnimator.areAnimatorsEnabled();}
    void periodSettings(){go(4);settingsPage=4;render();}
    int blend(int a,int b,float ratio){
        return Color.rgb((int)(Color.red(a)*(1-ratio)+Color.red(b)*ratio),
            (int)(Color.green(a)*(1-ratio)+Color.green(b)*ratio),(int)(Color.blue(a)*(1-ratio)+Color.blue(b)*ratio));
    }
    void palette(){
        green=Appearance.display(Appearance.selected(prefs),dark);
        pale=blend(paper,green,dark?.18f:.12f);
    }
    LinearLayout body,nav,header;
    ScrollView scroll;
    Glass.Layer backdrop;
    CalendarScreen calendar;
    private final Runnable periodic=new Runnable(){
        public void run(){
            if(!active)return;
            if(automatic())sync(false);
            handler.postDelayed(this,60000);
        }
    };

    @Override public void onCreate(Bundle state){
        dark=getSharedPreferences("links",MODE_PRIVATE).getBoolean("dark",true);
        if(!dark){
            setTheme(android.R.style.Theme_Material_Light_NoActionBar);
            canvas=Color.WHITE;paper=0xfff5f5f7;ink=0xff202124;muted=0xff626269;
        }
        super.onCreate(state);
        if(!dark)getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR|View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
        getWindow().setStatusBarColor(canvas);getWindow().setNavigationBarColor(canvas);
        prefs=getSharedPreferences("links",MODE_PRIVATE);
        store=new AtomicFile(new File(getNoBackupFilesDir(),"native-planner.json"));
        if(store.getBaseFile().exists()||new File(store.getBaseFile()+".bak").exists()){
            try {local=new JSONObject(new String(store.readFully(),UTF_8));}
            catch(Exception e){blocked=true;message="저장 파일을 읽지 못해 쓰기를 중단했습니다. 기존 앱을 삭제하지 마세요.";tab=4;settingsPage=2;}
        }
        committed=local.toString();
        mode=prefs.getInt("view",0);
        palette();
        if(state!=null&&!blocked){
            day=LocalDate.parse(state.getString("day"));tab=state.getInt("page");alertId=state.getString("alertId");alertLead=state.getInt("alertLead");previous=state.getInt("previous");settingsPage=state.getInt("settingsPage");
        }
        appearance=new Appearance(this);calendar=new CalendarScreen(this);
        FrameLayout root=new FrameLayout(this){
            @Override protected void onMeasure(int width,int height){
                measureChild(backdrop,width,height);
                if(scroll.getPaddingTop()!=backdrop.getMeasuredHeight())
                    scroll.setPadding(0,backdrop.getMeasuredHeight(),0,0);
                super.onMeasure(width,height);
            }
        };
        backdrop=new Glass.Layer(this);
        root.setBackgroundColor(canvas);
        root.setOnApplyWindowInsetsListener((v,i)->{
            v.setPadding(i.getSystemWindowInsetLeft(),i.getSystemWindowInsetTop(),
                         i.getSystemWindowInsetRight(),i.getSystemWindowInsetBottom());return i;
        });
        nav=new Glass.Tabs(this);nav.setPadding(dp(4),0,dp(4),0);nav.setBackground(glass());
        HorizontalScrollView strip=new HorizontalScrollView(this);strip.setFillViewport(true);
        strip.setHorizontalScrollBarEnabled(false);strip.addView(nav);
        LinearLayout.LayoutParams bar=new LinearLayout.LayoutParams(-1,-2);bar.setMargins(dp(8),dp(8),dp(8),0);
        backdrop.addView(strip,bar);
        header=row();header.setPadding(dp(12),dp(8),dp(12),dp(5));backdrop.addView(header);
        scroll=new ScrollView(this);scroll.setFillViewport(true);
        body=column();body.setPadding(dp(12),0,dp(12),dp(28));scroll.addView(body);
        scroll.setClipToPadding(false);scroll.setVerticalScrollBarEnabled(false);
        scroll.setOnScrollChangeListener((v,x,y,ox,oy)->backdrop.refresh());
        root.addView(scroll,new FrameLayout.LayoutParams(-1,-1));
        root.addView(backdrop,new FrameLayout.LayoutParams(-1,-2));
        backdrop.setClickable(true);

        setContentView(root);
        render();route(getIntent());
        if(!blocked&&getSharedPreferences("widget",MODE_PRIVATE).contains("agenda"))refreshWidgets();
        if(prefs.getBoolean("checkDaily",true)&&System.currentTimeMillis()-prefs.getLong("checked",0)>86400000L)
            update(false,true);
    }
    @Override protected void onNewIntent(Intent i){super.onNewIntent(i);setIntent(i);route(i);}
    private void route(Intent i){
        String a=i.getAction();
        if(a==null||!a.startsWith(Widgets.OPEN))return;
        String s=a.substring(Widgets.OPEN.length());
        try{
            String[] parts=s.split("/",-1);
            LocalDate date=s.equals("add")||s.equals("today")?LocalDate.now():LocalDate.parse(parts[0]);
            if(date.getYear()<1900||date.getYear()>2200)return;
            day=date;go(0);
            if(s.equals("add"))calendar.editor(null,day,null);
            if(parts.length==3&&!prefs.getBoolean("hide",false))calendar.openRow(date,parts[1],parts[2]);
        }catch(Exception e){toast("날짜를 확인하세요.");}
        i.setAction(Intent.ACTION_MAIN);
    }
    @Override protected void onResume(){
        super.onResume();active=true;handler.removeCallbacks(periodic);handler.postDelayed(periodic,900);
    }
    @Override protected void onPause(){active=false;handler.removeCallbacks(periodic);super.onPause();}
    @Override protected void onDestroy(){handler.removeCallbacksAndMessages(null);io.shutdown();updates.shutdown();super.onDestroy();}
    @Override protected void onSaveInstanceState(Bundle out){
        super.onSaveInstanceState(out);out.putString("alertId",alertId);out.putInt("alertLead",alertLead);out.putString("day",day.toString());out.putInt("page",tab);out.putInt("previous",previous);out.putInt("settingsPage",settingsPage);
    }
    @Override public void onBackPressed(){if(tab!=0)go(tab==4?previous:0);else super.onBackPressed();}
    Glass glass(){return new Glass(this,Glass.BAR);}
    void segmented(LinearLayout group){
        group.setBackground(new Glass(this,Glass.SEGMENT));
        group.setPadding(dp(2),dp(1),dp(2),dp(1));
    }
    TextView segment(String text,boolean active,Runnable action){
        TextView t=button(text,action);
        t.setTextColor(active?green:muted);t.setSelected(active);
        t.setBackground(active?glass():null);t.setMinHeight(dp(42));return t;
    }
    int dp(int n){return Math.round(n*getResources().getDisplayMetrics().density);}
    LinearLayout column(){
        LinearLayout l=new LinearLayout(this);l.setOrientation(LinearLayout.VERTICAL);return l;
    }
    LinearLayout row(){LinearLayout l=new LinearLayout(this);l.setGravity(Gravity.CENTER_VERTICAL);return l;}
    GradientDrawable rounded(int c,int r){GradientDrawable g=new GradientDrawable();g.setColor(c);g.setCornerRadius(dp(r));return g;}
    LinearLayout card(){
        LinearLayout c=column();
        android.graphics.drawable.GradientDrawable gap=rounded(Color.TRANSPARENT,0);gap.setSize(1,dp(5));
        c.setDividerDrawable(gap);c.setShowDividers(LinearLayout.SHOW_DIVIDER_MIDDLE);
        c.setPadding(dp(14),dp(12),dp(14),dp(12));c.setBackground(rounded(paper,19));
        LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,-2);lp.topMargin=dp(10);body.addView(c,lp);return c;
    }
    TextView label(String text,int size,boolean bold){
        TextView t=new TextView(this);t.setText(text);t.setTextSize(size);t.setTextColor(ink);
        t.setPadding(dp(3),dp(4),dp(3),dp(4));if(bold)t.setTypeface(Typeface.DEFAULT_BOLD);return t;
    }
    TextView button(String text,Runnable task){
        TextView t=label(text,14,true);t.setGravity(Gravity.CENTER);t.setTextColor(green);
        t.setBackground(rounded(blend(paper,ink,.065f),12));t.setMinHeight(dp(48));t.setMinWidth(dp(48));t.setPadding(dp(8),dp(6),dp(8),dp(6));
        t.setFocusable(true);t.setOnClickListener(v->task.run());return t;
    }
    TextView primary(String text,Runnable task){
        TextView t=button(text,task);t.setTextColor(dark?0xff101714:Color.WHITE);t.setBackground(new Glass(this,Glass.PRIMARY));return t;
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
    private static final int[] pages={0,5,6,2,7,1,3};
    private int order(int page){for(int i=0;i<pages.length;i++)if(page==pages[i])return i;return pages.length;}
    void go(int n){
        if(n==4&&tab!=4){previous=tab;settingsPage=blocked?2:0;}
        int old=tab;tab=n;render();scroll.scrollTo(0,0);
        if(old!=n)slide(order(n)>order(old)?1:-1);
    }
    void slide(int direction){
        if(!motion())return;
        body.animate().cancel();body.setTranslationX(direction*dp(14));
        body.animate().translationX(0).setDuration(210).setInterpolator(new android.view.animation.DecelerateInterpolator()).start();
    }
    void icon(TextView t,int resource,boolean top){
        android.graphics.drawable.Drawable d=getDrawable(resource).mutate();d.setTint(t.getCurrentTextColor());
        t.setCompoundDrawablesWithIntrinsicBounds(top?null:d,top?d:null,null,null);t.setCompoundDrawablePadding(dp(3));
    }
    private void tool(LinearLayout bar,int image,String title,Runnable action){
        TextView t=button("",action);t.setBackgroundColor(Color.TRANSPARENT);t.setTextColor(ink);
        t.setContentDescription(title);t.setTooltipText(title);t.setPadding(dp(13),0,dp(13),0);
        icon(t,image,false);bar.addView(t,dp(48),dp(48));
    }
    private void toolbar(){
        String[] names={"달력","오늘","계획","목표","프로젝트","Focus","통계"};

        int[] icons={R.drawable.ic_calendar,R.drawable.ic_sun,R.drawable.ic_plans,R.drawable.ic_goals,
            R.drawable.ic_books,R.drawable.ic_focus,R.drawable.ic_stats};
        boolean narrow=getResources().getConfiguration().screenWidthDp<680;
        String title="설정";
        for(int i=0;i<pages.length;i++){
            int n=pages[i];
            LinearLayout target=row();target.setGravity(Gravity.CENTER);
            target.setMinimumHeight(dp(48));target.setMinimumWidth(dp(narrow?44:86));
            target.setFocusable(true);target.setContentDescription(names[i]);target.setTooltipText(names[i]);
            target.setOnClickListener(v->go(n));
            if(n==tab){title=names[i];target.setSelected(true);
                target.post(()->target.requestRectangleOnScreen(new Rect(0,0,target.getWidth(),target.getHeight())));}
            ImageView glyph=new ImageView(this);glyph.setImageResource(icons[i]);glyph.setColorFilter(n==tab?green:ink);
            target.addView(glyph,dp(21),dp(21));
            TextView caption=label(names[i],narrow?11:14,true);caption.setTextColor(n==tab?green:ink);
            caption.setPadding(dp(narrow?1:5),dp(2),dp(1),0);caption.setGravity(Gravity.CENTER);
            caption.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            if(!narrow)target.addView(caption);
            nav.addView(target,new LinearLayout.LayoutParams(-2,-2,1));
        }
        TextView heading=label(title,25,true);heading.setSingleLine();heading.setAutoSizeTextTypeUniformWithConfiguration(12,25,1,android.util.TypedValue.COMPLEX_UNIT_SP);
        if(tab==5){
            // The Today title and date share a baseline in the content, as on Mac.
            header.setGravity(Gravity.END|Gravity.CENTER_VERTICAL);header.setContentDescription("오늘");
        }else{
            header.setContentDescription(null);header.setGravity(Gravity.CENTER_VERTICAL);weight(header,heading);
        }
        if(tab==4){header.addView(button("완료",()->go(previous)));return;}
        TextView add=primary("＋ 새 일정",()->calendar.editor(null,tab==5?LocalDate.now():day,null));
        add.setPadding(dp(13),0,dp(13),0);header.addView(add);
        LinearLayout actions=row();actions.setBackground(glass());actions.setElevation(dp(3));
        LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-2,-2);lp.leftMargin=dp(7);header.addView(actions,lp);
        tool(actions,R.drawable.ic_bolt,"빠른 입력과 템플릿",calendar::quick);
        tool(actions,R.drawable.ic_search,"일정 검색",calendar::search);
        tool(actions,R.drawable.ic_gear,"설정",()->go(4));
        if(prefs.contains("available"))((TextView)actions.getChildAt(2)).getCompoundDrawables()[0].setTint(green);
    }
    void render(){
        if(isDestroyed())return;
        backdrop.refresh();body.removeAllViews();nav.removeAllViews();header.removeAllViews();toolbar();
        try{
            projection=Events.project(local,tab==5?LocalDate.now():day);calendar.index();
            if(!blocked){Alerts.reconcile(this,restoreAlarms);restoreAlarms=false;}
            if(tab==4)settings();
            else if(tab==0)calendar.render();
            else if(tab==5)calendar.today();
            else if(tab==6)calendar.plans();
            else Study.render(this,tab);
            if(tab!=4)appearance.footer();
        }catch(Exception e){body.addView(label("화면을 여는 중 오류가 발생했습니다. "+e.getMessage(),14,false));}
    }
    void enqueue(JSONObject op) throws Exception {
        JSONArray ops=local.getJSONArray("ops");
        if(ops.length()>=1000)throw new IOException("먼저 Mac에서 동기화하세요.");
        if(!op.has("id"))op.put("id",UUID.randomUUID().toString().toUpperCase(Locale.ROOT));
        ops.put(op);persist();
    }
    void persist() throws Exception {save();render();if(automatic())sync(false);}
    void saveReview()throws Exception{save();render();}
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
    CheckBox checkbox(){
        CheckBox c=new CheckBox(this);
        c.setButtonTintList(new android.content.res.ColorStateList(
            new int[][]{{android.R.attr.state_checked},{}},new int[]{green,muted}));
        return c;
    }
    SeekBar slider(){
        SeekBar bar=new SeekBar(this);
        android.content.res.ColorStateList tint=android.content.res.ColorStateList.valueOf(green);
        bar.setThumbTintList(tint);bar.setProgressTintList(tint);
        return bar;
    }
    void toggle(LinearLayout parent,String name,boolean checked,Runnable task){
        CheckBox c=checkbox();c.setText(name);c.setTextColor(ink);c.setChecked(checked);
        c.setOnClickListener(v->task.run());parent.addView(c);
    }
    private static java.util.List<String> valuesToList(JSONArray values){
        String[] names={"목표","메모","현재 진도","주간 목표","미해결 문제","아이디어","연구 상태","논문·투고 상태"};
        java.util.List<String> lines=new java.util.ArrayList<>();
        for(int i=0;i<Math.min(names.length,values.length());i++)lines.add(names[i]+" · "+values.optString(i));
        return lines;
    }
    private void settings() throws Exception {
        if(blocked)body.addView(label(message,15,true));
        LinearLayout sections=row();segmented(sections);body.addView(sections);
        String[] names={"일반","기간","데이터","연동","업데이트"};
        int[] sectionsOrder={0,4,1,2,3};
        for(int i=0;i<names.length;i++){
            int n=sectionsOrder[i];
            TextView label=segment(names[i],n==settingsPage,()->{settingsPage=n;render();scroll.scrollTo(0,0);});
            label.setTextSize(12);label.setPadding(0,dp(4),0,dp(4));
            weight(sections,label);
        }
        int needsReview=ChangeReview.unread(local);
        if(settingsPage!=2&&needsReview>0)
            body.addView(button("동기화 확인 필요 · "+needsReview+"건",()->{settingsPage=2;render();scroll.scrollTo(0,0);}));
        if(settingsPage==4){appearance.period();}
        else if(settingsPage==2){
        LinearLayout link=card();
        link.addView(label("Mac 동기화 · "+local.getJSONArray("ops").length()+"건 대기",19,true));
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
        JSONObject drafts=local.optJSONObject("noteDrafts");
        if(drafts!=null&&drafts.length()>0){
            link.addView(button("미반영 공유 노트 보기 · "+drafts.length(),()->{
                ScrollView scroll=new ScrollView(this);LinearLayout list=column();scroll.addView(list);
                for(java.util.Iterator<String> keys=drafts.keys();keys.hasNext();){
                    JSONArray values=drafts.optJSONArray(keys.next());
                    if(values==null)continue;
                    TextView text=label(android.text.TextUtils.join("\n",valuesToList(values)),14,false);
                    text.setTextIsSelectable(true);list.addView(text);
                    list.addView(label("────────────",12,false));
                }
                new AlertDialog.Builder(this).setTitle("기기에 보관한 변경 · 길게 눌러 복사").setView(scroll).setPositiveButton("닫기",null).show();
            }));
        }
        ChangeReview review=new ChangeReview(this);
        int pending=local.getJSONArray("ops").length(),unread=needsReview;
        int reviewed=local.getJSONArray("rejected").length()-unread;
        if(pending>0)link.addView(button("대기 내역 · "+pending,()->review.list(true,false)));
        if(unread>0)link.addView(primary("확인할 변경 · "+unread,()->review.list(false,false)));
        if(reviewed>0)link.addView(button("확인한 변경 · "+reviewed,()->review.list(false,true)));
        }else if(settingsPage==1){
        LinearLayout file=card();file.addView(label("파일 교환 · 복구",18,true));
        file.addView(button("ICS 일정 가져오기",()->pick("ics",null)));
        file.addView(button("Mac 일정 또는 이전 세션 가져오기",()->pick("import",null)));
        file.addView(button("Android 변경 파일 저장",()->backup(false)));
        file.addView(button("세션 백업",()->backup(true)));
        }else if(settingsPage==0){
        appearance.settings();
        LinearLayout widget=card();widget.addView(label("홈 화면 위젯",18,true));
        LinearLayout buttons=row();widget.addView(buttons);
        weight(buttons,button("오늘 추가",()->pin("agenda")));weight(buttons,button("월간 추가",()->pin("month")));
        toggle(widget,"위젯과 알림에서 일정 제목 숨기기",prefs.getBoolean("hide",false),()->{
            prefs.edit().putBoolean("hide",!prefs.getBoolean("hide",false)).apply();refreshWidgets();
        });
        }else{
        LinearLayout updates=card();updates.addView(label("Android "+getPackageManager().getPackageInfo(getPackageName(),0).versionName,18,true));
        toggle(updates,"하루 한 번 확인 및 다운로드",prefs.getBoolean("checkDaily",true),()->prefs.edit().putBoolean("checkDaily",!prefs.getBoolean("checkDaily",true)).apply());
        updates.addView(button(checking?"확인 중…":"업데이트 확인",()->update(false,false)));
        if(prefs.contains("available"))updates.addView(primary(prefs.getString("available","")+" 설치",()->update(true,false)));
        }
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
                if("ics".equals(operation)){
                    ICalendar parsed=new ICalendar(read(uri),java.time.ZoneId.systemDefault());
                    runOnUiThread(()->{
                        busy=false;
                        if(isDestroyed()||isFinishing())return;
                        if(parsed.rows.length()==0){toast("반복·취소·지원하지 않는 일정 "+parsed.skipped+"건을 제외했습니다.");return;}
                        calendar.external(parsed.rows,parsed.skipped);
                    });
                    return;
                }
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
                if(local.has("noteDrafts"))message+=" · 연동에서 미반영 공유 노트를 확인하세요.";
            }catch(Exception e){message="기존 데이터 유지 · "+e.getMessage();}
            if(manual){
                int n=ChangeReview.unread(local);
                toast(message+(n>0?" · 확인할 변경 "+n+"건":""));
            }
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
        Alerts.permission(this,code);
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
