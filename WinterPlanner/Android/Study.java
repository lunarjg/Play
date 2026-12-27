package io.github.lunarjg.winterplanner;

import android.app.AlertDialog;
import android.content.res.ColorStateList;
import android.text.InputType;
import android.view.*;
import android.widget.*;
import java.io.*;
import java.time.*;
import java.util.*;
import org.json.*;

/** Native study screens. Use the same session and operation format as the Mac companion. */
final class Study {
    private final Planner p;
    private final JSONObject snapshot;
    private final JSONArray projects,goals,ops;
    private final boolean advanced;
    private interface Action { void run() throws Exception; }
    private Study(Planner p) throws Exception {
        this.p=p;
        snapshot=p.snapshot();
        ops=array(p.local,"ops");
        StudyQueue queue=new StudyQueue(snapshot,ops,LocalDate.now());
        projects=queue.projects;goals=queue.goals;
        advanced=snapshot.optInt("mobileVersion")>=15;
    }
    static void render(Planner p,int tab) throws Exception {
        Study s=new Study(p);
        if(tab==1)s.focus();
        else if(tab==2||tab==7)s.goals(tab==7);
        else s.stats();
    }
    private static long seconds(Planner p,LocalDate day){
        JSONObject daily=p.snapshot().optJSONObject("dailySeconds");
        long total=daily==null?0:daily.optLong(day.toString(),0);
        JSONArray ops=array(p.local,"ops");
        for(int i=0;i<ops.length();i++){
            JSONObject op=ops.optJSONObject(i);
            if("focus".equals(op.optString("action"))&&day.equals(Instant.ofEpochSecond(op.optLong("time")).atZone(ZoneId.systemDefault()).toLocalDate()))
                total+=op.optLong("seconds");
        }
        return total;
    }
    static void summary(Planner p){
        LinearLayout card=p.card();card.setBackground(p.rounded(p.blend(p.paper,p.green,.07f),19));
        TextView title=p.label("오늘 집중 시간",16,true);p.icon(title,R.drawable.ic_focus,false);card.addView(title);
        TextView time=p.label(duration(seconds(p,LocalDate.now())),36,true);card.addView(time);
        JSONObject clock=p.local.optJSONObject("clock");
        if(clock!=null){
            card.addView(p.label(clock.optString("title","집중"),14,false));
            Runnable tick=new Runnable(){
                public void run(){
                    LocalDate day=LocalDate.now();long now=System.currentTimeMillis()/1000;
                    long midnight=day.atStartOfDay(ZoneId.systemDefault()).toEpochSecond();
                    long total=seconds(p,day);
                    JSONArray parts=array(clock,"parts");
                    for(int i=0;i<parts.length();i++){
                        JSONObject part=parts.optJSONObject(i);
                        if(part!=null&&part.optLong("time")>=midnight)total+=part.optLong("seconds");
                    }
                    if(!clock.isNull("since"))total+=Math.max(0,Math.min(now,focusEnd(clock))-Math.max(midnight,clock.optLong("since")/1000));
                    time.setText(duration(total));
                    if(time.isAttachedToWindow()&&!clock.isNull("since"))time.postDelayed(this,1000);
                }
            };
            time.post(tick);
        }
        TextView open=p.primary(clock==null?"책장에서 공부 시작":"Focus 타이머 보기",()->p.go(1));
        open.setPadding(p.dp(16),0,p.dp(16),0);card.addView(open,-2,-2);
    }
    private static JSONArray array(JSONObject obj,String key){
        JSONArray a=obj.optJSONArray(key);
        return a==null?new JSONArray():a;
    }
    private static String uuid(){return UUID.randomUUID().toString().toUpperCase(Locale.ROOT);}
    private static String book(JSONObject pr){
        JSONObject b=pr.optJSONObject("book");
        return b==null?"":b.optString("id");
    }
    private static String name(JSONObject pr){
        if(pr==null)return "일반 집중";
        JSONObject b=pr.optJSONObject("book");
        return b==null?pr.optString("title"):b.optString("title");
    }
    private static String duration(long s){
        return String.format(Locale.ROOT,"%02d:%02d:%02d",s/3600,s/60%60,s%60);
    }
    private static String number(double n){return String.format(Locale.ROOT,"%.2f",n).replaceFirst("\\.?0+$","");}
    private void attempt(Action a){
        try{a.run();}catch(Exception e){p.toast(e.getMessage()==null?"저장하지 못했습니다.":e.getMessage());}
    }
    private void button(LinearLayout box,String title,Action action){
        box.addView(p.button(title,()->attempt(action)));
    }
    private LinearLayout form(){
        LinearLayout box=new LinearLayout(p);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setPadding(p.dp(20),p.dp(12),p.dp(20),p.dp(12));
        return box;
    }
    private void dialog(String title,LinearLayout box,Action save){
        ScrollView scroll=new ScrollView(p);
        scroll.addView(box);
        AlertDialog d=new AlertDialog.Builder(p).setTitle(title).setView(scroll)
            .setNegativeButton("취소",null).setPositiveButton("확인",null).show();
        d.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v->attempt(()->{
            save.run();d.dismiss();
        }));
    }
    private EditText input(LinearLayout box,String title,String value,boolean numeric){
        box.addView(p.label(title,14,false));
        EditText t=p.input(title,value);
        if(numeric)t.setInputType(InputType.TYPE_CLASS_NUMBER|InputType.TYPE_NUMBER_FLAG_DECIMAL);
        box.addView(t);return t;
    }
    private double value(EditText t,double min,double max) throws Exception {
        try{
            double n=Double.parseDouble(t.getText().toString().trim().replace(',','.'));
            if(n>=min&&n<=max)return n;
        }catch(NumberFormatException ignored){}
        throw new Exception(number(min)+"~"+number(max)+" 사이의 값을 입력하세요.");
    }
    private Spinner choose(LinearLayout box,List<String> choices){
        Spinner spin=new Spinner(p);
        spin.setAdapter(new ArrayAdapter<String>(p,android.R.layout.simple_spinner_dropdown_item,choices));
        spin.setMinimumHeight(p.dp(48));
        box.addView(spin);return spin;
    }
    private Spinner projectPicker(LinearLayout box,String first){
        List<String> titles=new ArrayList<>();titles.add(first);
        for(int i=0;i<projects.length();i++)titles.add(projects.optJSONObject(i).optString("title"));
        return choose(box,titles);
    }
    private JSONObject context(JSONObject pr) throws Exception {
        JSONObject obj=new JSONObject();
        if(pr!=null)obj.put("project",pr.getString("id")).put("book",book(pr));
        return obj;
    }

    private Spinner intervals,events;
    private final List<String> eventIds=new ArrayList<>();
    static long focusEnd(JSONObject clock){
        long minutes=clock.optLong("interval");
        if((minutes!=25&&minutes!=50)||clock.isNull("since"))return Long.MAX_VALUE;
        return clock.optLong("since")/1000+Math.max(0,minutes*60-clock.optLong("elapsed")+clock.optLong("round"));
    }
    static long restRemaining(JSONObject clock,long now){
        long end=focusEnd(clock);
        return end==Long.MAX_VALUE?0:Math.max(0,end+clock.optLong("interval")*12-now);
    }
    private void focus() throws Exception {
        JSONObject clock=p.local.optJSONObject("clock");
        LinearLayout card=p.card();
        card.addView(p.label(clock==null?"집중 타이머":clock.optString("title","집중 기록"),18,true));
        TextView phase=p.label("",15,true);
        if(clock==null){
            intervals=choose(card,Arrays.asList("일반 타이머","25분 집중 · 5분 휴식","50분 집중 · 10분 휴식"));
            intervals.setSelection(p.prefs.getInt("interval",0));
        }else card.addView(phase);
        TextView timer=p.label("",38,true);
        timer.setGravity(Gravity.CENTER);timer.setTextColor(p.green);card.addView(timer);
        boolean running=clock!=null&&!clock.isNull("since");
        TextView pause=p.button(running?"일시정지":"계속하기",()->attempt(()->updateClock(clock,false)));
        Runnable tick=new Runnable(){
            @Override public void run(){
                long seconds=clock==null?0:clock.optLong("elapsed");
                long now=System.currentTimeMillis()/1000;
                if(running)seconds+=Math.max(0,Math.min(now,focusEnd(clock))-clock.optLong("since")/1000);
                if(clock!=null){
                    long minutes=clock.optLong("interval");
                    phase.setText(running?"집중 중":"일시정지");
                    if(minutes>0){
                        if(running&&now>=focusEnd(clock)){
                            seconds=restRemaining(clock,now);
                            phase.setText(seconds>0?"휴식 중":"휴식 완료");pause.setText("다음 집중 시작");
                        }else seconds=Math.max(0,minutes*60-seconds+clock.optLong("round"));
                    }
                }else if(intervals.getSelectedItemPosition()>0)seconds=intervals.getSelectedItemPosition()*1500L;
                timer.setText(duration(seconds));
                if(running&&timer.isAttachedToWindow())timer.postDelayed(this,1000);
            }
        };
        tick.run();if(running&&!timer.isAttachedToWindow())timer.post(tick);
        if(clock==null)intervals.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener(){
            public void onItemSelected(AdapterView<?> a,View v,int n,long id){p.prefs.edit().putInt("interval",n).apply();tick.run();}
            public void onNothingSelected(AdapterView<?> a){}
        });
        Spinner picker=projectPicker(card,"일반 집중");
        List<String> titles=new ArrayList<>();titles.add("일정 연결 안 함");eventIds.add("");
        JSONArray entries=p.projection.getJSONArray("items");
        for(int i=0;i<entries.length();i++){
            JSONObject e=entries.getJSONObject(i);
            titles.add(e.optString("title")+" · "+e.optString("startDay","미정"));eventIds.add(e.getString("id"));
        }
        events=choose(card,titles);
        if(clock!=null){events.setSelection(Math.max(0,eventIds.indexOf(clock.optString("item"))));events.setEnabled(false);}
        if(clock==null)card.addView(p.primary("집중 시작",()->attempt(()->start(projects.optJSONObject(picker.getSelectedItemPosition()-1)))));
        else{
            for(int i=0;i<projects.length();i++)if(projects.getJSONObject(i).optString("id").equals(clock.optString("project")))picker.setSelection(i+1);
            picker.setEnabled(false);
            card.addView(pause);
            card.addView(p.primary("종료 및 저장",()->attempt(()->updateClock(clock,true))));
            button(card,"타이머 삭제",()->new AlertDialog.Builder(p).setMessage("진행 중인 공부 시간을 버릴까요?")
                .setNegativeButton("취소",null).setPositiveButton("버리기",(d,i)->attempt(()->{
                    if(p.local.optJSONObject("clock")!=clock)return;
                    JSONArray ids=array(p.local,"discarded");
                    if(!clock.isNull("id"))ids.put(clock.getString("id"));
                    p.local.put("discarded",ids).put("clock",JSONObject.NULL);p.persist();
                })).show());
        }
        button(card,"시간 직접 기록",()->{
            LinearLayout box=form();
            Spinner project=projectPicker(box,"일반 집중");project.setSelection(picker.getSelectedItemPosition());
            Spinner event=choose(box,titles);event.setSelection(events.getSelectedItemPosition());
            TextView date=p.calendar.dateButton(LocalDate.now());box.addView(date);
            EditText mins=input(box,"공부 시간 (분)","25",true);
            dialog("집중 기록",box,()->{
                double n=value(mins,1,1440);
                if(n!=Math.floor(n))throw new Exception("분 단위 정수를 입력하세요.");
                LocalDate day=LocalDate.parse(date.getText());
                if(day.isAfter(LocalDate.now()))throw new Exception("미래 기록은 저장할 수 없습니다.");
                JSONObject op=context(projects.optJSONObject(project.getSelectedItemPosition()-1));
                int idx=event.getSelectedItemPosition();if(idx>0)op.put("item",eventIds.get(idx));
                p.enqueue(op.put("action","focus").put("seconds",(long)n*60)
                    .put("time",day.atTime(LocalTime.now()).atZone(ZoneId.systemDefault()).toEpochSecond()));
            });
        });
        if(clock!=null)return;
        LinearLayout shelf=p.card();shelf.addView(p.label("책장에서 공부 시작",18,true));
        for(int i=0;i<projects.length();i++){
            JSONObject pr=projects.getJSONObject(i);
            if("Study".equals(pr.optString("kind"))){
                LinearLayout row=p.row();shelf.addView(row);
                TextView name=p.label(name(pr),16,true);p.icon(name,R.drawable.ic_books,false);p.weight(row,name);
                row.addView(p.primary("공부 시작",()->attempt(()->start(pr))));
            }
        }
        if(shelf.getChildCount()==1)shelf.addView(p.label("첫 책을 추가해 보세요.",14,false));
        button(shelf,"교재 검색",this::catalog);
        if(advanced||!snapshot.has("pair"))button(shelf,"직접 입력",()->edit("project",null));
    }
    private void start(JSONObject project) throws Exception {
        if(!p.local.isNull("clock"))return;
        JSONObject clock=context(project).put("id",uuid()).put("title",name(project)).put("since",System.currentTimeMillis())
            .put("elapsed",0).put("parts",new JSONArray());
        clock.put("interval",intervals.getSelectedItemPosition()*25);
        if(events.getSelectedItemPosition()>0)clock.put("item",eventIds.get(events.getSelectedItemPosition()));
        p.local.put("clock",clock);p.persist();
    }
    private void updateClock(JSONObject original,boolean finish) throws Exception {
        if(p.local.optJSONObject("clock")!=original)return;
        JSONObject c=new JSONObject(original.toString());
        String id=c.isNull("id")?uuid():c.getString("id");
        JSONObject receipts=p.snapshot().optJSONObject("receipts");
        if(receipts!=null&&receipts.has(id))throw new Exception("이미 처리된 타이머입니다.");
        JSONArray queued=array(p.local,"ops");
        for(int i=0;i<queued.length();i++)if(id.equals(queued.getJSONObject(i).optString("id")))throw new Exception("이미 저장한 타이머입니다.");
        JSONArray parts=c.getJSONArray("parts");
        long now=System.currentTimeMillis();
        if(!c.isNull("since")){
            long t=c.getLong("since")/1000,end=focusEnd(c),stop=Math.min(end,now/1000);
            if(t>stop||stop-t>604800)throw new Exception("기기 시간을 확인하고 필요한 시간을 직접 기록하세요.");
            while(t<stop){
                ZoneId zone=ZoneId.systemDefault();
                long midnight=Instant.ofEpochSecond(t).atZone(zone).toLocalDate().plusDays(1).atStartOfDay(zone).toEpochSecond();
                long next=Math.min(stop,Math.min(midnight,t+86400));
                parts.put(new JSONObject().put("time",t).put("seconds",next-t));
                c.put("elapsed",c.optLong("elapsed")+next-t);t=next;
            }
            c.put("since",JSONObject.NULL);
            if(!finish&&stop==end)c.put("round",c.optLong("elapsed")).put("since",now);
        }else if(!finish)c.put("since",now);
        if(parts.length()>1000)throw new Exception("구간이 너무 많습니다. 수동으로 기록하세요.");
        if(finish){
            if(parts.length()==0)throw new Exception("1초 이상 기록하세요.");
            if(parts.length()+queued.length()>1000)throw new Exception("먼저 Mac과 동기화하세요.");
            // Commit all midnight/pause segments and timer removal in one transaction.
            JSONArray result=new JSONArray(queued.toString());
            for(int i=0;i<parts.length();i++){
                JSONObject op=parts.getJSONObject(i).put("action","focus").put("id",i==0?id:uuid());
                if(!c.isNull("item")&&p.calendar.find(c.optString("item"))!=null)op.put("item",c.optString("item"));
                if(!c.isNull("project"))op.put("project",c.getString("project"));
                if(!c.isNull("book"))op.put("book",c.getString("book"));
                result.put(op);
            }
            p.local.put("ops",result).put("clock",JSONObject.NULL);
        }else p.local.put("clock",c);
        p.persist();
    }
    private void edit(String action,JSONObject old){
        boolean project=action.equals("project");
        LinearLayout box=form();
        EditText title=input(box,"이름",old==null?"":old.optString("title"),false);
        double previous=old==null?0:old.optDouble(project?"weekly":"target");
        EditText hours=input(box,project?"주간 목표 시간":"목표 시간",old==null?(project?"0":"3"):Double.toString(previous),true);
        CheckBox research=p.checkbox();research.setText("연구 프로젝트");
        if(project&&old==null)box.addView(research);
        Spinner picker=action.equals("goal")?projectPicker(box,"전체 프로젝트"):null;
        dialog((project?"프로젝트":"집중 목표")+(old==null?" 추가":" 수정"),box,()->{
            String name=title.getText().toString().trim();
            if(name.isEmpty()||name.length()>500)throw new Exception("이름을 1~500자로 입력하세요.");
            JSONObject op=new JSONObject().put("action",action).put("title",name)
                .put("hours",value(hours,project?0:0.01,project?168:100000));
            if(old!=null)op.put("item",old.getString("id")).put("payload",old.getString("title")).put("seconds",previous);
            if(picker!=null){
                op.put("time",System.currentTimeMillis()/1000);
                if(picker.getSelectedItemPosition()>0)op.put("project",projects.getJSONObject(picker.getSelectedItemPosition()-1).getString("id"));
            }
            if(project)op.put("marked",research.isChecked());
            p.enqueue(op);
        });
    }
    private boolean pending(JSONObject item){
        for(int i=0;i<ops.length();i++)if(item.optString("id").equals(ops.optJSONObject(i).optString("item")))return true;
        return false;
    }
    private void progress(LinearLayout box,double current,double total){
        ProgressBar bar=new ProgressBar(p,null,android.R.attr.progressBarStyleHorizontal);
        bar.setProgressTintList(ColorStateList.valueOf(p.green));bar.setMax(1000);
        bar.setProgress(total>0?(int)Math.min(1000,current*1000/total):0);box.addView(bar);
    }
    private CheckBox option(LinearLayout box,String name,boolean checked){
        CheckBox check=p.checkbox();check.setText(name);check.setChecked(checked);box.addView(check);return check;
    }
    private void goalEditor(JSONObject old,boolean checklist)throws Exception{
        LinearLayout form=form();
        EditText title=input(form,"목표 이름",old==null?"":old.optString("title"),false);
        EditText hours=checklist?null:input(form,"목표 시간",old==null?"3":number(old.optDouble("target",3)),true);
        Spinner project=checklist?null:projectPicker(form,"전체 프로젝트");
        if(project!=null&&old!=null)for(int i=0;i<projects.length();i++)
            if(projects.getJSONObject(i).getString("id").equals(old.optString("project")))project.setSelection(i+1);
        form.addView(p.label("집계 시작일",14,true));
        TextView start=p.calendar.dateButton(old==null?LocalDate.now():LocalDate.parse(old.getString("start")));form.addView(start);
        CheckBox limited=option(form,"마감일 지정",old!=null&&old.has("due"));
        TextView due=p.calendar.dateButton(limited.isChecked()?LocalDate.parse(old.optString("due")):LocalDate.now().plusDays(30));
        form.addView(due);due.setVisibility(limited.isChecked()?View.VISIBLE:View.GONE);
        limited.setOnCheckedChangeListener((b,on)->due.setVisibility(on?View.VISIBLE:View.GONE));
        Set<String> steps=new LinkedHashSet<>();
        if(checklist){
            JSONArray selected=old==null?new JSONArray():array(old,"steps");
            for(int i=0;i<selected.length();i++)steps.add(selected.getString(i));
            JSONArray entries=p.projection.getJSONArray("items");
            if(entries.length()==0)throw new Exception("먼저 일정이나 할 일을 추가하세요.");
            String[] labels=new String[entries.length()];boolean[] flags=new boolean[labels.length];
            for(int i=0;i<labels.length;i++){
                JSONObject item=entries.getJSONObject(i);labels[i]=item.optString("title")+" · "+item.optString("startDay","미정");
                flags[i]=steps.contains(item.getString("id"));
            }
            TextView select=p.button("항목 선택 · "+steps.size(),()->{});form.addView(select);
            select.setOnClickListener(v->new AlertDialog.Builder(p).setTitle("일정과 할 일")
                .setMultiChoiceItems(labels,flags,(d,i,on)->{
                    String id=entries.optJSONObject(i).optString("id");
                    if(on)steps.add(id);else steps.remove(id);select.setText("항목 선택 · "+steps.size());
                }).setPositiveButton("완료",null).show());
        }
        dialog(checklist?"체크리스트 목표":"집중 목표",form,()->{
            String name=title.getText().toString().trim();
            if(name.isEmpty()||name.length()>500)throw new Exception("이름을 확인하세요.");
            JSONObject d=new JSONObject().put("start",start.getText().toString());
            JSONObject op=new JSONObject().put("action","goalPlan").put("title",name);
            if(limited.isChecked()){
                if(LocalDate.parse(due.getText()).isBefore(LocalDate.parse(start.getText())))throw new Exception("마감일을 확인하세요.");
                d.put("due",due.getText().toString());
            }
            if(old!=null){op.put("item",old.getString("id"));d.put("stamp",old.getString("planStamp"));}
            if(checklist){
                if(steps.isEmpty()||steps.size()>500)throw new Exception("항목을 1~500개 선택하세요.");
                d.put("steps",new JSONArray(steps));
            }else{
                op.put("hours",value(hours,.01,100000));int i=project.getSelectedItemPosition();
                if(i>0)op.put("project",projects.getJSONObject(i-1).getString("id"));
            }
            p.enqueue(op.put("payload",d.toString()));
        });
    }
    private void sharedNotes(JSONObject pr)throws Exception{
        LinearLayout form=form();JSONArray old=pr.getJSONArray("sharedNotes");
        String[] labels={"목표","메모","현재 진도","주간 목표","미해결 문제","아이디어","연구 상태","논문·투고 상태"};
        EditText[] inputs=new EditText[old.length()];
        form.addView(p.label("Mac과 동기화 폴더에 공유합니다. 개인 메모는 별도로 보관됩니다.",13,false));
        for(int i=0;i<old.length();i++){
            inputs[i]=input(form,labels[i],old.getString(i),false);
            inputs[i].setSingleLine(false);inputs[i].setMaxLines(8);
            inputs[i].setEnabled(!pr.optBoolean("notesPending"));
        }
        dialog("공유 노트 · "+pr.optString("title"),form,()->{
            JSONArray values=new JSONArray();
            for(EditText input:inputs){
                String value=input.getText().toString();
                if(value.getBytes(java.nio.charset.StandardCharsets.UTF_8).length>100000)throw new Exception("항목별 100 KB까지 저장할 수 있습니다.");
                values.put(value);
            }
            if(!pr.optBoolean("notesPending")&&!old.toString().equals(values.toString()))p.enqueue(Sync.noteEdit(pr,values));
        });
    }
    private void projectDetails(JSONObject pr)throws Exception{
        String id=pr.getString("id");LinearLayout form=form();
        boolean shared=pr.has("planStamp")&&!pr.optBoolean("pending");
        EditText estimate=shared?input(form,"예상 총 시간",number(pr.optDouble("estimate",0)),true):null;
        CheckBox limited=shared?option(form,"마감일 지정",pr.has("due")):null;
        TextView due=p.calendar.dateButton(pr.has("due")?LocalDate.parse(pr.getString("due")):LocalDate.now().plusDays(30));
        if(shared){
            form.addView(due);due.setVisibility(limited.isChecked()?View.VISIBLE:View.GONE);
            limited.setOnCheckedChangeListener((b,on)->due.setVisibility(on?View.VISIBLE:View.GONE));
        }
        CheckBox detach=shared&&pr.has("book")?option(form,"교재 연결 해제 · 기존 진도 유지",false):null;
        JSONObject all=p.local.optJSONObject("projectNotes");
        JSONObject prev=all==null?null:all.optJSONObject(id);
        String[] fields="Study".equals(pr.optString("kind"))?new String[]{"목표","메모"}:
            new String[]{"목표","현재 진도","주간 목표","미해결 문제","아이디어","연구 상태","논문·투고 상태","메모"};
        EditText[] values=new EditText[fields.length];
        form.addView(p.label("아래 내용은 이 기기와 세션 백업에만 저장됩니다.",13,false));
        for(int i=0;i<fields.length;i++){
            values[i]=input(form,fields[i],prev==null?"":prev.optString(fields[i]),false);
            values[i].setSingleLine(false);values[i].setMaxLines(5);
        }
        dialog(pr.optString("title"),form,()->{
            JSONObject op=null;
            if(shared){
                boolean unlink=detach!=null&&detach.isChecked();double hours=value(estimate,0,1000000);
                JSONObject clock=p.local.optJSONObject("clock");
                if(unlink&&clock!=null&&id.equals(clock.optString("project")))throw new Exception("먼저 집중 기록을 저장하세요.");
                String date=limited.isChecked()?due.getText().toString():"";
                if(unlink||hours!=pr.optDouble("estimate",0)||!date.equals(pr.optString("due"))){
                    JSONObject d=new JSONObject().put("estimate",hours).put("stamp",pr.getString("planStamp")).put("detach",unlink);
                    if(!date.isEmpty())d.put("due",date);
                    op=new JSONObject().put("action","projectPlan").put("item",id).put("payload",d.toString());
                }
            }
            if(op!=null&&p.local.getJSONArray("ops").length()>=1000)throw new Exception("먼저 동기화하세요.");
            JSONObject notes=new JSONObject();
            for(int i=0;i<fields.length;i++)notes.put(fields[i],values[i].getText().toString());
            JSONObject map=p.local.optJSONObject("projectNotes");if(map==null)map=new JSONObject();
            p.local.put("projectNotes",map.put(id,notes));
            if(op==null)p.persist();else p.enqueue(op);
        });
    }
    private void goals(boolean projectPage) throws Exception {
        LinearLayout top=p.card();
        boolean modern=snapshot.optInt("mobileVersion")>=16;
        int filter=p.prefs.getInt("projectFilter",0);
        if(!projectPage){
            if(modern||!p.paired()){
                button(top,"＋ 집중 목표 추가",()->goalEditor(null,false));
                button(top,"＋ 체크리스트 목표",()->goalEditor(null,true));
            }else{
                button(top,"＋ 집중 목표 추가",()->edit("goal",null));
                top.addView(p.label("체크리스트는 Mac 2.9.1 이상에서 연동됩니다.",13,false));
            }
        }
        else{
        if(advanced||!snapshot.has("pair"))button(top,"프로젝트 추가",()->edit("project",null));
        button(top,"교재 검색 및 연결",this::catalog);
        LinearLayout modes=p.row();top.addView(modes);p.segmented(modes);
        for(int i=0;i<3;i++){int n=i;p.weight(modes,p.segment(new String[]{"전체","학습","연구"}[n],filter==n,()->{
            p.prefs.edit().putInt("projectFilter",n).apply();p.render();
        }));}
        }
        for(int i=0;!projectPage&&i<goals.length();i++){
            JSONObject g=goals.getJSONObject(i);
            LinearLayout box=p.card();box.addView(p.label(g.optString("title"),17,true));
            boolean focus="Focus time".equals(g.optString("metric"));
            double current=g.optDouble("current",0),target=g.optDouble("target",0);
            if(g.has("due"))box.addView(p.label("마감 · "+g.optString("due"),14,false));
            if(!focus&&g.has("steps")){
                JSONArray steps=g.getJSONArray("steps");current=0;target=steps.length();
                for(int j=0;j<steps.length();j++){
                    JSONObject item=p.calendar.find(steps.getString(j));if(item==null)continue;
                    boolean done="Completed".equals(item.optString("status"));if(done)current++;
                    CheckBox check=option(box,item.optString("title"),done);
                    check.setEnabled(p.calendar.editable(item)&&!"Cancelled".equals(item.optString("status")));
                    check.setOnClickListener(v->attempt(()->p.enqueue(new JSONObject().put("action",done?"reopen":"complete")
                        .put("item",item.getString("id")).put("before",item.getString("status")))));
                }
            }
            box.addView(p.label(number(current)+" / "+number(target)+(focus?"시간":"개"),15,false));
            progress(box,current,target);
            if(g.optBoolean("pending"))box.addView(p.label("Mac 확인 대기",13,false));
            else if(g.has("planStamp")){
                button(box,"목표 수정",()->goalEditor(g,!focus));
                button(box,"목표 삭제",()->new AlertDialog.Builder(p).setTitle("목표만 삭제할까요?")
                    .setMessage("연결된 일정과 집중 기록은 유지됩니다.").setNegativeButton("취소",null)
                    .setPositiveButton("삭제",(d,n)->attempt(()->p.enqueue(new JSONObject().put("action","removeGoal")
                        .put("item",g.getString("id")).put("payload",new JSONObject().put("stamp",g.getString("planStamp")).toString())))).show());
            }
            else if(advanced&&focus&&!pending(g))button(box,"목표 수정",()->edit("target",g));
        }
        if(!projectPage){
            if(goals.length()==0)top.addView(p.label("첫 집중 목표를 설정해 보세요.",15,false));
            return;
        }
        for(int i=0;i<projects.length();i++){
            JSONObject pr=projects.getJSONObject(i);
            if(filter!=0&&filter!=("Study".equals(pr.optString("kind"))?1:2))continue;
            LinearLayout box=p.card();box.addView(p.label(pr.optString("title"),18,true));
            if(pr.has("due"))box.addView(p.label("마감 · "+pr.optString("due"),14,false));
            button(box,"프로젝트 상세 · 개인 메모",()->projectDetails(pr));
            if(pr.has("sharedNotes")&&pr.has("notesToken"))
                button(box,pr.optBoolean("notesPending")?"공유 노트 · 전송 대기":"Mac 공유 노트",()->sharedNotes(pr));
            if(pr.has("book"))box.addView(p.label(name(pr),15,false));
            box.addView(p.label(("Study".equals(pr.optString("kind"))?"학습":"연구")+" · 주간 목표 "+number(pr.optDouble("weekly",0))+"시간",14,false));
            if(pr.optBoolean("pending"))box.addView(p.label("Mac 확인 대기",13,false));
            else if(advanced&&!pending(pr))button(box,"프로젝트 수정",()->edit("project",pr));
            int baseline=pr.optInt("baseline"),last=pr.optInt("chapters"),target=pr.optInt("target");
            if(last<=baseline||last>1000)continue;
            Set<Integer> done=new HashSet<>();
            JSONArray saved=array(pr,"done");
            for(int j=0;j<saved.length();j++)done.add(saved.getInt(j));
            for(int j=0;j<ops.length();j++){
                JSONObject op=ops.getJSONObject(j);
                if("chapter".equals(op.optString("action"))&&pr.optString("id").equals(op.optString("project"))
                    &&(op.isNull("book")||book(pr).equals(op.optString("book")))){
                    if(op.optBoolean("marked"))done.add(op.getInt("chapter"));else done.remove(op.getInt("chapter"));
                }
            }
            JSONArray titles=array(pr,"chapterTitles"),labels=array(pr,"chapterLabels");
            ArrayList<String> choices=new ArrayList<>();int completed=0;
            for(int n=baseline+1;n<=last;n++){
                if(n<=target&&done.contains(n))completed++;
                choices.add((done.contains(n)?"✓ ":"")+labels.optString(n-1,String.valueOf(n))+". "+titles.optString(n-1,""));
            }
            box.addView(p.label("진도 "+completed+" / "+(target-baseline)+"장",15,true));progress(box,completed,target-baseline);
            button(box,"장별 완료 · 재개",()->new AlertDialog.Builder(p).setTitle(name(pr))
                .setItems(choices.toArray(new String[0]),(d,j)->attempt(()->{
                    int n=baseline+j+1;
                    p.enqueue(context(pr).put("action","chapter").put("chapter",n).put("marked",!done.contains(n)));
                })).show());
        }
    }

    private String chapter(JSONArray stages,int index){
        JSONObject obj=stages.optJSONObject(index);
        if(obj!=null)return obj.optString("label",String.valueOf(index+1))+". "+obj.optString("title");
        JSONArray pair=stages.optJSONArray(index);
        return pair==null?String.valueOf(index+1):pair.optString(0)+". "+pair.optString(1);
    }
    private void catalog() throws Exception {
        JSONObject catalog;
        try(InputStream in=p.getAssets().open("catalog.json");ByteArrayOutputStream out=new ByteArrayOutputStream()){
            byte[] buf=new byte[8192];int count;
            while((count=in.read(buf))!=-1)out.write(buf,0,count);
            catalog=new JSONObject(out.toString("UTF-8"));
        }
        JSONArray books=catalog.getJSONArray("books"),categories=array(catalog,"categories");
        List<String> fields=new ArrayList<>();fields.add("모든 분야");
        for(int i=0;i<categories.length();i++)fields.add(categories.getJSONObject(i).optString("ko"));
        LinearLayout box=form();
        EditText query=input(box,"교재명, 저자 또는 장 제목","",false);
        Spinner field=choose(box,fields);
        dialog("교재 검색",box,()->{
            String[] terms=query.getText().toString().trim().toLowerCase(Locale.ROOT).split("\\s+");
            List<JSONObject> results=new ArrayList<>();List<String> lines=new ArrayList<>();
            int selected=field.getSelectedItemPosition();
            for(int i=0;i<books.length();i++){
                JSONObject b=books.getJSONObject(i);
                if(selected>0&&!array(b,"categories").toString().contains(JSONObject.quote(categories.getJSONObject(selected-1).getString("key"))))continue;
                String label=b.optString("title")+" · "+b.optString("author")+" "+b.optString("edition");
                JSONArray stages=array(b,"stages");if(stages.length()==0)continue;
                StringBuilder text=new StringBuilder(label);
                for(int j=0;j<stages.length();j++)text.append(' ').append(chapter(stages,j));
                String index=text.toString().toLowerCase(Locale.ROOT);
                boolean match=true;
                for(String term:terms)if(!index.contains(term)){match=false;break;}
                if(match){results.add(b);lines.add(label);}
            }
            if(lines.isEmpty())throw new Exception("해당하는 교재가 없습니다.");
            new AlertDialog.Builder(p).setTitle("교재 "+lines.size()+"권").setItems(lines.toArray(new String[0]),
                (d,j)->attempt(()->link(results.get(j)))).show();
        });
    }
    private void link(JSONObject b) throws Exception {
        LinearLayout box=form();
        List<String> names=new ArrayList<>(),ids=new ArrayList<>();
        names.add("새 학습 프로젝트");ids.add("");
        for(int i=0;i<projects.length();i++){
            JSONObject pr=projects.getJSONObject(i);
            if("Study".equals(pr.optString("kind"))&&(book(pr).isEmpty()||book(pr).equals(b.optString("id")))){
                names.add(pr.optString("title"));ids.add(pr.getString("id"));
            }
        }
        Spinner project=choose(box,names);
        List<String> chapters=new ArrayList<>();JSONArray stages=b.getJSONArray("stages");
        for(int i=0;i<stages.length();i++)chapters.add(chapter(stages,i));
        box.addView(p.label("시작 장",14,true));Spinner first=choose(box,chapters);
        box.addView(p.label("마지막 장",14,true));Spinner last=choose(box,chapters);last.setSelection(stages.length()-1);
        CheckBox finished=p.checkbox();finished.setText("이전 장은 완료함");finished.setChecked(true);box.addView(finished);
        dialog(b.optString("title"),box,()->{
            int from=first.getSelectedItemPosition()+1,to=last.getSelectedItemPosition()+1;
            if(from>to)throw new Exception("마지막 장을 확인하세요.");
            JSONObject op=new JSONObject().put("action","link").put("title",b.getString("title"))
                .put("book",b.getString("id")).put("stages",stages.length()).put("from",from)
                .put("through",to).put("finished",from>1&&finished.isChecked());
            int i=project.getSelectedItemPosition();
            if(i>0){
                JSONObject active=p.local.optJSONObject("clock");
                if(active!=null&&ids.get(i).equals(active.optString("project"))&&!b.getString("id").equals(active.optString("book")))
                    throw new Exception("교재를 바꾸기 전에 이 프로젝트의 집중 기록을 종료하고 저장하세요.");
                op.put("project",ids.get(i));
            }
            p.enqueue(op);
        });
    }
    static long sum(JSONObject days,LocalDate from,LocalDate until){
        long total=0;
        if(days!=null)for(LocalDate d=from;d.isBefore(until);d=d.plusDays(1))total+=days.optLong(d.toString());
        return total;
    }
    private void periods()throws Exception{
        LocalDate today=LocalDate.now(),date=p.statsDay==null?today:p.statsDay;
        LocalDate asOf=LocalDate.parse(snapshot.optString("asOf",today.toString()));
        LocalDate earliest=LocalDate.parse(snapshot.optString("historyStart",asOf.minusDays(p.paired()?29:119).toString()));
        boolean monday=p.prefs.getBoolean("monday",false);
        LocalDate week=date.minusDays((date.getDayOfWeek().getValue()+(monday?6:0))%7);
        LocalDate month=date.withDayOfMonth(1),end=month.plusMonths(1);
        LinearLayout box=p.card(),buttons=p.row();box.addView(buttons);
        p.weight(buttons,p.button("기준일  "+date,()->p.calendar.date(date,next->{
            if(next.isBefore(earliest)||next.isAfter(today)){p.toast(earliest+" ~ "+today+" 사이를 선택하세요.");return;}
            p.statsDay=next;p.render();
        })));
        buttons.addView(p.button("오늘",()->{p.statsDay=null;p.render();}));
        if(p.paired())box.addView(p.label("Mac 집계 "+earliest+" ~ "+asOf+" · 전송 대기 기록 포함",12,false));
        if(week.isBefore(earliest)||month.isBefore(earliest))box.addView(p.label("조회 범위에 있는 날짜만 합산했습니다.",13,false));
        JSONObject daily=snapshot.optJSONObject("dailySeconds"),cats=snapshot.optJSONObject("categoryDays");
        Map<String,Long> projectTime=new LinkedHashMap<>(),categoryTime=new LinkedHashMap<>();
        long weekly=sum(daily,week,week.plusDays(7)),monthly=sum(daily,month,end);
        if(cats!=null)for(Iterator<String> keys=cats.keys();keys.hasNext();){
            String key=keys.next();categoryTime.put(key,sum(cats.optJSONObject(key),month,end));
        }
        for(int i=0;i<projects.length();i++){
            JSONObject pr=projects.getJSONObject(i);projectTime.put(pr.getString("id"),sum(pr.optJSONObject("daily"),month,end));
        }
        ZoneId zone;
        try{zone=ZoneId.of(snapshot.optString("zone"));}catch(DateTimeException e){zone=ZoneId.systemDefault();}
        for(int i=0;i<ops.length();i++){
            JSONObject op=ops.getJSONObject(i);if(!"focus".equals(op.optString("action")))continue;
            LocalDate when=Instant.ofEpochSecond(op.getLong("time")).atZone(zone).toLocalDate();
            long seconds=op.getLong("seconds");
            if(!when.isBefore(week)&&when.isBefore(week.plusDays(7)))weekly+=seconds;
            if(when.isBefore(month)||!when.isBefore(end))continue;
            monthly+=seconds;
            String id=op.optString("project");
            projectTime.put(id,projectTime.getOrDefault(id,0L)+seconds);
            JSONObject item=p.calendar.find(op.optString("item"));
            String cat=item==null?"Other":item.optString("category","Other");
            categoryTime.put(cat,categoryTime.getOrDefault(cat,0L)+seconds);
        }
        box.addView(p.label(week.toString().substring(5)+" 시작 주   "+duration(weekly),17,true));
        box.addView(p.label(month.getMonthValue()+"월 합계   "+duration(monthly),17,true));
        if(p.paired()&&cats==null){box.addView(p.label("분류별 집계는 Mac 2.9.2에서 동기화하세요.",13,false));return;}
        for(String key:categoryTime.keySet()){
            long value=categoryTime.get(key);if(value<=0)continue;
            int i=Arrays.asList(CalendarScreen.CATEGORIES).indexOf(key);
            box.addView(p.label((i<0?"미분류":CalendarScreen.NAMES[i])+"   "+duration(value),14,false));
            progress(box,value,monthly);
        }
        if(projects.length()>0)box.addView(p.label("월간 프로젝트별 집중 시간",16,true));
        for(int i=0;i<projects.length();i++){
            JSONObject pr=projects.getJSONObject(i);
            box.addView(p.label(pr.optString("title")+"   "+duration(projectTime.get(pr.getString("id"))),14,false));
            if(pr.has("forecast"))box.addView(p.label("완독 예상 "+pr.optString("forecast")+" · Mac 최근 14일 기준",13,false));
        }
    }
    private void stats() throws Exception {
        periods();
        LinearLayout card=p.card();
        LocalDate day=LocalDate.now();
        card.addView(p.label(day+" 기준 · 저장한 집중 시간",14,false));
        long total=0,high=1;
        for(int i=0;i<30;i++){
            long seconds=seconds(p,day.minusDays(i));
            total+=seconds;if(i<7)high=Math.max(high,seconds);
            if(i==0||i==6||i==29)card.addView(p.label((i==0?"오늘":"최근 "+(i+1)+"일")+"   "+duration(total),18,true));
        }
        int streak=0;
        while(streak<30&&seconds(p,day.minusDays(streak))>0)streak++;
        card.addView(p.label("오늘까지 연속 공부  "+streak+(streak==30?"일 이상":"일"),15,true));
        LinearLayout map=p.card();map.addView(p.label("최근 30일 · 학습 히트맵",17,true));
        LinearLayout week=null;
        long peak=1;for(int i=0;i<30;i++)peak=Math.max(peak,seconds(p,day.minusDays(i)));
        for(int i=0;i<30;i++){
            if(i%6==0){week=p.row();map.addView(week);}
            LocalDate date=day.minusDays(29-i);long value=seconds(p,date);
            TextView cell=p.button(""+date.getDayOfMonth(),()->p.toast(date+"  "+duration(value)));
            int tint=p.blend(p.paper,p.green,value==0?.06f:.25f+.75f*value/peak);
            cell.setBackground(p.rounded(tint,10));cell.setTextColor(android.graphics.Color.luminance(tint)>.25?0xff121212:0xffffffff);
            cell.setContentDescription(date+" "+duration(value));p.weight(week,cell);
        }
        LinearLayout metrics=p.card();metrics.addView(p.label("일정 완료율 · 최근 30일",17,true));
        Map<String,Integer> counts=new LinkedHashMap<>();int done=0,count=0;
        JSONArray entries=p.projection.getJSONArray("items");
        for(int i=0;i<entries.length();i++){
            JSONObject item=entries.getJSONObject(i);
            if(item.isNull("startDay")||"Cancelled".equals(item.optString("status")))continue;
            LocalDate start=LocalDate.parse(item.getString("startDay"));
            if(start.isBefore(day.minusDays(29))||start.isAfter(day))continue;
            count++;if("Completed".equals(item.optString("status")))done++;
            String key=p.calendar.category(item);counts.put(key,counts.getOrDefault(key,0)+1);
        }
        metrics.addView(p.label(done+" / "+count+"건 · 반복은 시작일 기준 한 건",14,false));progress(metrics,done,count);
        for(String name:counts.keySet())metrics.addView(p.label(name+"   "+counts.get(name)+"건",14,false));
        LinearLayout chart=p.card();
        chart.addView(p.label("최근 7일",18,true));
        for(int i=6;i>=0;i--){
            String date=day.minusDays(i).toString();long seconds=seconds(p,day.minusDays(i));
            chart.addView(p.label(date.substring(5)+"   "+duration(seconds),14,false));progress(chart,seconds,high);
        }
        if(projects.length()==0)return;
        LinearLayout breakdown=p.card();breakdown.addView(p.label("프로젝트별 · 최근 30일",18,true));
        List<JSONObject> rows=new ArrayList<>();
        for(int i=0;i<projects.length();i++)rows.add(projects.getJSONObject(i));
        rows.sort((a,b)->Long.compare(b.optLong("monthSeconds"),a.optLong("monthSeconds")));
        long maximum=Math.max(1,rows.get(0).optLong("monthSeconds"));
        for(JSONObject pr:rows){
            breakdown.addView(p.label(pr.optString("title")+"   "+duration(pr.optLong("monthSeconds",0)),15,false));
            progress(breakdown,pr.optLong("monthSeconds",0),maximum);
        }
    }
}
