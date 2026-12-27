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
    private static final String[] CATEGORIES={"Personal","Coursework","Study Group","Self Study","Research","Academic Event","Deadline","Travel","Rest"};
    private static final String[] NAMES={"개인","수업","스터디","자율 학습","연구","학술 행사","마감","여행","휴식"};
    private static final String[] REPEATS={"None","Daily","Weekly","Monthly","Yearly"};
    private static final String[] INTERVALS={"반복 안 함","매일","매주","매월","매년"};
    private static final DateTimeFormatter TIME=DateTimeFormatter.ofPattern("HH:mm");
    private ZoneId display=ZoneId.systemDefault();
    CalendarScreen(Planner planner){p=planner;}
    private interface Action {void run() throws Exception;}
    private void safely(Action a){try{a.run();}catch(Exception e){p.problem(e);}}
    private static String val(JSONObject o,String key){return o.isNull(key)?"":o.optString(key);}
    private static int pos(String[] values,String text){return Math.max(0,Arrays.asList(values).indexOf(text));}
    private String category(JSONObject item){return NAMES[pos(CATEGORIES,item.optString("category"))];}
    private static ZonedDateTime instant(JSONObject o,String key,ZoneId zone){
        return Instant.ofEpochMilli(Math.round(o.optDouble(key,0)*1000)).atZone(zone);
    }
    private String time(JSONObject a,LocalDate d){
        if(a.isNull("time"))return "종일";
        return d.toString().equals(a.optString("first"))?instant(a,"time",display).format(TIME):"계속";
    }
    private void choose(LocalDate d){
        if(d.getYear()<1900||d.getYear()>2200){p.toast("1900~2200년 사이의 날짜를 선택하세요.");return;}
        p.day=d;p.render();
    }
    private void date(LocalDate d,java.util.function.Consumer<LocalDate> changed){
        new DatePickerDialog(p,(v,y,m,n)->changed.accept(LocalDate.of(y,m+1,n)),d.getYear(),d.getMonthValue()-1,d.getDayOfMonth()).show();
    }
    private void index()throws Exception{
        items.clear();days.clear();
        try{display=ZoneId.of(p.snapshot().getString("zone"));}catch(Exception e){display=ZoneId.systemDefault();}
        JSONArray list=p.projection.getJSONArray("items"),agenda=p.projection.getJSONArray("agenda");
        for(int i=0;i<list.length();i++){
            JSONObject item=list.getJSONObject(i);items.put(item.getString("id"),item);
        }
        LocalDate start=p.day.withDayOfMonth(1).minusDays(7),end=start.plusDays(49);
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
    void render()throws Exception{
        index();
        LinearLayout controls=p.row();p.body.addView(controls);
        String[] names={"월간","주간","시간표"};
        for(int i=0;i<3;i++){
            final int n=i;
            Runnable change=()->{p.mode=n;p.prefs.edit().putInt("view",n).apply();p.render();};
            p.weight(controls,n==p.mode?p.primary(names[n],change):p.button(names[n],change));
        }
        LinearLayout box=p.card(),header=p.row();box.addView(header);
        p.weight(header,p.label(p.day.format(DateTimeFormatter.ofPattern("yyyy년 M월",Locale.KOREAN)),20,true));
        header.addView(p.button("‹",()->choose(p.mode==0?p.day.minusMonths(1):p.day.minusWeeks(1))));
        header.addView(p.button("오늘",()->choose(LocalDate.now())));
        header.addView(p.button("›",()->choose(p.mode==0?p.day.plusMonths(1):p.day.plusWeeks(1))));
        LinearLayout labels=p.row();box.addView(labels);
        for(char c:"일월화수목금토".toCharArray()){
            TextView t=p.label(String.valueOf(c),12,true);t.setGravity(Gravity.CENTER);t.setTextColor(c=='일'?0xffb74444:p.muted);p.weight(labels,t);
        }
        LocalDate base=p.mode==0?p.day.withDayOfMonth(1):p.day;
        LocalDate first=base.minusDays(base.getDayOfWeek().getValue()%7);
        int weeks=p.mode==0?(p.day.lengthOfMonth()+base.getDayOfWeek().getValue()%7+6)/7:1;
        for(int w=0;w<weeks;w++){
            LinearLayout r=p.row();box.addView(r);
            for(int i=0;i<7;i++){
                LocalDate d=first.plusDays(w*7+i);
                int count=events(d).size();
                TextView cell=p.label(String.valueOf(d.getDayOfMonth())+(count>0?"\n•":"\n "),14,true);
                cell.setGravity(Gravity.CENTER);cell.setPadding(0,0,0,0);cell.setMinHeight(p.dp(43));
                cell.setContentDescription(d+" 일정 "+count+"개");
                if(d.equals(p.day)){cell.setBackground(p.rounded(p.green,13));cell.setTextColor(Color.WHITE);}
                else if(d.equals(LocalDate.now()))cell.setBackground(p.rounded(p.pale,13));
                else if(p.mode==0&&d.getMonth()!=p.day.getMonth())cell.setTextColor(0xff9ca9a4);
                else if(i==0)cell.setTextColor(0xffb74444);
                cell.setOnClickListener(v->choose(d));cell.setOnLongClickListener(v->{editor(null,d,null);return true;});
                drop(cell,d,null);p.weight(r,cell);
            }
        }
        if(p.mode==1)week(box,first);
        if(p.mode==2)table(box,first);
        LinearLayout line=p.row();p.body.addView(line);
        p.weight(line,p.button(p.day.format(DateTimeFormatter.ofPattern("M월 d일 EEEE",Locale.KOREAN)),()->date(p.day,this::choose)));
        line.addView(p.button("검색",this::search));line.addView(p.button("휴지통",this::trash));
        LinearLayout agenda=p.card();
        if(!display.equals(ZoneId.systemDefault())&&!display.getRules().equals(ZoneId.systemDefault().getRules()))
            agenda.addView(p.label("달력 시간대 · "+display,13,false));
        List<JSONObject> entries=events(p.day);
        if(entries.isEmpty())agenda.addView(p.label("예정된 일정이 없습니다.",15,false));
        int n=0;
        for(JSONObject a:entries){
            if(++n>100){agenda.addView(p.label("100건까지 표시합니다. 검색으로 더 찾아보세요.",13,false));break;}
            itemRow(agenda,items.get(a.getString("item")),time(a,p.day));
        }
        p.body.addView(p.button("삼성 · Google 캘린더에서 복제",p::device));
        LinearLayout plans=p.card();plans.addView(p.label("날짜 미정",17,true));
        n=0;
        for(JSONObject item:items.values())if(item.isNull("startDay")&&n++<60)itemRow(plans,item,"미정");
        plans.addView(p.button("＋ 미정 계획",()->editor(null,null,null)));
        if(!p.paired())p.body.addView(p.button("Mac 일정 연결 · 백업 가져오기",()->p.go(4)));
    }
    private void week(LinearLayout box,LocalDate first){
        for(int i=0;i<7;i++){
            LocalDate d=first.plusDays(i);
            LinearLayout r=p.row();box.addView(r);drop(r,d,null);
            r.addView(p.button(d.format(DateTimeFormatter.ofPattern("MM.dd")),()->choose(d)));
            LinearLayout col=p.column();p.weight(r,col);
            for(JSONObject a:events(d)){
                JSONObject item=items.get(a.optString("item"));
                TextView t=p.label(time(a,d)+"   "+item.optString("title"),14,false);
                t.setOnClickListener(v->actions(item));drag(t,item);col.addView(t);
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
                LinearLayout col=p.column();col.setMinimumHeight(p.dp(42));col.setBackgroundColor(h%2==0?0xfff1f5f1:p.paper);
                col.setOnClickListener(v->editor(null,d,hour));drop(col,d,hour);p.weight(r,col);
                for(JSONObject a:events(d)){
                    if(a.isNull("time")!=(h<0))continue;
                    if(h>=0){
                        long lower=d.atTime(h,0).atZone(display).toEpochSecond();
                        if(a.optDouble("time")>=lower+3600||a.optDouble("finish",a.optDouble("time")+60)<=lower)continue;
                    }
                    JSONObject item=items.get(a.optString("item"));
                    TextView t=p.label(item.optString("title"),11,true);t.setMaxLines(2);t.setBackground(p.rounded(p.pale,5));
                    t.setOnClickListener(v->actions(item));drag(t,item);col.addView(t);
                }
            }
        }
        sv.post(()->sv.scrollTo(0,p.dp(8*46)));
    }
    private void itemRow(LinearLayout group,JSONObject item,String at){
        LinearLayout r=p.row();group.addView(r);
        TextView left=p.label(at,13,true);left.setTextColor(p.green);r.addView(left,p.dp(59),-2);
        LinearLayout col=p.column();p.weight(r,col);
        TextView title=p.label(item.optString("title"),16,true);col.addView(title);
        if("Completed".equals(item.optString("status")))title.setPaintFlags(title.getPaintFlags()|Paint.STRIKE_THRU_TEXT_FLAG);
        TextView meta=p.label(category(item)+(item.optBoolean("pending")?(p.paired()?" · 동기화 대기":" · 기기 저장"):"")
            +("None".equals(item.optString("frequency","None"))?"":" · 반복"),12,false);
        meta.setTextColor(p.muted);col.addView(meta);
        r.addView(p.label("›",21,false));r.setOnClickListener(v->actions(item));drag(r,item);
    }
    private boolean editable(JSONObject item){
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
    private void search(){
        LinearLayout wrap=p.column();EditText query=p.input("제목 또는 분류","");wrap.addView(query);
        ListView list=new ListView(p);wrap.addView(list);
        List<JSONObject> hits=new ArrayList<>();
        AlertDialog dialog=new AlertDialog.Builder(p).setTitle("일정 검색").setView(wrap).setNegativeButton("닫기",null).create();
        Runnable filter=()->{
            hits.clear();List<String> labels=new ArrayList<>();String needle=query.getText().toString().trim().toLowerCase(Locale.ROOT);
            for(JSONObject x:items.values())if((x.optString("title")+" "+category(x)).toLowerCase(Locale.ROOT).contains(needle)){
                hits.add(x);labels.add(x.optString("title")+" · "+x.optString("startDay","미정"));
            }
            list.setAdapter(new ArrayAdapter<>(p,android.R.layout.simple_list_item_1,labels));
        };
        query.addTextChangedListener(new android.text.TextWatcher(){
            public void afterTextChanged(android.text.Editable e){filter.run();}
            public void beforeTextChanged(CharSequence s,int start,int count,int after){}
            public void onTextChanged(CharSequence s,int start,int before,int count){}
        });
        list.setOnItemClickListener((a,v,i,l)->{dialog.dismiss();JSONObject x=hits.get(i);if(!x.isNull("startDay"))choose(LocalDate.parse(x.optString("startDay")));actions(x);});
        filter.run();dialog.show();
    }
    private void actions(JSONObject item){
        ArrayList<String> names=new ArrayList<>();List<Runnable> tasks=new ArrayList<>();
        if(editable(item)){
            names.add("수정");tasks.add(()->editor(item,null,null));
            if(!"Cancelled".equals(item.optString("status"))){
                boolean done="Completed".equals(item.optString("status"));
                names.add(done?"다시 열기":"완료");tasks.add(()->safely(()->{
                    JSONObject op=new JSONObject().put("item",item.getString("id")).put("before",item.getString("status"))
                        .put("action",done?"reopen":"complete");
                    p.enqueue(op);
                }));
            }
            names.add("휴지통으로 이동");tasks.add(()->new AlertDialog.Builder(p).setTitle("휴지통으로 이동할까요?")
                .setMessage(item.optString("title")).setNegativeButton("취소",null).setPositiveButton("이동",(d,i)->safely(()->remove(item))).show());
        }
        if(item.has("startDay")&&"None".equals(item.optString("frequency"))){
            names.add("기기 캘린더에 저장");tasks.add(()->safely(()->p.startActivity(DeviceCalendar.draft(item.toString()))));
        }
        if(names.isEmpty()){p.toast("Mac에서 변경을 확인한 후 편집할 수 있습니다.");return;}
        String scope="None".equals(item.optString("frequency","None"))?"":" · 전체 반복";
        new AlertDialog.Builder(p).setTitle(item.optString("title")+scope)
            .setNegativeButton("닫기",null).setItems(names.toArray(new String[0]),(d,i)->tasks.get(i).run()).show();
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
    private TextView dateButton(LocalDate d){
        TextView t=p.button(d.toString(),()->{});
        t.setOnClickListener(v->date(LocalDate.parse(t.getText()),x->t.setText(x.toString())));return t;
    }
    private TextView timeButton(LocalTime time){
        TextView t=p.button(time.format(TIME),()->{});
        t.setOnClickListener(v->{LocalTime a=LocalTime.parse(t.getText());
            new TimePickerDialog(p,(picker,h,m)->t.setText(LocalTime.of(h,m).format(TIME)),a.getHour(),a.getMinute(),true).show();});
        return t;
    }
    private CheckBox check(String label,boolean on){
        CheckBox b=new CheckBox(p);b.setText(label);b.setChecked(on);b.setTextColor(p.ink);return b;
    }
    void editor(JSONObject item,LocalDate destination,Integer hour){
        safely(()->form(item,destination,hour));
    }
    private void form(JSONObject old,LocalDate destination,Integer hour)throws Exception{
        final boolean editing=old!=null;
        JSONObject source=editing?old:new JSONObject();
        ZoneId zone=display;
        if(editing&&!source.isNull("eventZone")&&destination==null)try{zone=ZoneId.of(source.getString("eventZone"));}catch(Exception ignored){}
        final ZoneId z=zone;
        boolean timed=editing&&!source.optBoolean("allDay",true)&&!source.isNull("begin");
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
        Runnable show=()->{
            dates.setVisibility(undated.isChecked()?View.GONE:View.VISIBLE);all.setEnabled(!undated.isChecked());
            times.setVisibility(all.isChecked()?View.GONE:View.VISIBLE);until.setVisibility(limit.isChecked()?View.VISIBLE:View.GONE);
        };
        for(CheckBox b:new CheckBox[]{undated,all,limit})b.setOnClickListener(v->show.run());show.run();
        ScrollView sc=new ScrollView(p);sc.addView(form);
        AlertDialog dialog=new AlertDialog.Builder(p).setTitle(editing?"일정 수정":"새 일정").setView(sc)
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
                    if(z.getRules().getValidOffsets(l).isEmpty()||z.getRules().getValidOffsets(h).isEmpty())throw new Exception("서머타임 전환 시각을 확인하세요.");
                    long begin=l.atZone(z).toEpochSecond(),last=h.atZone(z).toEpochSecond();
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
            save(old,text,CATEGORIES[category.getSelectedItemPosition()],data);
            dialog.dismiss();
        }));
    }
    private void save(JSONObject old,String title,String category,JSONObject d)throws Exception{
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
        if(!d.isNull("first"))p.day=d.getBoolean("allDay")?LocalDate.parse(d.getString("first")):instant(d,"begin",display).toLocalDate();
        if(local){
            checkLocal();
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
    void external(JSONArray rows){
        if(rows.length()==0){p.toast("이번 달 기기에 표시되는 일정이 없습니다.");return;}
        String[] labels=new String[rows.length()];
        for(int i=0;i<labels.length;i++){
            JSONObject e=rows.optJSONObject(i);labels[i]=e.optString("first")+" · "+e.optString("calendar")+"\n"+e.optString("title");
        }
        new AlertDialog.Builder(p).setTitle("복제할 회차 선택").setItems(labels,(dialog,i)->safely(()->{
            JSONObject e=rows.getJSONObject(i);boolean all=e.getBoolean("allDay");
            double begin=e.getDouble("begin"),finish=e.getDouble("finish");
            if(!all&&finish<=begin)finish=begin+1800;
            JSONObject data=new JSONObject().put("first",e.getString("first")).put("last",e.getString("last"))
                .put("allDay",all).put("zone",ZoneId.systemDefault().getId()).put("frequency","None");
            if(!all)data.put("begin",begin).put("finish",finish).put("last",instant(data,"finish",ZoneId.systemDefault()).toLocalDate().toString());
            boolean duplicate=false;
            for(JSONObject item:items.values())if(item.optString("title").equals(e.getString("title"))&&item.optBoolean("allDay")==all){
                if(all?val(data,"first").equals(val(item,"startDay"))&&val(data,"last").equals(val(item,"lastDay")):
                    begin==item.optDouble("begin")&&finish==item.optDouble("finish"))duplicate=true;
            }
            new AlertDialog.Builder(p).setTitle(duplicate?"같은 일정이 있습니다. 다시 복제할까요?":"플래너로 복제할까요?")
                .setMessage(labels[i]).setPositiveButton("복제",(x,y)->safely(()->save(null,e.getString("title"),"Personal",data)))
                .setNegativeButton("취소",null).show();
        })).show();
    }
}
