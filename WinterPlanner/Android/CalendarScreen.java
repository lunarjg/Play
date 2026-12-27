package io.github.lunarjg.winterplanner;

import android.app.*;
import android.content.*;
import android.graphics.*;
import android.view.*;
import android.widget.*;
import java.time.*;
import java.time.format.DateTimeFormatter;
import java.time.temporal.ChronoUnit;
import java.util.*;
import org.json.*;

final class CalendarScreen {
    private final Planner p;
    private final Map<String,JSONObject> items=new LinkedHashMap<>();
    private final Map<LocalDate,List<JSONObject>> days=new HashMap<>();
    static final String[] CATEGORIES={"Personal","Coursework","Study Group","Self Study","Research","Academic Event","Deadline","Travel","Rest"};
    static final String[] NAMES={"개인","수업","스터디","자율 학습","연구","학술 행사","마감","여행","휴식"};
    private static final String[] REPEATS={"None","Daily","Weekly","Monthly","Yearly"};
    private static final String[] INTERVALS={"반복 안 함","매일","매주","매월","매년"};
    private static final DateTimeFormatter TIME=DateTimeFormatter.ofPattern("HH:mm");
    private ZoneId display=ZoneId.systemDefault();
    CalendarScreen(Planner planner){p=planner;}
    private interface Action {void run() throws Exception;}
    private void safely(Action a){try{a.run();}catch(Exception e){p.problem(e);}}
    private static String val(JSONObject o,String key){return o.isNull(key)?"":o.optString(key);}
    private static int pos(String[] values,String text){return Math.max(0,Arrays.asList(values).indexOf(text));}
    String category(JSONObject item){return NAMES[pos(CATEGORIES,item.optString("category"))];}
    private static ZonedDateTime instant(JSONObject o,String key,ZoneId zone){
        return Instant.ofEpochMilli(Math.round(o.optDouble(key,0)*1000)).atZone(zone);
    }
    private String time(JSONObject a,LocalDate d){
        if(a.isNull("time"))return "종일";
        return d.toString().equals(a.optString("first"))?instant(a,"time",display).format(TIME):"계속";
    }
    private void choose(LocalDate d){
        if(d.getYear()<1900||d.getYear()>2200){p.toast("1900~2200년 사이의 날짜를 선택하세요.");return;}
        int direction=d.compareTo(p.day);p.day=d;p.render();if(direction!=0)p.slide(Integer.signum(direction));
    }
    void date(LocalDate d,java.util.function.Consumer<LocalDate> changed){
        new DatePickerDialog(p,(v,y,m,n)->changed.accept(LocalDate.of(y,m+1,n)),d.getYear(),d.getMonthValue()-1,d.getDayOfMonth()).show();
    }
    void index()throws Exception{
        items.clear();days.clear();
        try{display=ZoneId.of(p.snapshot().getString("zone"));}catch(Exception e){display=ZoneId.systemDefault();}
        JSONArray list=p.projection.getJSONArray("items"),agenda=p.projection.getJSONArray("agenda");
        for(int i=0;i<list.length();i++){
            JSONObject item=list.getJSONObject(i);items.put(item.getString("id"),item);
        }
        LocalDate start=(p.tab==5?LocalDate.now():p.day).withDayOfMonth(1).minusDays(7),end=start.plusDays(p.tab==5?70:49);
        for(int i=0;i<agenda.length();i++){
            JSONObject a=agenda.getJSONObject(i);
            if(!items.containsKey(a.optString("item")))continue;
            LocalDate first=LocalDate.parse(a.getString("first")),last=LocalDate.parse(a.getString("last"));
            if(last.isBefore(start)||first.isAfter(end))continue;
            for(LocalDate d=first.isBefore(start)?start:first;!d.isAfter(end)&&!d.isAfter(last);d=d.plusDays(1))
                days.computeIfAbsent(d,k->new ArrayList<>()).add(a);
        }
    }
    private List<JSONObject> events(LocalDate d){return days.getOrDefault(d,Collections.emptyList());}
    void shift(int delta){
        choose(p.mode==0?p.day.plusMonths(delta):p.day.plusWeeks(delta));
    }
    // Intercept only deliberate horizontal swipes. Leave vertical scrolling and long-press drag to children.
    private LinearLayout page(){
        LinearLayout box=new LinearLayout(p){
            float x,y;long down;
            boolean vertical;
            @Override public boolean onInterceptTouchEvent(MotionEvent e){
                if(e.getActionMasked()==MotionEvent.ACTION_DOWN){
                    x=e.getX();y=e.getY();down=e.getEventTime();vertical=false;
                }
                if(e.getActionMasked()!=MotionEvent.ACTION_MOVE||e.getPointerCount()!=1)return false;
                float dx=Math.abs(e.getX()-x),dy=Math.abs(e.getY()-y);
                if(dy>p.dp(12)&&dy>dx)vertical=true;
                return !vertical&&e.getEventTime()-down<ViewConfiguration.getLongPressTimeout()&&dx>p.dp(28)&&dx>dy*2;
            }
            @Override public boolean onTouchEvent(MotionEvent e){
                if(e.getActionMasked()==MotionEvent.ACTION_UP){
                    float dx=e.getX()-x;
                    if(!vertical&&Math.abs(dx)>p.dp(56)&&Math.abs(dx)>2*Math.abs(e.getY()-y)&&e.getEventTime()-down<800)
                        post(()->shift(dx<0?1:-1));
                }
                return true;
            }
        };
        box.setOrientation(LinearLayout.VERTICAL);p.body.addView(box);return box;
    }
    void render()throws Exception{

        LinearLayout controls=p.row();p.segmented(controls);p.body.addView(controls);
        String[] names={"월간","주간","시간표"};
        for(int i=0;i<3;i++){
            final int n=i;
            Runnable change=()->{int delta=n-p.mode;p.mode=n;p.prefs.edit().putInt("view",n).apply();p.render();p.slide(Integer.signum(delta));};
            p.weight(controls,p.segment(names[n],n==p.mode,change));
        }
        LinearLayout box=page(),header=p.row();box.setPadding(p.dp(3),p.dp(6),p.dp(3),p.dp(6));box.addView(header);
        p.weight(header,p.label(p.day.format(DateTimeFormatter.ofPattern("yyyy년 M월",Locale.KOREAN)),20,true));
        LinearLayout jump=p.row();jump.setBackground(p.glass());header.addView(jump);
        TextView prev=p.button("‹",()->shift(-1));
        prev.setTextSize(24);prev.setContentDescription("이전");prev.setBackgroundColor(Color.TRANSPARENT);jump.addView(prev);
        TextView now=p.button("오늘",()->choose(LocalDate.now()));now.setBackgroundColor(Color.TRANSPARENT);now.setTextColor(p.ink);jump.addView(now);
        TextView next=p.button("›",()->shift(1));
        next.setTextSize(24);next.setContentDescription("다음");next.setBackgroundColor(Color.TRANSPARENT);jump.addView(next);
        box.setBackgroundColor(Color.TRANSPARENT);
        LinearLayout labels=p.row();labels.setPadding(0,p.dp(10),0,p.dp(4));box.addView(labels);
        boolean monday=p.prefs.getBoolean("monday",false);
        for(char c:(monday?"월화수목금토일":"일월화수목금토").toCharArray()){
            TextView t=p.label(String.valueOf(c),12,true);t.setGravity(Gravity.CENTER);t.setTextColor(c=='일'?red():p.muted);p.weight(labels,t);
        }
        LocalDate base=p.mode==0?p.day.withDayOfMonth(1):p.day;
        int offset=(base.getDayOfWeek().getValue()-(monday?1:0))%7;
        LocalDate first=base.minusDays(offset);
        int weeks=p.mode==0?(p.day.lengthOfMonth()+offset+6)/7:1;
        int font=p.prefs.getInt("type",14),rows=p.prefs.getInt("rows",2);
        for(int w=0;w<weeks;w++){
            View divider=new View(p);divider.setBackgroundColor(p.blend(p.paper,p.muted,.12f));
            box.addView(divider,-1,p.dp(1));
            LinearLayout r=p.row();box.addView(r);
            for(int i=0;i<7;i++){
                LocalDate d=first.plusDays(w*7+i);
                int count=events(d).size();
                LinearLayout cell=p.column();cell.setGravity(Gravity.CENTER_HORIZONTAL);
                cell.setMinimumHeight(p.dp(p.mode==0?76:48));cell.setPadding(0,p.dp(3),0,0);
                TextView number=p.label(String.valueOf(d.getDayOfMonth()),font,true);
                number.setGravity(Gravity.CENTER);number.setPadding(0,0,0,0);cell.addView(number,p.dp(27),p.dp(26));
                if(d.equals(p.day))cell.setBackground(p.rounded(p.pale,10));
                if(d.equals(LocalDate.now())){
                    number.setBackground(p.rounded(p.green,14));number.setTextColor(p.dark?Color.BLACK:Color.WHITE);
                }else if(p.mode==0&&d.getMonth()!=p.day.getMonth())number.setTextColor(p.muted);
                else if(d.getDayOfWeek()==DayOfWeek.SUNDAY)number.setTextColor(red());
                cell.setContentDescription(d+" 일정 "+count+"개");
                if(p.mode==0){
                    for(int j=0;j<Math.min(count,rows);j++){
                        JSONObject a=events(d).get(j);
                        JSONObject item=items.get(a.optString("item"));
                        boolean extra=j==rows-1&&count>rows&&rows>1;
                        TextView chip=p.label(extra?"+"+(count-j):item.optString("title"),font-3,true);
                        chip.setSingleLine();chip.setEllipsize(android.text.TextUtils.TruncateAt.END);
                        chip.setPadding(p.dp(2),p.dp(1),p.dp(1),p.dp(1));
                        int tint=color(item);
                        if(!extra){
                            chip.setBackground(p.rounded(p.blend(p.paper,tint,.24f),4));
                            chip.setTextColor(p.blend(p.ink,Appearance.display(tint,p.dark),.5f));chip.setOnClickListener(v->{choose(d);actions(item,a);});drag(chip,item);
                        }
                        cell.addView(chip);
                    }
                }
                cell.setOnClickListener(v->choose(d));cell.setOnLongClickListener(v->{editor(null,d,null);return true;});
                drop(cell,d,null);r.addView(cell,new LinearLayout.LayoutParams(0,-2,1));
            }
        }
        if(p.mode==1)week(box,first);
        if(p.mode==2)table(box,first);
        LinearLayout line=p.row();p.body.addView(line);
        p.weight(line,p.button(p.day.format(DateTimeFormatter.ofPattern("M월 d일 EEEE",Locale.KOREAN)),()->date(p.day,this::choose)));
        TextView trash=p.button("휴지통",this::trash);trash.setBackground(p.glass());p.icon(trash,R.drawable.ic_trash,false);line.addView(trash,0);
        trash.setOnDragListener((v,e)->{
            if(!(e.getLocalState() instanceof JSONObject))return false;
            if(e.getAction()==DragEvent.ACTION_DRAG_ENTERED)trash.setTextColor(red());
            if(e.getAction()==DragEvent.ACTION_DRAG_EXITED||e.getAction()==DragEvent.ACTION_DRAG_ENDED)trash.setTextColor(p.green);
            if(e.getAction()==DragEvent.ACTION_DROP)confirmTrash((JSONObject)e.getLocalState());
            return true;
        });
        LinearLayout agenda=p.card();
        if(!display.equals(ZoneId.systemDefault())&&!display.getRules().equals(ZoneId.systemDefault().getRules()))
            agenda.addView(p.label("달력 시간대 · "+display,13,false));
        List<JSONObject> entries=events(p.day);
        if(entries.isEmpty())agenda.addView(p.label("예정된 일정이 없습니다.",15,false));
        int n=0;
        for(JSONObject a:entries){
            if(++n>100){agenda.addView(p.label("100건까지 표시합니다. 검색으로 더 찾아보세요.",13,false));break;}
            itemRow(agenda,items.get(a.getString("item")),time(a,p.day),a);
        }
        p.body.addView(p.button("삼성 · Google 캘린더에서 복제",p::device));
    }
    private int red(){return p.dark?0xffff8982:0xffb33736;}
    int color(JSONObject item){
        String category=item.optString("category","Personal");
        String key="category."+category;
        int fallback=Appearance.categories[pos(CATEGORIES,category)];
        if(item.has("customColor"))return item.optInt("customColor",fallback);
        if(p.prefs.contains(key)&&!item.optBoolean("explicitColor"))return p.prefs.getInt(key,fallback);
        String hex=item.optString("color");
        return hex.matches("[0-9a-fA-F]{6}")?Color.parseColor("#"+hex):fallback;
    }
    void today()throws Exception{
        LocalDate now=LocalDate.now();
        LinearLayout top=p.row();p.body.addView(top);
        top.addView(p.label("오늘",25,true));
        TextView date=p.label(now.format(DateTimeFormatter.ofPattern("M월 d일 EEEE",Locale.KOREAN)),14,false);
        date.setTextColor(p.muted);p.weight(top,date);
        top.addView(p.button("달력에서 보기",()->{p.day=now;p.go(0);}));
        upcoming(now);
        LinearLayout events=p.card();events.setBackgroundColor(Color.TRANSPARENT);events.setPadding(0,p.dp(4),0,0);
        List<JSONObject> rows=new ArrayList<>();
        for(JSONObject a:events(now))if(!items.get(a.getString("item")).optBoolean("task")&&!"Cancelled".equals(items.get(a.getString("item")).optString("status")))rows.add(a);
        events.addView(p.label("일정 · "+rows.size(),17,true));
        for(JSONObject a:rows){
            JSONObject item=items.get(a.getString("item"));
            itemRow(events,item,time(a,now),a);
            long epoch=Instant.now().getEpochSecond();
            if(!a.isNull("time")&&a.optLong("time")<=epoch&&epoch<a.optLong("finish")&&!"Completed".equals(item.optString("status"))){
                LinearLayout row=(LinearLayout)events.getChildAt(events.getChildCount()-1);
                TextView status=p.label("진행 중",12,true);status.setTextColor(p.green);row.addView(status,row.getChildCount()-1);
            }
        }
        if(rows.isEmpty()){
            events.addView(p.label("오늘 일정이 없습니다",16,false));
            events.addView(p.button("일정 추가",()->editor(null,now,null)));
        }
        Study.summary(p);
        tasks(true);
        deadlines(true);
    }
    private void upcoming(LocalDate now){
        HorizontalScrollView strip=new HorizontalScrollView(p);
        LinearLayout row=p.row();strip.addView(row);strip.setHorizontalScrollBarEnabled(false);
        List<JSONObject> upcoming=new ArrayList<>();
        for(JSONObject item:items.values()){
            if(!Alerts.eligible(item))continue;
            LocalDate d=LocalDate.parse(item.optString("startDay"));
            if(!d.isBefore(now)&&(item.optBoolean("countdown")||(!item.has("countdown")&&
                "Deadline".equals(item.optString("category"))&&!d.isAfter(now.plusDays(30)))))upcoming.add(item);
        }
        upcoming.sort(Comparator.comparing(x->x.optString("startDay")));
        for(JSONObject item:upcoming){
            LocalDate d=LocalDate.parse(item.optString("startDay"));long offset=ChronoUnit.DAYS.between(now,d);
            TextView chip=p.button((offset==0?"D-Day":"D−"+offset)+"   "+item.optString("title"),()->{p.day=d;p.go(0);});
            chip.setBackground(p.glass());chip.setMaxWidth(p.dp(230));chip.setSingleLine();
            chip.setEllipsize(android.text.TextUtils.TruncateAt.END);chip.setPadding(p.dp(14),0,p.dp(14),0);
            LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-2,p.dp(48));lp.rightMargin=p.dp(6);row.addView(chip,lp);
        }
        if(!upcoming.isEmpty())p.body.addView(strip);
    }
    private int planPage;
    boolean completedTasks;
    private void tasks(boolean today){
        LinearLayout box=p.card();LinearLayout head=p.row();box.addView(head);p.weight(head,p.label("할 일",18,true));
        head.addView(p.button("＋ 추가",()->safely(()->form(null,today?LocalDate.now():null,null,new JSONObject().put("task",true)))));
        if(!today)box.addView(p.button(completedTasks?"완료 숨기기":"완료 보기",()->{completedTasks=!completedTasks;p.render();}));
        List<JSONObject> tasks=new ArrayList<>();
        for(JSONObject item:items.values()){
            if(!item.optBoolean("task")||"Cancelled".equals(item.optString("status")))continue;
            if((today||!completedTasks)&&"Completed".equals(item.optString("status")))continue;
            if(today&&!item.isNull("startDay")&&LocalDate.parse(item.optString("startDay")).isAfter(LocalDate.now()))continue;
            tasks.add(item);
        }
        tasks.sort(Comparator.comparing(x->x.optString("startDay","9999")));
        for(JSONObject item:tasks){
            LinearLayout row=p.row();box.addView(row);
            CheckBox check=p.checkbox();boolean done="Completed".equals(item.optString("status"));check.setChecked(done);
            check.setContentDescription(item.optString("title"));check.setEnabled(editable(item));row.addView(check);
            check.setOnClickListener(v->safely(()->p.enqueue(new JSONObject().put("action",done?"reopen":"complete")
                .put("item",item.getString("id")).put("before",item.getString("status")))));
            String day=item.optString("startDay","미정");
            if(!done&&!item.isNull("startDay")&&LocalDate.parse(day).isBefore(LocalDate.now()))day="기한 지남 · "+day;
            TextView label=p.label(item.optString("title")+"  ·  "+day,14,false);label.setMinHeight(p.dp(48));label.setGravity(Gravity.CENTER_VERTICAL);
            label.setOnClickListener(v->actions(item));p.weight(row,label);
        }
        if(tasks.isEmpty())box.addView(p.label("남은 할 일이 없습니다.",14,false));
    }
    JSONObject find(String id){return items.get(id);}
    private void reminders(){
        LinearLayout box=p.card();
        List<String> ids=Alerts.ids(p);
        box.addView(p.label("휴대폰 알림 · "+ids.size(),18,true));
        for(String id:ids){
            JSONObject item=find(id);if(item==null)continue;
            LinearLayout row=p.row();box.addView(row);LinearLayout text=p.column();p.weight(row,text);
            text.addView(p.label(item.optString("title"),16,true));text.addView(p.label(Alerts.label(p,id),14,false));
            text.setOnClickListener(v->{p.day=LocalDate.parse(item.optString("startDay"));p.go(0);});
            row.addView(p.button("변경",()->Alerts.pick(p,item)));
        }
        if(ids.isEmpty())box.addView(p.label("달력에서 단일 일정을 누른 뒤 ‘휴대폰 알림’을 선택하세요.",15,false));
        box.addView(p.button("달력에서 선택",()->p.go(0)));
        box.addView(p.label("이 기기에서만 울립니다. 절전 모드에서는 알림이 늦을 수 있습니다.",13,false));
    }
    void plans(){
        LinearLayout controls=p.row();p.segmented(controls);p.body.addView(controls);
        p.weight(controls,p.segment("날짜 미정",planPage==0,()->{planPage=0;p.render();}));
        p.weight(controls,p.segment("마감",planPage==1,()->{planPage=1;p.render();}));
        p.weight(controls,p.segment("미리 알림",planPage==2,()->{planPage=2;p.render();}));
        p.weight(controls,p.segment("할 일",planPage==3,()->{planPage=3;p.render();}));
        if(planPage==3){tasks(false);return;}
        if(planPage==2){reminders();return;}
        if(planPage==1){deadlines(false);return;}
        LinearLayout plans=p.card();plans.addView(p.button("＋ 미정 계획",()->editor(null,null,null)));
        for(JSONObject item:items.values())if(item.isNull("startDay")&&!item.optBoolean("task"))itemRow(plans,item,"미정");
        if(plans.getChildCount()==1)plans.addView(p.label("날짜 미정인 계획이 없습니다.",15,false));
    }
    private void deadlines(boolean today){
        LinearLayout box=p.card();box.addView(p.label(today?"오늘까지 마감":"마감 일정",17,true));
        for(JSONObject item:items.values()){
            if(!"Deadline".equals(item.optString("category"))||item.isNull("startDay")||
                Arrays.asList("Cancelled","Completed").contains(item.optString("status")))continue;
            LocalDate date=LocalDate.parse(item.optString("lastDay",item.optString("startDay")));
            if(!today||!date.isAfter(LocalDate.now()))itemRow(box,item,date.toString().substring(5));
        }
        if(box.getChildCount()==1)box.addView(p.label("남은 마감 일정이 없습니다.",14,false));
    }
    private void week(LinearLayout box,LocalDate first){
        for(int i=0;i<7;i++){
            LocalDate d=first.plusDays(i);
            View divider=new View(p);divider.setBackgroundColor(p.blend(p.paper,p.muted,.12f));
            box.addView(divider,-1,p.dp(1));
            LinearLayout r=p.row();box.addView(r);drop(r,d,null);
            r.addView(p.button(d.format(DateTimeFormatter.ofPattern("MM.dd")),()->choose(d)));
            LinearLayout col=p.column();p.weight(r,col);
            for(JSONObject a:events(d)){
                JSONObject item=items.get(a.optString("item"));
                TextView t=p.label(time(a,d)+"   "+item.optString("title"),p.prefs.getInt("type",14),false);t.setTextColor(Appearance.display(color(item),p.dark));
                t.setOnClickListener(v->actions(item,a));drag(t,item);col.addView(t);
            }
        }
    }
    private void table(LinearLayout box,LocalDate first){
        ScrollView sv=new ScrollView(p);sv.setNestedScrollingEnabled(true);
        box.addView(sv,new LinearLayout.LayoutParams(-1,p.dp(285)));
        LinearLayout lines=p.column();sv.addView(lines);
        for(int h=-1;h<24;h++){
            LinearLayout r=p.row();lines.addView(r);
            r.addView(p.label(h<0?"종일":String.format(Locale.ROOT,"%02d",h),11,false),p.dp(29),-2);
            for(int j=0;j<7;j++){
                LocalDate d=first.plusDays(j);
                Integer hour=h<0?null:h;
                LinearLayout col=p.column();col.setMinimumHeight(p.dp(42));col.setBackgroundColor(h%2==0?p.pale:p.paper);
                col.setOnClickListener(v->editor(null,d,hour));drop(col,d,hour);p.weight(r,col);
                for(JSONObject a:events(d)){
                    if(a.isNull("time")!=(h<0))continue;
                    if(h>=0){
                        long lower=d.atTime(h,0).atZone(display).toEpochSecond();
                        if(a.optDouble("time")>=lower+3600||a.optDouble("finish",a.optDouble("time")+60)<=lower)continue;
                    }
                    JSONObject item=items.get(a.optString("item"));
                    TextView t=p.label(item.optString("title"),p.prefs.getInt("type",14)-3,true);t.setMaxLines(2);t.setBackground(p.rounded(p.blend(p.paper,color(item),.22f),5));
                    t.setOnClickListener(v->actions(item,a));drag(t,item);col.addView(t);
                }
            }
        }
        sv.post(()->sv.scrollTo(0,p.dp(8*46)));
    }
    private void itemRow(LinearLayout group,JSONObject item,String at){itemRow(group,item,at,null);}
    private void itemRow(LinearLayout group,JSONObject item,String at,JSONObject occurrence){
        View divider=new View(p);divider.setBackgroundColor(p.blend(p.paper,p.ink,.10f));group.addView(divider,-1,p.dp(1));
        LinearLayout r=p.row();group.addView(r);r.setMinimumHeight(p.dp(54));
        View stripe=new View(p);stripe.setBackground(p.rounded(color(item),2));
        TextView left=p.label(at,13,true);left.setTextColor(p.muted);r.addView(left,p.dp(59),-2);r.addView(stripe,p.dp(4),p.dp(30));
        LinearLayout col=p.column();p.weight(r,col);
        TextView title=p.label(item.optString("title"),16,p.tab!=5);col.addView(title);
        if("Completed".equals(item.optString("status")))title.setPaintFlags(title.getPaintFlags()|Paint.STRIKE_THRU_TEXT_FLAG);
        TextView meta=p.label((item.optBoolean("task")?"할 일 · ":"")+("High".equals(item.optString("priority"))?"중요 · ":"")+category(item)+(item.optBoolean("pending")?(p.paired()?" · 동기화 대기":" · 기기 저장"):"")
            +("None".equals(item.optString("frequency","None"))?"":" · 반복"),12,false);
        meta.setTextColor(p.muted);if(p.tab!=5||p.paired()&&item.optBoolean("pending"))col.addView(meta);
        if(!item.optString("deviceNote").isEmpty()){
            TextView note=p.label(item.optString("deviceNote"),13,false);note.setMaxLines(2);note.setTextColor(p.muted);col.addView(note);
        }
        if(Alerts.has(p,item.optString("id"))){
            TextView badge=p.label("알림",11,true);badge.setTextColor(p.green);r.addView(badge);
        }
        r.addView(p.label("›",21,false));r.setOnClickListener(v->actions(item,occurrence));drag(r,item);
    }
    boolean editable(JSONObject item){
        return !p.paired()||(!item.optBoolean("pending")&&item.has("stamp"));
    }
    private void drag(View v,JSONObject item){
        if(!editable(item)||!"None".equals(item.optString("frequency","None")))return;
        v.setOnLongClickListener(x->x.startDragAndDrop(ClipData.newPlainText("planner",""),new View.DragShadowBuilder(x),item,0));
    }
    private void drop(View v,LocalDate day,Integer hour){
        v.setOnDragListener((view,e)->{
            if(!(e.getLocalState() instanceof JSONObject))return false;
            switch(e.getAction()){
            case DragEvent.ACTION_DRAG_ENTERED:view.setAlpha(.45f);break;
            case DragEvent.ACTION_DROP:
                JSONObject item=(JSONObject)e.getLocalState();
                editor(item,day,hour);break;
            case DragEvent.ACTION_DRAG_EXITED:case DragEvent.ACTION_DRAG_ENDED:view.setAlpha(1f);break;
            }
            return true;
        });
    }
    void search(){
        LinearLayout wrap=p.column();EditText query=p.input("제목 또는 분류","");wrap.addView(query);
        ListView list=new ListView(p);wrap.addView(list);
        List<JSONObject> hits=new ArrayList<>();
        AlertDialog dialog=new AlertDialog.Builder(p).setTitle("일정 검색").setView(wrap).setNegativeButton("닫기",null).create();
        Runnable filter=()->{
            hits.clear();List<String> labels=new ArrayList<>();String needle=query.getText().toString().trim().toLowerCase(Locale.ROOT);
            for(JSONObject x:items.values())if((x.optString("title")+" "+category(x)+" "+x.optString("deviceNote")).toLowerCase(Locale.ROOT).contains(needle)){
                hits.add(x);labels.add(x.optString("title")+" · "+x.optString("startDay","미정"));
            }
            list.setAdapter(new ArrayAdapter<>(p,android.R.layout.simple_list_item_1,labels));
        };
        query.addTextChangedListener(new android.text.TextWatcher(){
            public void afterTextChanged(android.text.Editable e){filter.run();}
            public void beforeTextChanged(CharSequence s,int start,int count,int after){}
            public void onTextChanged(CharSequence s,int start,int before,int count){}
        });
        list.setOnItemClickListener((a,v,i,l)->{dialog.dismiss();JSONObject x=hits.get(i);if(!x.isNull("startDay")){p.day=LocalDate.parse(x.optString("startDay"));p.go(0);}actions(x);});
        filter.run();dialog.show();
    }
    void openRow(LocalDate day,String id,String key){
        JSONObject item=find(id);
        if(item!=null)for(JSONObject row:events(day)){
            if(id.equals(row.optString("item"))&&key.equals(Events.occurrenceKey(row))){
                actions(item,row);return;
            }
        }
        p.toast("일정이 변경되었습니다. 달력에서 확인하세요.");
    }
    private void actions(JSONObject item){actions(item,null);}
    static String exceptionDate(JSONObject item,JSONObject occurrence){
        if(occurrence==null)return null;
        if(occurrence.isNull("time"))return occurrence.optString("first",null);
        try{
            return instant(occurrence,"time",ZoneId.of(item.optString("eventZone"))).toLocalDate().toString();
        }catch(DateTimeException unknownZone){
            // A device-zone fallback could exclude the wrong day.
            return null;
        }
    }
    private void exception(JSONObject item,String day,boolean skip){
        safely(()->{
            p.enqueue(Sync.exceptionEdit(item,day,skip));
            p.toast("Mac 동기화 후 달력에 반영됩니다.");
        });
    }
    private void actions(JSONObject item,JSONObject occurrence){
        ArrayList<String> names=new ArrayList<>();List<Runnable> tasks=new ArrayList<>();
        if(editable(item)){
            if(p.paired()&&p.snapshot().optInt("mobileVersion")>=16&&item.has("eventZone")
                &&!"None".equals(item.optString("frequency","None"))){
                String date=exceptionDate(item,occurrence);
                if(date!=null){
                    if(p.snapshot().optInt("mobileVersion")>=18&&item.has("detailStamp")){
                        names.add("이 회차만 수정 · "+date);
                        tasks.add(()->safely(()->form(null,null,null,detachedDraft(item,occurrence,date))));
                    }
                    names.add("이 회차만 제외 · "+date);tasks.add(()->exception(item,date,true));
                }
                JSONArray excluded=item.optJSONArray("excluded");
                if(excluded!=null&&excluded.length()>0){
                    names.add("제외한 회차 복원");tasks.add(()->{
                        String[] dates=new String[excluded.length()];
                        for(int i=0;i<dates.length;i++)dates[i]=excluded.optString(i);
                        new AlertDialog.Builder(p).setTitle("복원할 회차").setItems(dates,(dialog,i)->exception(item,dates[i],false))
                            .setNegativeButton("취소",null).show();
                    });
                }
            }
            names.add("수정");tasks.add(()->editor(item,null,null));
            if(!"Cancelled".equals(item.optString("status"))){
                boolean done="Completed".equals(item.optString("status"));
                names.add(done?"다시 열기":"완료");tasks.add(()->safely(()->{
                    JSONObject op=new JSONObject().put("item",item.getString("id")).put("before",item.getString("status"))
                        .put("action",done?"reopen":"complete");
                    p.enqueue(op);
                }));
            }
            names.add("휴지통으로 이동");tasks.add(()->confirmTrash(item));
        }
        if(Alerts.eligible(item)){
            String id=item.optString("id");
            names.add(Alerts.has(p,id)?"알림 변경 · "+Alerts.label(p,id):"휴대폰 알림");
            tasks.add(()->Alerts.pick(p,item));
        }
        names.add("다른 날짜에 복제");tasks.add(()->date(p.day,d->safely(()->{
            JSONObject draft=new JSONObject(item.toString());
            draft.put("frequency","None");draft.remove("until");
            form(null,d,null,draft);
        })));
        if(item.has("startDay")&&"None".equals(item.optString("frequency"))){
            names.add("기기 캘린더에 저장");tasks.add(()->safely(()->p.startActivity(DeviceCalendar.draft(item.toString()))));
        }
        if(names.isEmpty()){p.toast("Mac에서 변경을 확인한 후 편집할 수 있습니다.");return;}
        String scope="None".equals(item.optString("frequency","None"))?"":" · 전체 반복";
        new AlertDialog.Builder(p).setTitle(item.optString("title")+scope)
            .setNegativeButton("닫기",null).setItems(names.toArray(new String[0]),(d,i)->tasks.get(i).run()).show();
    }
    private void confirmTrash(JSONObject item){
        new AlertDialog.Builder(p).setTitle("휴지통으로 이동할까요?").setMessage(item.optString("title"))
            .setNegativeButton("취소",null).setPositiveButton("이동",(d,i)->safely(()->remove(item))).show();
    }
    private void remove(JSONObject item)throws Exception{
        if(p.paired()){queueTrash(item,"trash");return;}
        checkLocal();
        String id=item.getString("id");JSONArray ops=p.local.getJSONArray("ops"),moved=new JSONArray(),rest=new JSONArray();
        for(int i=0;i<ops.length();i++){
            JSONObject op=ops.getJSONObject(i);
            if(id.equals(op.optString("id"))||id.equals(op.optString("item")))moved.put(op);else rest.put(op);
        }
        JSONArray bin=p.local.optJSONArray("localTrash");if(bin==null)bin=new JSONArray();
        bin.put(new JSONObject().put("title",item.getString("title")).put("ops",moved));
        p.local.put("localTrash",bin).put("ops",rest);p.persist();
    }
    private void queueTrash(JSONObject item,String kind)throws Exception{
        p.enqueue(new JSONObject().put("action",kind).put("item",item.getString("id"))
            .put("payload",new JSONObject().put("stamp",item.getString("stamp")).toString()));
    }
    private void trash(){
        List<String> names=new ArrayList<>();List<Action> tasks=new ArrayList<>();
        JSONArray local=p.local.optJSONArray("localTrash"),trash=p.projection.optJSONArray("trash");
        if(local!=null)for(int i=0;i<local.length();i++){
            final int idx=i;JSONObject entry=local.optJSONObject(i);if(entry==null)continue;
            names.add(entry.optString("title")+" · 기기");
            tasks.add(()->{
                JSONArray ops=p.local.getJSONArray("ops"),moved=entry.getJSONArray("ops");
                if(moved.length()+ops.length()>1000)throw new Exception("먼저 동기화하세요.");
                for(int j=0;j<moved.length();j++)ops.put(moved.get(j));
                local.remove(idx);p.persist();
            });
        }
        if(trash!=null)for(int i=0;i<trash.length();i++){
            JSONObject t=trash.optJSONObject(i);
            names.add(t.optString("title")+(t.optBoolean("pending")?" · 대기":""));
            tasks.add(()->{if(!t.optBoolean("pending"))queueTrash(t,"restore");else p.toast("Mac 확인 대기 중");});
        }
        if(names.isEmpty()){p.toast("휴지통이 비어 있습니다.");return;}
        new AlertDialog.Builder(p).setTitle("복원할 일정 선택").setItems(names.toArray(new String[0]),(d,n)->safely(tasks.get(n))).show();
    }
    private void checkLocal()throws Exception{
        if(p.paired())throw new Exception("먼저 동기화를 완료하세요.");
    }
    private Spinner spinner(LinearLayout parent,String[] options,int index){
        Spinner s=new Spinner(p);s.setAdapter(new ArrayAdapter<>(p,android.R.layout.simple_spinner_dropdown_item,options));
        s.setSelection(index);parent.addView(s);return s;
    }
    TextView dateButton(LocalDate d){
        TextView t=p.button(d.toString(),()->{});
        t.setOnClickListener(v->date(LocalDate.parse(t.getText()),x->t.setText(x.toString())));return t;
    }
    static double endpoint(JSONObject original,String key,ZoneId zone,LocalDateTime value)throws Exception{
        if(original!=null&&!original.isNull(key)){
            ZonedDateTime prior=instant(original,key,zone);
            if(prior.toLocalDateTime().withSecond(0).withNano(0).equals(value))return original.getDouble(key);
        }
        if(zone.getRules().getValidOffsets(value).size()!=1)throw new Exception("서머타임 전환 시각은 다른 시간으로 지정하세요.");
        return value.atZone(zone).toEpochSecond();
    }
    private TextView timeButton(LocalTime time){
        TextView t=p.button(time.format(TIME),()->{});
        t.setOnClickListener(v->{LocalTime a=LocalTime.parse(t.getText());
            new TimePickerDialog(p,(picker,h,m)->t.setText(LocalTime.of(h,m).format(TIME)),a.getHour(),a.getMinute(),true).show();});
        return t;
    }
    private CheckBox check(String label,boolean on){
        CheckBox b=p.checkbox();b.setText(label);b.setChecked(on);b.setTextColor(p.ink);return b;
    }
    List<String> templates(){
        List<String> rows=new ArrayList<>();
        try{
            JSONArray stored=new JSONArray(p.prefs.getString("templates","[]"));
            for(int i=0;i<stored.length();i++)rows.add(stored.getString(i));
        }catch(Exception ignored){}
        String old=p.prefs.getString("template","");
        if(!old.isEmpty()&&!rows.contains(old))rows.add(old);
        return rows;
    }
    private void saveTemplates(List<String> rows){
        p.prefs.edit().remove("template").putString("templates",new JSONArray(rows).toString()).apply();
    }
    void quick(){
        LinearLayout box=p.column();box.setPadding(p.dp(20),0,p.dp(20),0);
        TextView base=dateButton(p.tab==5?LocalDate.now():p.day);box.addView(base);
        EditText text=p.input("매주 월요일 14:00~16:00 수학 공부","");box.addView(text);
        box.addView(p.label("시간 생략 시 종일 · 날짜 생략 시 기준일",13,false));
        List<String> saved=templates();
        if(!saved.isEmpty()){
            TextView library=p.button("저장한 템플릿 · "+saved.size(),()->{});
            box.addView(library);
            library.setOnClickListener(v->new AlertDialog.Builder(p).setTitle("템플릿 선택")
                .setItems(saved.toArray(new String[0]),(d,i)->text.setText(saved.get(i)))
                .setNeutralButton("삭제",(d,i)->new AlertDialog.Builder(p).setTitle("삭제할 템플릿 선택")
                    .setItems(saved.toArray(new String[0]),(dialog,n)->{
                        saved.remove(n);saveTemplates(saved);
                        library.setText("저장한 템플릿 · "+saved.size());
                        if(saved.isEmpty())library.setVisibility(View.GONE);
                    }).show()).show());
        }
        CheckBox remember=check("템플릿으로 저장",false);box.addView(remember);
        AlertDialog dlg=new AlertDialog.Builder(p).setTitle("빠른 입력").setView(box).setNegativeButton("취소",null)
            .setPositiveButton("초안 열기",null).show();
        dlg.getButton(-1).setOnClickListener(v->safely(()->{
            String raw=text.getText().toString().trim();
            java.util.regex.Matcher m=java.util.regex.Pattern.compile("^(매주 *)?(?:([월화수목금토일])요일 *)?(?:([0-9]{1,2}:[0-9]{2})(?: *[~-] *([0-9]{1,2}:[0-9]{2}))? +)?(.+)$").matcher(raw);
            if(!m.matches())throw new Exception("일정 제목을 입력하세요.");
            LocalDate d=LocalDate.parse(base.getText());
            if(m.group(2)!=null)d=d.with(java.time.temporal.TemporalAdjusters.nextOrSame(DayOfWeek.of(1+"월화수목금토일".indexOf(m.group(2)))));
            JSONObject draft=new JSONObject().put("title",m.group(5)).put("frequency",m.group(1)==null?"None":"Weekly");
            if(m.group(3)!=null){
                DateTimeFormatter fmt=DateTimeFormatter.ofPattern("H:mm").withResolverStyle(java.time.format.ResolverStyle.STRICT);
                ZonedDateTime start=d.atTime(LocalTime.parse(m.group(3),fmt)).atZone(display);
                ZonedDateTime end=m.group(4)==null?start.plusHours(1):d.atTime(LocalTime.parse(m.group(4),fmt)).atZone(display);
                if(!end.isAfter(start))end=end.plusDays(1);
                draft.put("allDay",false).put("begin",start.toEpochSecond()).put("finish",end.toEpochSecond());
            }
            if(remember.isChecked()){
                if(raw.length()>550)throw new Exception("템플릿이 너무 깁니다.");
                if(saved.size()>=30&&!saved.contains(raw))throw new Exception("템플릿은 30개까지 저장할 수 있습니다.");
                saved.remove(raw);saved.add(0,raw);saveTemplates(saved);
            }
            form(null,d,null,draft);dlg.dismiss();
        }));
    }
    void editor(JSONObject item,LocalDate destination,Integer hour){
        safely(()->form(item,destination,hour,null));
    }
    static JSONObject detachedDraft(JSONObject item,JSONObject occurrence,String date)throws Exception{
        JSONObject draft=new JSONObject(item.toString()).put("frequency","None").put("singleDay",date)
            .put("startDay",occurrence.getString("first")).put("lastDay",occurrence.getString("last"));
        draft.remove("until");draft.remove("excluded");
        if(!occurrence.isNull("time"))draft.put("begin",occurrence.getDouble("time")).put("finish",occurrence.getDouble("finish"));
        return draft;
    }
    void showRecovered(String id){
        safely(()->{
            JSONObject current=find(id);
            if(current==null){p.toast("일정이 변경되었습니다.");return;}
            if(!current.isNull("startDay")){p.day=LocalDate.parse(current.getString("startDay"));p.go(0);}
            actions(current);
        });
    }
    void recover(JSONObject draft){safely(()->form(null,null,null,draft));}
    private void form(JSONObject old,LocalDate destination,Integer hour,JSONObject draft)throws Exception{
        final boolean editing=old!=null;
        JSONObject source=editing?old:draft==null?new JSONObject():draft;
        String recovery=draft==null?"":draft.optString("reviewID");
        boolean single=draft!=null&&draft.has("singleDay");
        ZoneId zone=display;
        if((editing||!recovery.isEmpty())&&!source.isNull("eventZone")&&destination==null)try{zone=ZoneId.of(source.getString("eventZone"));}catch(Exception ignored){}
        final ZoneId z=zone;
        boolean timed=(editing||draft!=null)&&!source.optBoolean("allDay",true)&&!source.isNull("begin");
        LocalDate original=timed?instant(source,"begin",z).toLocalDate():LocalDate.parse(source.optString("startDay",p.day.toString()));
        LocalDate endDate=timed?instant(source,"finish",z).toLocalDate():LocalDate.parse(source.optString("lastDay",original.toString()));
        LocalTime initial=hour!=null?LocalTime.of(hour,0):timed?instant(source,"begin",z).toLocalTime():LocalTime.of(9,0);
        LocalDate from=destination!=null?destination:original;
        LocalDate to=from.plusDays(ChronoUnit.DAYS.between(original,endDate));
        LocalTime finish=timed?instant(source,"finish",z).toLocalTime():initial.plusHours(1);
        if(hour!=null){
            long seconds=timed?source.getLong("finish")-source.getLong("begin"):3600;
            LocalDateTime end=from.atTime(initial).plusSeconds(seconds);to=end.toLocalDate();finish=end.toLocalTime();
        }
        final String originalFinish=finish.format(TIME);LinearLayout form=p.column();form.setPadding(p.dp(18),0,p.dp(18),0);
        EditText title=p.input("일정 제목",source.optString("title"));form.addView(title);
        Spinner category=spinner(form,NAMES,pos(CATEGORIES,source.optString("category")));
        LinearLayout flags=p.row();form.addView(flags);
        CheckBox undated=check("날짜 미정",destination==null&&source.isNull("startDay"));
        CheckBox all=check("종일",!timed&&hour==null);
        p.weight(flags,undated);p.weight(flags,all);
        LinearLayout dates=p.column();form.addView(dates);
        dates.addView(p.label("시작과 종료 · "+z,13,false));
        LinearLayout r=p.row();dates.addView(r);
        TextView start=dateButton(from),end=dateButton(to);p.weight(r,start);p.weight(r,end);
        start.setOnClickListener(v->date(LocalDate.parse(start.getText()),x->{
            if(end.getText().toString().equals(start.getText().toString()))end.setText(x.toString());
            start.setText(x.toString());
        }));
        LinearLayout times=p.row();dates.addView(times);
        TextView t1=timeButton(initial),t2=timeButton(finish);p.weight(times,t1);p.weight(times,t2);
        Spinner frequency=spinner(dates,INTERVALS,pos(REPEATS,source.optString("frequency")));
        CheckBox limit=check("반복 종료일 지정",!source.isNull("until"));dates.addView(limit);
        TextView until=dateButton(LocalDate.parse(source.optString("until",from.plusMonths(1).toString())));dates.addView(until);
        if(single){
            undated.setVisibility(View.GONE);frequency.setVisibility(View.GONE);limit.setVisibility(View.GONE);
            form.addView(p.label("이 회차만 별도 일정으로 저장합니다. 나머지 반복은 유지됩니다.",13,false));
        }
        EventDetails details=new EventDetails(p,form,source);
        Runnable show=()->{
            details.countdown.setEnabled(!undated.isChecked()&&frequency.getSelectedItemPosition()==0);
            dates.setVisibility(undated.isChecked()?View.GONE:View.VISIBLE);all.setEnabled(!undated.isChecked());
            times.setVisibility(all.isChecked()?View.GONE:View.VISIBLE);until.setVisibility(limit.isChecked()?View.VISIBLE:View.GONE);
        };
        frequency.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener(){
            public void onItemSelected(AdapterView<?> a,View v,int n,long id){show.run();}
            public void onNothingSelected(AdapterView<?> a){}
        });
        for(CheckBox b:new CheckBox[]{undated,all,limit})b.setOnClickListener(v->show.run());show.run();
        ScrollView sc=new ScrollView(p);sc.addView(form);
        AlertDialog dialog=new AlertDialog.Builder(p).setTitle(!recovery.isEmpty()?"새 일정으로 복구":single?"이 회차만 수정":editing?"일정 수정":"새 일정").setView(sc)
            .setNegativeButton("취소",null).setPositiveButton("저장",null).show();
        dialog.getButton(-1).setOnClickListener(v->safely(()->{
            String text=title.getText().toString().trim();
            if(text.isEmpty()||text.length()>500)throw new Exception("제목은 1~500자로 입력하세요.");
            boolean none=undated.isChecked(),allDay=none||all.isChecked();
            LocalDate a=LocalDate.parse(start.getText()),b=LocalDate.parse(end.getText());
            String repeat=none?"None":REPEATS[frequency.getSelectedItemPosition()];
            JSONObject data=new JSONObject().put("zone",z.getId()).put("allDay",allDay).put("frequency",repeat);
            if(!none){
                if(a.getYear()<1900||b.getYear()>2200||b.isBefore(a)||ChronoUnit.DAYS.between(a,b)>3660)throw new Exception("시작과 종료 날짜를 확인하세요.");
                data.put("first",a.toString()).put("last",b.toString());
                if(!allDay){
                    LocalDateTime l=a.atTime(LocalTime.parse(t1.getText())),h=b.atTime(LocalTime.parse(t2.getText()));
                    JSONObject prior=timed&&destination==null?source:null;
                    double begin=endpoint(prior,"begin",z,l),last=endpoint(prior,"finish",z,h);
                    if(begin>=last)throw new Exception("종료 시각이 시작 시각보다 늦어야 합니다.");
                    data.put("begin",begin).put("finish",last);
                }
                if(limit.isChecked()&&!repeat.equals("None")){
                    LocalDate cutoff=LocalDate.parse(until.getText());
                    if(cutoff.isBefore(a)||cutoff.getYear()>2200)throw new Exception("반복 종료일을 확인하세요.");
                    data.put("until",cutoff.toString());
                }
            }
            boolean meta=editing&&destination==null&&none==source.isNull("startDay")&&allDay==source.optBoolean("allDay",true)
                &&original.equals(a)&&endDate.equals(b)&&t1.getText().toString().equals(initial.format(TIME))
                &&t2.getText().toString().equals(originalFinish)&&repeat.equals(source.optString("frequency"))
                &&val(data,"until").equals(val(source,"until"));
            if(meta&&timed)data.put("begin",source.getDouble("begin")).put("finish",source.getDouble("finish"));
            if(meta&&p.paired())data.put("metadataOnly",true);
            data.put("details",details.values(editing||single,!none,repeat));
            if(single){
                JSONObject current=find(source.getString("id"));
                if(current==null||!editable(current)||!current.optString("stamp").equals(source.getString("stamp"))
                    ||!current.optString("detailStamp").equals(source.getString("detailStamp")))
                    throw new Exception("반복 일정이 변경됐습니다. 다시 열어 주세요.");
                data.put("stamp",source.getString("stamp"));
            }
            save(old,single?source:null,recovery,text,CATEGORIES[category.getSelectedItemPosition()],data,details.note.getText().toString());
            dialog.dismiss();
        }));
    }
    private void save(JSONObject old,JSONObject series,String recovery,String title,String category,JSONObject d,String note)throws Exception{
        boolean local=old!=null&&old.isNull("stamp");
        JSONObject op=new JSONObject().put("title",title).put("category",category);
        if(old!=null&&!local){
            op.put("item",old.getString("id"));d.put("stamp",old.getString("stamp"));
        }
        if(p.paired()&&p.snapshot().optInt("mobileVersion")<15){
            if(old!=null||!d.getBoolean("allDay")||!"None".equals(d.optString("frequency"))||!val(d,"first").equals(val(d,"last")))
                throw new Exception("Mac 2.9.0 이상에서 다시 동기화하세요.");
            op.put("action","add").put("day",d.opt("first")).put("zone",d.optString("zone"));
        }else op.put("action",old==null||local?"schedule":"edit").put("payload",d.toString());
        if(series!=null)op.put("action","detach").put("item",series.getString("id")).put("day",series.getString("singleDay"));
        if(!d.isNull("first"))p.day=d.getBoolean("allDay")?LocalDate.parse(d.getString("first")):instant(d,"begin",display).toLocalDate();
        if(local)checkLocal();
        if(!local&&p.local.getJSONArray("ops").length()>=1000)throw new Exception("먼저 동기화하세요.");
        if(old==null)op.put("id",UUID.randomUUID().toString().toUpperCase(Locale.ROOT));
        if(!recovery.isEmpty()){
            if(ChangeReview.state(p.local,recovery).startsWith("copy/"))throw new Exception("이미 새 일정으로 저장했습니다.");
            ChangeReview.mark(p.local,recovery,"copy/"+op.getString("id"));
        }
        String noteId=old==null?op.getString("id"):old.getString("id");
        JSONObject notes=p.local.optJSONObject("deviceNotes");
        if(notes==null)notes=new JSONObject();
        if(note.isEmpty())notes.remove(noteId);else notes.put(noteId,note);
        p.local.put("deviceNotes",notes);
        if(local){
            JSONArray ops=p.local.getJSONArray("ops");
            for(int i=0;i<ops.length();i++)if(old.getString("id").equals(ops.getJSONObject(i).optString("id"))){
                String id=old.getString("id");
                ops.put(i,op.put("id",id));
                String status=d.isNull("first")?"Unscheduled":"Confirmed";
                for(int j=i+1;j<ops.length();j++){
                    JSONObject next=ops.getJSONObject(j);
                    if(id.equals(next.optString("item"))&&"complete".equals(next.optString("action")))
                        next.put("before",status);
                }
                p.persist();return;
            }
            throw new Exception("변경된 일정입니다.");
        }
        p.enqueue(op);
    }
    private static List<Object> identity(String title,boolean all,Object start,Object end){
        return Arrays.asList(title,all,start,end);
    }
    static JSONArray copies(JSONArray rows,boolean[] selected,Collection<JSONObject> existing,boolean duplicates)throws Exception{
        return copies(rows,selected,existing,duplicates,null);
    }
    static JSONArray copies(JSONArray rows,boolean[] selected,Collection<JSONObject> existing,boolean duplicates,JSONObject notes)throws Exception{
        Set<List<Object>> seen=new HashSet<>();
        for(JSONObject item:existing){
            boolean all=item.optBoolean("allDay");
            seen.add(identity(item.optString("title"),all,all?item.optString("startDay"):item.optDouble("begin"),
                all?item.optString("lastDay"):item.optDouble("finish")));
        }
        JSONArray batch=new JSONArray();
        for(int i=0;i<selected.length;i++)if(selected[i]){
            JSONObject e=rows.getJSONObject(i);boolean all=e.getBoolean("allDay");
            String title=e.getString("title").trim();
            if(title.isEmpty()||title.length()>500)throw new Exception("제목은 1~500자여야 합니다.");
            double begin=e.getDouble("begin"),finish=e.getDouble("finish");
            if(!all&&finish<=begin)finish=begin+1800;
            JSONObject data=new JSONObject().put("first",e.getString("first")).put("last",e.getString("last"))
                .put("allDay",all).put("zone",ZoneId.systemDefault().getId()).put("frequency","None");
            if(!all)data.put("begin",begin).put("finish",finish).put("last",instant(data,"finish",ZoneId.systemDefault()).toLocalDate().toString());
            if(!seen.add(identity(title,all,all?data.getString("first"):begin,all?data.getString("last"):finish))&&!duplicates)continue;
            String id=UUID.randomUUID().toString().toUpperCase(Locale.ROOT);
            if(notes!=null&&!e.optString("note").isEmpty())notes.put(id,e.getString("note"));
            batch.put(new JSONObject().put("id",id)
                .put("action","schedule").put("title",title).put("category","Personal").put("payload",data.toString()));
        }
        return batch;
    }
    private void importCopies(JSONArray rows,boolean[] selected,boolean duplicates,boolean includeNotes){
        safely(()->{
            if(p.paired()&&p.snapshot().optInt("mobileVersion")<15)throw new Exception("Mac 2.9.0 이상에서 다시 동기화하세요.");
            JSONObject notes=includeNotes?new JSONObject(p.local.optString("deviceNotes","{}")):null;
            JSONArray batch=copies(rows,selected,items.values(),duplicates,notes),ops=p.local.getJSONArray("ops");
            if(batch.length()==0){p.toast("새로 복제할 일정이 없습니다.");return;}
            if(ops.length()+batch.length()>1000)throw new Exception("먼저 동기화하거나 선택한 일정을 줄여 주세요.");
            if(notes!=null)p.local.put("deviceNotes",notes);
            for(int i=0;i<batch.length();i++)ops.put(batch.getJSONObject(i));
            p.persist();p.toast(batch.length()+"개 일정을 복제했습니다.");
        });
    }
    void external(JSONArray rows){external(rows,-1);}
    void external(JSONArray rows,int skipped){
        if(rows.length()==0){p.toast("이번 달 기기에 표시되는 일정이 없습니다.");return;}
        String[] labels=new String[rows.length()];boolean[] selected=new boolean[rows.length()];
        for(int i=0;i<labels.length;i++){
            JSONObject e=rows.optJSONObject(i);
            String at=e.optBoolean("allDay")?"종일":instant(e,"begin",ZoneId.systemDefault()).format(TIME);
            labels[i]=e.optString("first")+" "+at+" · "+e.optString("calendar")+"\n"+e.optString("title");
        }
        String heading=skipped<0?"복제할 회차 선택":"ICS "+rows.length()+"건 · 제외 "+skipped+"건";
        new AlertDialog.Builder(p).setTitle(heading).setMultiChoiceItems(labels,selected,(dialog,i,on)->selected[i]=on)
            .setNegativeButton("취소",null).setPositiveButton("다음",(dialog,which)->safely(()->{
                int count=0;for(boolean yes:selected)if(yes)count++;
                if(count==0){p.toast("일정을 선택하세요.");return;}
                int fresh=copies(rows,selected,items.values(),false).length();
                AlertDialog.Builder confirm=new AlertDialog.Builder(p).setTitle(count+"개 회차를 복제할까요?")
                    .setMessage("새 일정 "+fresh+"개 · 제목과 시간이 같은 일정 "+(count-fresh)+"개\n원본은 유지하고 각각 독립된 개인 일정으로 저장합니다.")
                    .setNegativeButton("취소",null);
                CheckBox notes=p.checkbox();
                if(skipped>=0){
                    notes.setText("설명을 기기 개인 메모로 가져오기");
                    confirm.setView(notes);
                }
                if(fresh>0)confirm.setPositiveButton("새 일정만 복제",(x,y)->importCopies(rows,selected,false,notes.isChecked()));
                if(count>fresh)confirm.setNeutralButton("중복 포함 복제",(x,y)->importCopies(rows,selected,true,notes.isChecked()));
                confirm.show();
            })).show();
    }
}
