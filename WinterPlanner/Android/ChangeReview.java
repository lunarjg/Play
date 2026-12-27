package io.github.lunarjg.winterplanner;

import android.app.AlertDialog;
import android.widget.*;
import java.time.*;
import java.time.format.DateTimeFormatter;
import java.util.*;
import org.json.*;

/** A rejected edit is immutable. Recovery always opens a new, independently saved draft. */
final class ChangeReview {
    private final Planner p;
    ChangeReview(Planner planner){p=planner;}

    static String state(JSONObject local,String id){
        JSONObject states=local.optJSONObject("reviewedChanges");
        return states==null?"":states.optString(id);
    }
    static void mark(JSONObject local,String id,String state)throws JSONException{
        JSONObject states=local.optJSONObject("reviewedChanges");
        if(states==null)states=new JSONObject();
        local.put("reviewedChanges",states.put(id,state));
    }
    static int unread(JSONObject local){
        JSONArray list=local.optJSONArray("rejected");int n=0;
        if(list!=null)for(int i=0;i<list.length();i++){
            JSONObject row=list.optJSONObject(i),op=row==null?null:row.optJSONObject("op");
            if(op!=null&&state(local,op.optString("id")).isEmpty())n++;
        }
        return n;
    }
    static JSONObject draft(JSONObject local,JSONObject op)throws Exception{
        String action=op.getString("action"),id=op.getString("id");
        if(!Arrays.asList("schedule","edit","detach","add").contains(action))return null;
        JSONObject d="add".equals(action)?new JSONObject().put("first",op.opt("day"))
            .put("allDay",true).put("zone",op.opt("zone")):new JSONObject(op.getString("payload"));
        // A series exclusion only carries the exception list, not an event draft.
        if(d.has("excluded")||d.optBoolean("metadataOnly")&&!d.has("allDay"))return null;
        JSONObject out=new JSONObject().put("reviewID",id).put("title",op.getString("title"))
            .put("category",op.optString("category","Personal")).put("frequency",d.optString("frequency","None"))
            .put("allDay",d.getBoolean("allDay")).put("eventZone",d.opt("zone")).put("until",d.opt("until"));
        if(!d.isNull("first")){
            out.put("startDay",d.getString("first")).put("lastDay",d.optString("last",d.getString("first")));
            if(!d.getBoolean("allDay"))out.put("begin",d.getDouble("begin")).put("finish",d.getDouble("finish"));
        }
        JSONObject details=d.optJSONObject("details");
        if(details!=null){
            for(String key:new String[]{"color","countdown","task","estimate","priority","project"})out.put(key,details.opt(key));
            out.put("explicitColor",!details.isNull("color"));
        }
        JSONObject notes=local.optJSONObject("deviceNotes");
        String key="edit".equals(action)?op.getString("item"):id;
        if(notes!=null)out.put("deviceNote",notes.optString(key));
        return out;
    }
    private static String kind(String action){
        switch(action){
            case "add":case "schedule":return "새 일정";
            case "edit":return "일정 수정";
            case "detach":return "한 회차 수정";
            case "complete":return "완료";
            case "reopen":return "다시 열기";
            case "restore":return "휴지통 복원";
            case "trash":return "휴지통 이동";
            case "focus":return "집중 기록";
            case "sharedNotes":return "공유 노트";
            case "chapter":case "link":return "교재";
            case "project":case "projectPlan":return "프로젝트";
            default:return "목표";
        }
    }
    private final Map<String,JSONObject> originals=new HashMap<>();
    private void indexOriginals(){
        originals.clear();
        JSONArray items=p.snapshot().optJSONArray("items");
        if(items!=null)for(int i=0;i<items.length();i++){
            JSONObject x=items.optJSONObject(i);
            if(x!=null&&x.has("id"))originals.put(x.optString("id"),x);
        }
    }
    private JSONObject original(JSONObject op){return originals.get(op.optString("item"));}
    private String summary(JSONObject op){
        String action=op.optString("action"),title=op.optString("title");
        if(title.isEmpty()){
            JSONObject item=original(op);
            if(item!=null)title=item.optString("title");
        }
        if("focus".equals(action))title=op.optLong("seconds")/60+"분";
        return kind(action)+(title.isEmpty()?"":" · "+title);
    }
    void list(boolean pending,boolean archived){
        indexOriginals();
        JSONArray rows=p.local.optJSONArray(pending?"ops":"rejected");
        List<JSONObject> choices=new ArrayList<>();List<String> names=new ArrayList<>();
        if(rows!=null)for(int i=0;i<rows.length();i++){
            JSONObject row=rows.optJSONObject(i);
            if(row==null)continue;
            JSONObject op=pending?row:row.optJSONObject("op");
            if(op==null)continue;
            boolean reviewed=!state(p.local,op.optString("id")).isEmpty();
            if(!pending&&archived!=reviewed)continue;
            choices.add(row);names.add(summary(op)+(pending?"":"\n"+row.optString("reason")));
        }
        if(choices.isEmpty()){p.toast("표시할 변경이 없습니다.");return;}
        new AlertDialog.Builder(p).setTitle(pending?"동기화 대기":archived?"확인한 변경":"확인할 변경")
            .setItems(names.toArray(new String[0]),(dialog,i)->{
                try{detail(choices.get(i),pending);}catch(Exception e){p.problem(e);}
            }).setNegativeButton("닫기",null).show();
    }
    private String describe(JSONObject item){
        String date=item.optString("startDay","날짜 미정");
        if(!item.isNull("begin")&&!item.isNull("finish")){
            ZoneId zone=ZoneId.systemDefault();
            try{zone=ZoneId.of(item.optString("eventZone"));}catch(DateTimeException ignored){}
            DateTimeFormatter f=DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm",Locale.ROOT).withZone(zone);
            date=f.format(Instant.ofEpochSecond(item.optLong("begin")))+" ~ "+f.format(Instant.ofEpochSecond(item.optLong("finish")))+" · "+zone;
        }else if(item.has("lastDay")&&!date.equals(item.optString("lastDay")))date+=" ~ "+item.optString("lastDay");
        return item.optString("title")+"\n"+date+"\n"+p.calendar.category(item)+(item.optBoolean("task")?" · 할 일":"")
            +("None".equals(item.optString("frequency","None"))?"":" · 반복");
    }
    private void detail(JSONObject row,boolean pending)throws Exception{
        indexOriginals();
        JSONObject op=pending?row:row.getJSONObject("op");
        String id=op.getString("id"),state=state(p.local,id);
        JSONObject source=draft(p.local,op),current=original(op);
        String text=pending?"Mac의 처리 결과를 기다리고 있습니다.":row.getString("reason");
        if(source!=null)text+="\n\n휴대폰에서 입력한 일정\n"+describe(source);
        else text+="\n\n"+summary(op);
        if(current!=null)text+="\n\n마지막으로 받은 Mac 일정\n"+describe(current);
        boolean copied=state.startsWith("copy/");
        if(copied){
            JSONObject saved=p.calendar.find(state.substring(5));
            text+="\n\n"+(saved==null?"새 일정으로 저장한 기록이 있습니다.":"복구한 일정\n"+describe(saved));
        }
        else if(source!=null&&!pending)text+="\n\n새 일정으로 저장하면 원본이 유지됩니다. 반복 설정과 프로젝트 연결을 확인하세요.";
        TextView content=p.label(text,15,false);content.setTextIsSelectable(true);
        content.setPadding(p.dp(20),p.dp(12),p.dp(20),p.dp(12));
        ScrollView sc=new ScrollView(p);sc.addView(content);
        AlertDialog.Builder view=new AlertDialog.Builder(p).setTitle(kind(op.getString("action"))).setView(sc).setNegativeButton("닫기",null);
        if(copied&&p.calendar.find(state.substring(5))!=null){
            view.setPositiveButton("복구한 일정 보기",(d,i)->p.calendar.showRecovered(state.substring(5)));
        }
        if(!pending&&!copied){
            if(source!=null)view.setPositiveButton("새 일정으로 열기",(d,i)->p.calendar.recover(source));
            view.setNeutralButton(state.isEmpty()?"확인 완료":"다시 표시",(d,i)->{
                try{
                    if(!state(p.local,id).equals(state))return;
                    mark(p.local,id,state.isEmpty()?"seen":"");p.saveReview();
                }catch(Exception e){p.problem(e);}
            });
        }
        view.show();
    }
}
