package io.github.lunarjg.winterplanner;

import java.time.*;
import java.util.*;
import org.json.*;

/** Mirror the Mac's operation order without modifying a snapshot or a queued edit. */
final class StudyQueue {
    final JSONArray projects=new JSONArray(), goals=new JSONArray();
    StudyQueue(JSONObject snapshot,JSONArray ops,LocalDate today)throws Exception{
        Map<String,JSONObject> books=index(snapshot.optJSONArray("projects"));
        Map<String,JSONObject> targets=index(snapshot.optJSONArray("goals"));
        ZoneId zone;
        try{zone=ZoneId.of(snapshot.optString("zone"));}catch(DateTimeException e){zone=ZoneId.systemDefault();}
        for(int i=0;i<ops.length();i++){
            JSONObject op=ops.getJSONObject(i);
            String action=op.optString("action"),id=op.optString("id");
            if(id.isEmpty())continue;
            if("sharedNotes".equals(action)){
                JSONObject pr=books.get(op.optString("item")),d=new JSONObject(op.getString("payload"));
                if(pr!=null&&d.getString("token").equals(pr.optString("notesToken")))
                    pr.put("sharedNotes",d.getJSONArray("values")).put("notesPending",true);
            }else if("goalPlan".equals(action)){
                JSONObject d=new JSONObject(op.getString("payload"));String key=op.optString("item",id);
                JSONObject g=new JSONObject().put("title",op.getString("title")).put("id",key).put("pending",true)
                    .put("current",0).put("start",d.opt("start")).put("due",d.opt("due")).put("project",op.opt("project"));
                if(d.has("steps"))g.put("metric","Checklist").put("steps",d.getJSONArray("steps")).put("target",d.getJSONArray("steps").length());
                else g.put("metric","Focus time").put("target",op.optDouble("hours",0));
                targets.put(key,g);
            }else if("removeGoal".equals(action))targets.remove(op.optString("item"));
            else if("projectPlan".equals(action)){
                JSONObject d=new JSONObject(op.getString("payload")),pr=books.get(op.optString("item"));
                if(pr!=null){
                    pr.put("estimate",d.opt("estimate")).put("due",d.opt("due")).put("pending",true);
                    if(d.optBoolean("detach")){pr.remove("book");pr.remove("chapterTitles");pr.remove("chapterLabels");}
                }
            }else if("project".equals(action)){
                String key=op.optString("item",id);
                JSONObject pr=books.get(key);
                if(pr==null&&op.isNull("item")){
                    pr=new JSONObject().put("id",id).put("kind",op.optBoolean("marked")?"Research":"Study");
                    books.put(key,pr);
                }
                if(pr!=null)pr.put("title",op.optString("title")).put("weekly",op.optDouble("hours",0)).put("pending",true);
            }else if("link".equals(action)){
                String key=op.optString("project",id);
                JSONObject pr=books.get(key);
                if(pr==null&&op.isNull("project")){
                    pr=new JSONObject().put("id",id).put("kind","Study").put("title",op.optString("title"));
                    books.put(key,pr);
                }
                if(pr==null)continue;
                JSONObject old=pr.optJSONObject("book");
                if(old!=null&&!old.optString("id").equals(op.optString("book")))continue;
                pr.put("book",new JSONObject().put("id",op.optString("book")).put("title",op.optString("title")))
                    .put("pending",true).put("baseline",op.optInt("from",1)-1)
                    .put("target",op.optInt("through")).put("chapters",op.optInt("stages"));
            }else if("goal".equals(action)){
                targets.put(id,new JSONObject().put("id",id).put("metric","Focus time").put("current",0)
                    .put("title",op.optString("title")).put("target",op.optDouble("hours",0)).put("pending",true));
            }else if("target".equals(action)){
                JSONObject goal=targets.get(op.optString("item"));
                if(goal!=null)goal.put("title",op.optString("title")).put("target",op.optDouble("hours",0)).put("pending",true);
            }else if("focus".equals(action)){
                JSONObject pr=books.get(op.optString("project"));
                LocalDate day=Instant.ofEpochSecond(op.optLong("time",0)).atZone(zone).toLocalDate();
                if(pr!=null&&!day.isBefore(today.minusDays(29))&&!day.isAfter(today))
                    pr.put("monthSeconds",pr.optLong("monthSeconds")+op.optLong("seconds"));
            }
        }
        for(JSONObject pr:books.values())projects.put(pr);
        for(JSONObject goal:targets.values())goals.put(goal);
    }
    private static Map<String,JSONObject> index(JSONArray rows)throws Exception{
        Map<String,JSONObject> map=new LinkedHashMap<>();
        if(rows!=null)for(int i=0;i<rows.length();i++){
            JSONObject row=rows.getJSONObject(i);
            map.put(row.optString("id","legacy-"+i),new JSONObject(row.toString()));
        }
        return map;
    }
}
