package io.github.lunarjg.winterplanner;

import android.graphics.Color;
import android.view.*;
import android.widget.*;
import java.util.*;
import org.json.*;

/** Optional calendar fields, separate from private device notes. */
final class EventDetails {
    private static final String[] PRIORITIES={"Normal","High","Low"};
    final Planner p;
    final JSONObject source;
    final CheckBox task,countdown;
    final EditText note,hours;
    final Spinner priority,project;
    final List<String> ids=new ArrayList<>();
    Integer custom;
    EventDetails(Planner p,LinearLayout box,JSONObject source)throws Exception{
        this.p=p;this.source=source;
        task=check(box,"할 일로 관리",source.optBoolean("task"));
        countdown=check(box,"오늘 화면에 D-Day 표시",source.optBoolean("countdown"));
        String raw=source.optString("color");
        if(source.optBoolean("explicitColor")&&raw.matches("[0-9A-Fa-f]{6}"))custom=Color.parseColor("#"+raw);
        TextView pick=p.button("",()->{});box.addView(pick);
        Runnable refresh=()->{
            pick.setText(custom==null?"일정 색상 · 분류 기본색":"일정 색상 · "+Appearance.hex(custom));
            pick.setTextColor(custom==null?p.green:Appearance.display(custom,p.dark));
        };
        refresh.run();
        pick.setOnClickListener(v->p.appearance.choose("일정 색상",custom==null?p.calendar.color(source):custom,
            n->{custom=n;refresh.run();},()->{custom=null;refresh.run();}));
        priority=picker(box,"우선순위",Arrays.asList("보통","높음","낮음"),
            Math.max(0,Arrays.asList(PRIORITIES).indexOf(source.optString("priority"))));
        List<String> titles=new ArrayList<>();titles.add("연결하지 않음");ids.add("");
        JSONArray projects=new StudyQueue(p.snapshot(),p.local.getJSONArray("ops"),java.time.LocalDate.now()).projects;
        for(int i=0;i<projects.length();i++){
            JSONObject item=projects.getJSONObject(i);titles.add(item.getString("title"));ids.add(item.getString("id"));
        }
        project=picker(box,"프로젝트",titles,Math.max(0,ids.indexOf(source.optString("project"))));
        hours=p.input("예상 시간",source.optDouble("estimate",0)>0?source.optString("estimate"):"");
        hours.setInputType(android.text.InputType.TYPE_CLASS_NUMBER|android.text.InputType.TYPE_NUMBER_FLAG_DECIMAL);
        box.addView(hours);
        note=p.input("개인 메모 · 기기 및 세션 백업 전용",source.optString("deviceNote"));
        note.setSingleLine(false);note.setMaxLines(5);box.addView(note);
        if(p.paired()&&p.snapshot().optInt("mobileVersion")<16)
            box.addView(p.label("추가 속성을 Mac과 공유하려면 Mac 2.9.1 이상에서 동기화하세요.",13,false));
    }
    private CheckBox check(LinearLayout box,String title,boolean value){
        CheckBox c=new CheckBox(p);c.setText(title);c.setTextColor(p.ink);c.setChecked(value);box.addView(c);return c;
    }
    private Spinner picker(LinearLayout box,String title,List<String> labels,int index){
        box.addView(p.label(title,14,true));Spinner picker=new Spinner(p);
        picker.setAdapter(new ArrayAdapter<>(p,android.R.layout.simple_spinner_dropdown_item,labels));
        picker.setSelection(index);box.addView(picker);return picker;
    }
    JSONObject values(boolean editing,boolean dated,String repeat)throws Exception{
        String text=hours.getText().toString().trim().replace(',','.');
        double estimate;
        try{estimate=text.isEmpty()?0:Double.parseDouble(text);}catch(Exception e){estimate=-1;}
        if(!(estimate>=0&&estimate<=1000000))throw new Exception("예상 시간을 확인하세요.");
        if(note.length()>100000)throw new Exception("메모는 10만 자까지 저장됩니다.");
        JSONObject d=new JSONObject().put("task",task.isChecked()).put("countdown",dated&&repeat.equals("None")&&countdown.isChecked())
            .put("priority",PRIORITIES[priority.getSelectedItemPosition()]).put("estimate",estimate);
        if(editing&&source.has("detailStamp"))d.put("prior",source.getString("detailStamp"));
        if(custom!=null)d.put("color",Appearance.hex(custom).substring(1));
        if(project.getSelectedItemPosition()>0)d.put("project",ids.get(project.getSelectedItemPosition()));
        return d;
    }
}
