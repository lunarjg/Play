package io.github.lunarjg.winterplanner;

import java.time.*;
import java.time.format.DateTimeFormatter;
import java.time.temporal.ChronoUnit;
import java.util.*;
import org.json.*;

/** Read-only view of a Mac snapshot with the local queue overlaid in sequence. */
final class Events {
    private Events() {}
    private static final int MAX_PREVIEWS=65000;
    private static JSONArray rows(JSONObject obj,String key) {
        JSONArray a=obj.optJSONArray(key);
        return a==null?new JSONArray():a;
    }
    private static String string(JSONObject o,String k) {
        return o.isNull(k)?"":o.optString(k,"");
    }
    private static ZoneId zone(String name) {
        try {return ZoneId.of(name);} catch(DateTimeException ignored){return ZoneId.systemDefault();}
    }
    private static Map<String,JSONObject> index(JSONArray rows) throws JSONException {
        Map<String,JSONObject> result=new LinkedHashMap<>();
        for(int i=0;i<rows.length();i++){
            JSONObject src=rows.optJSONObject(i);
            if(src==null||string(src,"id").isEmpty())continue;
            JSONObject copy=new JSONObject();
            for(Iterator<String> it=src.keys();it.hasNext();){
                String k=it.next();
                copy.put(k,src.opt(k));
            }
            result.put(src.getString("id"),copy.put("pending",false));
        }
        return result;
    }
    private static JSONArray array(Collection<JSONObject> list){
        JSONArray a=new JSONArray();
        for(JSONObject o:list)a.put(o);
        return a;
    }

    private static void details(JSONObject item,JSONObject d)throws JSONException{
        if(d==null)return;
        for(String k:new String[]{"task","priority","estimate","project","countdown","color"})item.put(k,d.opt(k));
        item.put("explicitColor",!d.isNull("color"));
    }
    static JSONObject project(JSONObject local,LocalDate selected) throws Exception {
        JSONObject snapshot=local.optJSONObject("snapshot");
        if(snapshot==null)snapshot=new JSONObject();
        ZoneId display=zone(string(snapshot,"zone"));
        Map<String,JSONObject> items=index(rows(snapshot,"items")), trash=index(rows(snapshot,"trash"));
        JSONObject legacy=local.optJSONObject("legacyDetails");
        if(legacy!=null&&snapshot.optInt("mobileVersion")<16)for(String id:items.keySet())if(legacy.has(id)&&!items.get(id).has("detailStamp"))details(items.get(id),legacy.optJSONObject(id));
        Map<String,String> detached=new HashMap<>();
        Map<String,List<JSONObject>> previews=new LinkedHashMap<>();
        JSONArray ops=rows(local,"ops");
        JSONObject receipts=snapshot.optJSONObject("receipts");
        LocalDate month=LocalDate.now().withDayOfMonth(1);
        int count=0;
        for(int i=0;i<ops.length();i++){
            JSONObject op=ops.optJSONObject(i);
            if(op==null||receipts!=null&&receipts.has(string(op,"id")))continue;
            String action=string(op,"action");
            String id=string(op,"item");
            boolean split=action.equals("detach");
            boolean fresh=split||action.equals("schedule")||action.equals("add");
            if(fresh)id=string(op,"id");
            if(id.isEmpty())continue;
            JSONObject item=items.get(id);
            if(action.equals("restore")){
                // The Mac omits dates from trash. Keep a pending row until its receipt arrives.
                if(trash.containsKey(id))trash.get(id).put("pending",true).put("restoring",true);
                continue;
            }
            if(!fresh&&item==null)continue;
            if(action.equals("trash")){
                items.remove(id);
                previews.remove(id);
                trash.put(id,item.put("pending",true));
                continue;
            }
            if(action.equals("complete")||action.equals("reopen")){
                String status=string(item,"status");
                if(action.equals("complete")&&!status.equals("Completed")&&!status.equals("Cancelled"))
                    item.put("restoreStatus",status).put("status","Completed");
                if(action.equals("reopen")&&status.equals("Completed")){
                    String prior=string(item,"restoreStatus");
                    item.put("status",prior.isEmpty()?(item.isNull("startDay")?"Unscheduled":"Confirmed"):prior);
                    item.remove("restoreStatus");
                }
                item.put("pending",true);
                continue;
            }
            if(!fresh&&!action.equals("edit"))continue;
            if(fresh&&item!=null)continue;
            if(fresh)item=new JSONObject().put("id",id).put("status","Confirmed");
            // A malformed legacy backup must not invalidate the whole agenda.
            try {
                JSONObject d;
                if(action.equals("add")){
                    String day=string(op,"day");
                    d=new JSONObject().put("allDay",true).put("frequency","None").put("zone",string(op,"zone"));
                    if(!day.isEmpty())d.put("first",day).put("last",day);
                } else d=new JSONObject(op.getString("payload"));
                if(!d.isNull("first")&&d.isNull("last"))d.put("last",d.getString("first"));
                details(item,d.optJSONObject("details"));
                if(!fresh&&d.optBoolean("metadataOnly")){
                    // Never regenerate a series for a title edit: the Mac knows its excluded dates.
                    item.put("title",op.getString("title")).put("category",op.getString("category")).put("pending",true);
                    continue;
                }
                String title=op.getString("title");
                String category=op.optString("category","Personal");
                List<JSONObject> expansion=expand(id,d,display,selected.withDayOfMonth(1),month,MAX_PREVIEWS-count);
                String status=string(item,"status");
                if(d.isNull("first")){
                    if(status.equals("Completed"))item.put("restoreStatus","Unscheduled");
                    else if(!status.equals("Cancelled"))status="Unscheduled";
                }else{
                    if(status.equals("Unscheduled"))status="Confirmed";
                    if("Unscheduled".equals(string(item,"restoreStatus")))item.put("restoreStatus","Confirmed");
                }
                for(String key:new String[]{"startDay","lastDay","begin","finish","until"})item.remove(key);
                item.put("title",title).put("category",category).put("pending",true)
                    .put("status",status).put("eventZone",string(d,"zone"))
                    .put("frequency",d.getString("frequency")).put("allDay",d.getBoolean("allDay"));
                if(!d.isNull("first")){
                    if(d.getBoolean("allDay")){
                        item.put("startDay",d.getString("first")).put("lastDay",d.getString("last"));
                    }else{
                        double start=d.getDouble("begin"),finish=d.getDouble("finish");
                        item.put("begin",start).put("finish",finish)
                            .put("startDay",dayAt(start,display)).put("lastDay",dayAt(finish,display));
                    }
                    if(!d.isNull("until"))item.put("until",d.getString("until"));
                }
                if(split){
                    JSONObject original=items.get(op.getString("item"));
                    if(original==null)continue;
                    original.put("pending",true);
                    detached.put(op.getString("item"),op.getString("day"));
                    item.put("status",original.optString("status","Confirmed"));
                }
                items.put(id,item);
                previews.put(id,expansion);
                count+=expansion.size();
            }catch(JSONException|DateTimeException|ArithmeticException invalid){
                // Preserve the original queue for error reporting and backup.
            }
        }
        JSONObject notes=local.optJSONObject("deviceNotes");
        if(notes!=null)for(String id:items.keySet())if(notes.has(id))items.get(id).put("deviceNote",notes.optString(id));
        JSONArray original=rows(snapshot,"agenda");
        List<JSONObject> agenda=new ArrayList<>();
        for(int i=0;i<original.length();i++){
            JSONObject row=original.optJSONObject(i);
            if(row==null)continue;
            String id=string(row,"item");
            if(detached.containsKey(id)&&items.containsKey(id)){
                String start=row.optString("first");
                if(!row.isNull("time"))try{
                    start=dayAt(row.getDouble("time"),ZoneId.of(items.get(id).getString("eventZone")));
                }catch(DateTimeException unknown){start="";}
                if(detached.get(id).equals(start))continue;
            }
            if(items.containsKey(id)&&!previews.containsKey(id))agenda.add(row);
        }
        for(List<JSONObject> expansion:previews.values())agenda.addAll(expansion);
        agenda.sort(Comparator.comparingDouble(o->o.optDouble("time",Double.NEGATIVE_INFINITY)));
        return new JSONObject().put("items",array(items.values())).put("agenda",array(agenda)).put("trash",array(trash.values()));
    }

    private static String dayAt(double epoch,ZoneId display){
        return Instant.ofEpochMilli(Math.round(epoch*1000)).atZone(display).toLocalDate().toString();
    }

    private static List<JSONObject> expand(String id,JSONObject d,ZoneId display,
        LocalDate selected,LocalDate month,int budget) throws JSONException {
        List<JSONObject> result=new ArrayList<>();
        boolean all=d.getBoolean("allDay");
        String freq=d.getString("frequency");
        if(d.isNull("first"))return result;
        LocalDate first=LocalDate.parse(d.getString("first")),last=LocalDate.parse(d.getString("last"));
        long span=ChronoUnit.DAYS.between(first,last);
        if(span<0||span>3661)throw new JSONException("기간 오류");
        LocalDate until=d.isNull("until")?LocalDate.MAX:LocalDate.parse(d.getString("until"));
        double begin=all?0:d.getDouble("begin"),finish=all?0:d.getDouble("finish");
        if(!all&&(!(begin<finish)||Math.abs(begin)>8e9||Math.abs(finish)>8e9))throw new JSONException("시간 오류");
        ZoneId source=zone(string(d,"zone"));
        ZonedDateTime base=Instant.ofEpochMilli(Math.round(begin*1000)).atZone(source);
        // Two disjoint windows prevent expanding years of invisible days when browsing far away.
        LocalDate[] lows={selected.minusDays(8),month};
        LocalDate[] highs={selected.plusMonths(1).plusDays(7),month.plusMonths(2).minusDays(1)};
        Set<LocalDate> seen=new HashSet<>();
        for(int w=0;w<2;w++){
            LocalDate low=lows[w].minusDays(span+2),high=highs[w].plusDays(2);
            LocalDate date=first.isAfter(low)?first:low;
            if(freq.equals("None"))date=first;
            for(;!date.isAfter(high)&&!date.isAfter(until)&&result.size()<budget;date=date.plusDays(1)){
                switch(freq){
                    case "None":break;
                    case "Weekly":if(date.getDayOfWeek()!=first.getDayOfWeek())continue;break;
                    case "Monthly":if(date.getDayOfMonth()!=first.getDayOfMonth())continue;break;
                    case "Yearly":if(!MonthDay.from(date).equals(MonthDay.from(first)))continue;break;
                    case "Daily":break;
                    default:throw new JSONException("반복 오류");
                }
                if(seen.contains(date))continue;
                String start=date.toString(),end=date.plusDays(span).toString();
                double t=begin;
                if(!all){
                    if(!date.equals(first))t=base.plusDays(ChronoUnit.DAYS.between(first,date)).toInstant().toEpochMilli()/1000.0;
                    start=dayAt(t,display);
                    end=dayAt(t+(finish-begin)-0.001,display);
                }
                if(!freq.equals("None")&&(start.compareTo(highs[w].toString())>0||end.compareTo(lows[w].toString())<0))continue;
                JSONObject row=new JSONObject().put("item",id).put("first",start).put("last",end).put("local",true);
                if(!all)row.put("time",t).put("finish",t+(finish-begin));
                result.add(row);
                if(freq.equals("None"))return result;
                seen.add(date);
            }
        }
        return result;
    }

    static String occurrenceKey(JSONObject row){
        return row.isNull("time")?row.optString("first"):"t"+Double.toString(row.optDouble("time"));
    }
    static JSONObject widget(JSONObject local,JSONObject projection,boolean hide) throws Exception {
        JSONObject snapshot=local.optJSONObject("snapshot");
        if(snapshot==null)snapshot=new JSONObject();
        ZoneId display=zone(string(snapshot,"zone"));
        String lo=string(snapshot,"from"),hi=string(snapshot,"until");
        JSONObject days=new JSONObject();
        List<String> dates=new ArrayList<>();
        LocalDate start=LocalDate.now().withDayOfMonth(1),end=start.plusMonths(2);
        for(LocalDate d=start;d.isBefore(end);d=d.plusDays(1)){
            String key=d.toString();
            if(key.compareTo(lo)<0||!hi.isEmpty()&&key.compareTo(hi)>0)continue;
            days.put(key,new JSONObject().put("count",0).put("lines",new JSONArray()).put("routes",new JSONArray()));
            dates.add(key);
        }
        Map<String,JSONObject> items=new HashMap<>();
        JSONArray source=rows(projection,"items");
        for(int i=0;i<source.length();i++){
            JSONObject item=source.getJSONObject(i);
            items.put(item.getString("id"),item);
        }
        DateTimeFormatter time=DateTimeFormatter.ofPattern("HH:mm",Locale.KOREAN).withZone(display);
        JSONArray agenda=rows(projection,"agenda");
        for(int i=0;i<agenda.length();i++){
            JSONObject a=agenda.getJSONObject(i),item=items.get(a.getString("item"));
            if(item==null||"Completed".equals(item.optString("status"))||"Cancelled".equals(item.optString("status")))continue;
            String first=a.getString("first"),last=a.getString("last");
            if(last.compareTo(start.toString())<0||first.compareTo(end.toString())>=0)continue;
            for(String date:dates){
                if(date.compareTo(first)<0||date.compareTo(last)>0)continue;
                JSONObject day=days.getJSONObject(date);
                day.put("count",day.getInt("count")+1);
                JSONArray lines=day.getJSONArray("lines");
                if(hide||lines.length()>=6)continue;
                String label=a.isNull("time")?"종일":!date.equals(first)?"계속":
                    time.format(Instant.ofEpochMilli(Math.round(a.getDouble("time")*1000)));
                String title=item.optString("title","").replaceAll("\\s+"," ");
                day.getJSONArray("routes").put(date+"/"+item.getString("id")+"/"+occurrenceKey(a));
                lines.put(label+"  "+(item.optBoolean("task")?"☐ ":"")+title.substring(0,title.offsetByCodePoints(0,Math.min(60,title.codePointCount(0,title.length())))));
            }
        }
        long checked=local.optLong("lastCheck",0);
        String footer=checked<=0?"저장된 일정":DateTimeFormatter.ofPattern("M월 d일 HH:mm",Locale.KOREAN)
            .withZone(ZoneId.systemDefault()).format(Instant.ofEpochMilli(checked));
        int pending=rows(local,"ops").length();
        return new JSONObject().put("linked",true).put("days",days).put("footer",(pending>0?pending+"건 대기 · ":"")+footer);
    }
}
