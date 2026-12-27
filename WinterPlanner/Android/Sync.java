package io.github.lunarjg.winterplanner;

import java.nio.charset.StandardCharsets;
import java.time.LocalDate;
import java.util.*;
import java.util.regex.Pattern;
import org.json.JSONArray;
import org.json.JSONObject;

/** Pure file protocol. No input is changed until the caller persists a returned value. */
final class Sync {
    private static final int LIMIT = 1000;
    private static final Pattern UUID_PATTERN = Pattern.compile("[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}");
    private static final Set<String> PLANNING = new HashSet<>(Arrays.asList("goalPlan","removeGoal","projectPlan","sharedNotes"));
    private static final Set<String> ADVANCED = new HashSet<>(Arrays.asList("schedule","edit","detach","trash","restore","project","target"));
    private static final String HISTORY = "Mac 처리 내역이 달라졌습니다. 백업과 연결 파일을 확인하세요.";

    static JSONObject empty() {
        try {
            return new JSONObject().put("snapshot",JSONObject.NULL).put("ops",new JSONArray())
                .put("rejected",new JSONArray()).put("clock",JSONObject.NULL).put("discarded",new JSONArray());
        } catch (Exception impossible) { throw new IllegalStateException(impossible); }
    }

    private static void require(boolean ok,String message) {
        if (!ok) throw new IllegalArgumentException(message);
    }
    private static boolean uuid(Object s) {
        return s instanceof String && UUID_PATTERN.matcher((String)s).matches();
    }
    private static boolean number(Object o) {
        return o instanceof Number && Double.isFinite(((Number)o).doubleValue());
    }
    private static boolean integer(Object o) {
        if (!number(o)) return false;
        double d=((Number)o).doubleValue();
        return Math.abs(d)<=9007199254740991L && Math.rint(d)==d;
    }
    private static boolean version(JSONObject doc) {
        return integer(doc.opt("format")) && doc.optInt("format")==1;
    }
    private static JSONObject copy(JSONObject o) throws Exception { return new JSONObject(o.toString()); }
    private static JSONArray optionalArray(JSONObject o,String key) throws Exception {
        return o.isNull(key)?new JSONArray():o.getJSONArray(key);
    }

    private static void validate(JSONObject s) throws Exception {
        String bad="Winter Planner의 Mac 일정 파일을 확인하세요.";
        require(version(s)&&"mobile-snapshot".equals(s.opt("kind"))&&uuid(s.opt("pair")),bad);
        for(String key:new String[]{"revision","mobileVersion"})
            if(s.has(key)) require(integer(s.opt(key))&&s.getLong(key)>=0,bad);
        JSONObject receipts=s.getJSONObject("receipts");
        for(Iterator<String> it=receipts.keys();it.hasNext();){
            String id=it.next();
            require(uuid(id)&&receipts.opt(id) instanceof String,bad);
        }
        boolean modern=s.optInt("mobileVersion")>=15;
        if(modern){
            LocalDate.parse(s.getString("asOf"));
            s.getJSONObject("dailySeconds");
            s.getJSONArray("trash");
        }
        for(String k:new String[]{"items","projects","goals","agenda","trash"}){
            JSONArray list=k.equals("trash")?optionalArray(s,k):s.getJSONArray(k);
            Set<String> ids=new HashSet<>();
            for(int i=0;i<list.length();i++){
                JSONObject x=list.getJSONObject(i);
                if(k.equals("agenda")){
                    require(uuid(x.opt("item")),bad);
                    LocalDate.parse(x.getString("first")); LocalDate.parse(x.getString("last"));
                    if(!x.isNull("time"))require(number(x.opt("time")),bad);
                    continue;
                }
                require(x.opt("title") instanceof String,bad);
                if(!k.equals("goals")||modern)
                    require(uuid(x.opt("id"))&&ids.add(x.getString("id")),bad);
                if(k.equals("goals"))require(number(x.opt("current"))&&number(x.opt("target")),bad);
                if(modern&&(k.equals("items")||k.equals("trash")))
                    require(x.opt("stamp") instanceof String&&!x.getString("stamp").isEmpty(),bad);
            }
        }
    }

    private static void checkHistory(JSONObject prior,JSONObject next) throws Exception {
        if(prior==null)return;
        require(prior.getString("pair").equals(next.getString("pair")),"다른 플래너의 파일입니다.");
        require(prior.optLong("revision",0)<=next.optLong("revision",0),"기기보다 오래된 Mac 파일입니다.");
        require(prior.optInt("mobileVersion")<18||next.optInt("mobileVersion")>=18,"Mac 2.9.3 이상에서 다시 동기화하세요.");
        require(prior.optInt("mobileVersion")<17||next.optInt("mobileVersion")>=17,"Mac 2.9.2 이상에서 다시 동기화하세요.");
        require(prior.optInt("mobileVersion")<16||next.optInt("mobileVersion")>=16,"Mac 2.9.1 이상에서 다시 동기화하세요.");
        require(prior.optInt("mobileVersion")<15||next.optInt("mobileVersion")>=15,"Mac 2.9.0 이상에서 다시 동기화하세요.");
        JSONObject old=prior.getJSONObject("receipts"), now=next.getJSONObject("receipts");
        for(Iterator<String> it=old.keys();it.hasNext();){
            String id=it.next();
            require(old.getString(id).equals(now.opt(id)),HISTORY);
        }
    }

    private static void validateOp(JSONObject op) throws Exception {
        String bad="변경 파일 형식이 올바르지 않습니다.";
        String action=op.getString("action");
        require(uuid(op.opt("id"))&&(PLANNING.contains(action)||ADVANCED.contains(action)||
            Arrays.asList("add","complete","reopen","focus","goal","chapter","link").contains(action)),bad);
        for(String key:new String[]{"project","item"})if(!op.isNull(key))require(uuid(op.opt(key)),bad);
        for(String key:new String[]{"time","seconds","hours"})if(!op.isNull(key))require(number(op.opt(key)),bad);
        for(String key:new String[]{"chapter","stages","from","through"})if(!op.isNull(key))require(integer(op.opt(key)),bad);
        for(String key:new String[]{"marked","finished"})if(!op.isNull(key))require(op.opt(key) instanceof Boolean,bad);
        for(String key:new String[]{"title","zone","day","book","payload"})if(!op.isNull(key))require(op.opt(key) instanceof String,bad);
        if(!op.isNull("before"))require(Arrays.asList("Confirmed","Tentative","Unscheduled","Completed","Cancelled").contains(op.opt("before")),bad);
        if(!op.isNull("category"))require(Arrays.asList("Coursework","Study Group","Self Study","Research",
            "Academic Event","Deadline","Travel","Personal","Rest").contains(op.opt("category")),bad);
        if("sharedNotes".equals(action)){
            JSONObject d=new JSONObject(op.getString("payload"));
            int count=d.getJSONArray("values").length();
            require(uuid(op.opt("item"))&&uuid(d.opt("token"))&&(count==2||count==8)&&d.getJSONArray("prior").length()==count,bad);
        }
        if(Arrays.asList("edit","schedule","detach","trash","restore").contains(action)){
            JSONObject d=new JSONObject(op.getString("payload"));
            if(action.equals("detach")){
                LocalDate.parse(op.getString("day"));
                require(!d.optBoolean("metadataOnly")&&!d.isNull("first")&&"None".equals(d.optString("frequency"))
                    &&d.getJSONObject("details").has("prior"),bad);
            }
            if(action.equals("schedule"))require(op.isNull("item")&&!d.optBoolean("metadataOnly"),bad);
            else require(!op.isNull("item")&&d.opt("stamp") instanceof String&&!d.getString("stamp").isEmpty(),bad);
            if(action.equals("trash")||action.equals("restore"))return;
            require(!op.isNull("title")&&!op.isNull("category"),bad);
            if(d.optBoolean("metadataOnly"))return;
            require(d.opt("allDay") instanceof Boolean&&d.opt("zone") instanceof String&&
                Arrays.asList("None","Daily","Weekly","Monthly","Yearly").contains(d.opt("frequency")),bad);
            if(!d.isNull("first")){
                LocalDate first=LocalDate.parse(d.getString("first"));
                if(!d.isNull("last"))require(!LocalDate.parse(d.getString("last")).isBefore(first),bad);
                if(!d.isNull("until"))require(!LocalDate.parse(d.getString("until")).isBefore(first),bad);
            }else require(d.getBoolean("allDay")&&d.getString("frequency").equals("None"),bad);
            if(!d.getBoolean("allDay")) require(number(d.opt("begin"))&&number(d.opt("finish"))&&d.getDouble("begin")<d.getDouble("finish"),bad);
        }
    }

    // JSONObject iteration order is not stable across Android and desktop exports.
    private static boolean same(Object a,Object b) throws Exception {
        if(a instanceof JSONObject&&b instanceof JSONObject){
            JSONObject x=(JSONObject)a,y=(JSONObject)b;
            if(x.length()!=y.length())return false;
            for(Iterator<String> it=x.keys();it.hasNext();){
                String k=it.next();
                if(!y.has(k)||!same(x.get(k),y.get(k)))return false;
            }
            return true;
        }
        if(a instanceof JSONArray&&b instanceof JSONArray){
            JSONArray x=(JSONArray)a,y=(JSONArray)b;
            if(x.length()!=y.length())return false;
            for(int i=0;i<x.length();i++)if(!same(x.get(i),y.get(i)))return false;
            return true;
        }
        if(number(a)&&number(b))return ((Number)a).doubleValue()==((Number)b).doubleValue();
        return a.equals(b);
    }
    private static void insert(Map<String,JSONObject> ops,JSONObject op) throws Exception {
        validateOp(op);
        String id=op.getString("id");
        if(ops.containsKey(id))require(same(ops.get(id),op),"같은 변경 ID의 내용이 다릅니다. 기존 파일을 유지합니다.");
        else ops.put(id,op);
    }
    private static void add(Map<String,JSONObject> ops,JSONArray incoming) throws Exception {
        require(incoming.length()<=LIMIT,"변경 파일은 한 번에 1,000건까지 처리합니다.");
        for(int i=0;i<incoming.length();i++)insert(ops,incoming.getJSONObject(i));
    }

    static JSONObject receive(JSONObject local,JSONObject snapshot) throws Exception {
        validate(snapshot);
        checkHistory(local.optJSONObject("snapshot"),snapshot);
        return apply(local,snapshot,null);
    }

    static boolean revoked(JSONObject snapshot,JSONObject op)throws Exception{
        if(!"sharedNotes".equals(op.optString("action")))return false;
        JSONArray projects=snapshot==null?null:snapshot.optJSONArray("projects");
        String token=new JSONObject(op.getString("payload")).getString("token");
        if(projects!=null)for(int i=0;i<projects.length();i++){
            JSONObject project=projects.getJSONObject(i);
            if(project.getString("id").equals(op.getString("item"))&&token.equals(project.optString("notesToken")))return false;
        }
        return true;
    }
    private static JSONObject apply(JSONObject local,JSONObject snapshot,JSONObject session) throws Exception {
        JSONObject receipts=snapshot==null?new JSONObject():snapshot.getJSONObject("receipts");
        Map<String,JSONObject> operations=new LinkedHashMap<>();
        for(JSONObject source:new JSONObject[]{local,session}){
            if(source==null)continue;
            add(operations,source.getJSONArray("ops"));
            JSONArray rejected=optionalArray(source,"rejected");
            for(int i=0;i<rejected.length();i++){
                JSONObject row=rejected.getJSONObject(i),op=row.getJSONObject("op");
                String reason=row.getString("reason");
                require(!reason.isEmpty()&&reason.equals(receipts.opt(op.getString("id"))),HISTORY);
                insert(operations,op);
            }
        }
        JSONObject drafts=new JSONObject();
        for(JSONObject source:new JSONObject[]{session,local}){
            JSONObject data=source==null?null:source.optJSONObject("noteDrafts");
            if(data!=null)for(Iterator<String> keys=data.keys();keys.hasNext();){
                String key=keys.next();drafts.put(key,data.getJSONArray(key));
            }
        }
        JSONArray pending=new JSONArray(),rejected=new JSONArray();
        for(Map.Entry<String,JSONObject> entry:operations.entrySet()){
            String id=entry.getKey();
            JSONObject op=entry.getValue();
            if("sharedNotes".equals(op.optString("action"))&&
                (receipts.has(id)?!receipts.getString(id).isEmpty():revoked(snapshot,op))){
                drafts.put(id,new JSONObject(op.getString("payload")).getJSONArray("values"));
                if(!receipts.has(id))continue;
            }
            if(!receipts.has(id))pending.put(entry.getValue());
            else if(!receipts.getString(id).isEmpty())
                rejected.put(new JSONObject().put("op",entry.getValue()).put("reason",receipts.getString(id)));
        }
        require(pending.length()<=LIMIT,"먼저 Mac에서 대기 중인 변경을 처리하세요.");
        JSONObject next=new JSONObject();
        for(Iterator<String> it=local.keys();it.hasNext();){
            String key=it.next(); next.put(key,local.get(key));
        }
        if(drafts.length()>0)next.put("noteDrafts",drafts);
        next.put("snapshot",snapshot==null?JSONObject.NULL:snapshot).put("ops",pending).put("rejected",rejected);
        for(String key:new String[]{"legacyDetails","deviceNotes","projectNotes","reviewedChanges"}){
            JSONObject extras=local.optJSONObject(key)==null?new JSONObject():copy(local.getJSONObject(key));
            if(session!=null&&session.optJSONObject(key)!=null){
                JSONObject restored=session.getJSONObject(key);
                for(Iterator<String> it=restored.keys();it.hasNext();){
                    String id=it.next();
                    if(key.equals("reviewedChanges")){
                        String previous=extras.optString(id),incoming=restored.getString(id);
                        require(uuid(id)&&(incoming.isEmpty()||incoming.equals("seen")||
                            incoming.startsWith("copy/")&&uuid(incoming.substring(5))),"변경 확인 이력이 올바르지 않습니다.");
                        // Never reactivate a draft already saved on either side.
                        if(incoming.startsWith("copy/")){
                            require(!previous.startsWith("copy/")||previous.equals(incoming),
                                "같은 변경을 두 기기에서 각각 복구했습니다. 중복을 막기 위해 세션 병합을 중단합니다.");
                            extras.put(id,incoming);
                        }
                    }
                    if(!extras.has(id))extras.put(id,restored.get(id));
                }
            }
            if(key.equals("legacyDetails")&&snapshot!=null)for(JSONObject op:operations.values()){
                String action=op.optString("action");
                if(!"".equals(receipts.opt(op.optString("id")))||!("schedule".equals(action)||"edit".equals(action)))continue;
                JSONObject d=new JSONObject(op.getString("payload")).optJSONObject("details");
                if(d==null)continue;
                String id=op.optString("item",op.getString("id"));
                if(snapshot.optInt("mobileVersion")<16)extras.put(id,d);else extras.remove(id);
            }
            if(extras.length()>0||local.has(key))next.put(key,extras);
        }
        if(session!=null){
            Set<String> known=new HashSet<>(operations.keySet());
            JSONArray bin=new JSONArray();
            for(JSONObject source:new JSONObject[]{local,session}){
                JSONArray entries=optionalArray(source,"localTrash");
                for(int i=0;i<entries.length();i++){
                    JSONObject entry=entries.getJSONObject(i);
                    entry.getString("title");
                    JSONArray chain=entry.getJSONArray("ops");
                    String id=chain.getJSONObject(0).getString("id");
                    if(known.contains(id)||receipts.has(id))continue;
                    for(int j=0;j<chain.length();j++){
                        JSONObject op=chain.getJSONObject(j);
                        validateOp(op);
                        String action=op.getString("action");
                        require(j==0?("schedule".equals(action)||"add".equals(action)):
                            (id.equals(op.opt("item"))&&("complete".equals(action)||"reopen".equals(action))),HISTORY);
                        require(known.add(op.getString("id"))&&!receipts.has(op.getString("id")),HISTORY);
                    }
                    bin.put(entry);
                }
            }
            next.put("localTrash",bin);
            restoreClock(next,session,known,receipts);
        }
        return copy(next);
    }

    static JSONObject merge(JSONObject local,JSONObject snapshot,JSONObject oldQueue) throws Exception {
        validate(snapshot);
        checkHistory(local.optJSONObject("snapshot"),snapshot);
        String pair=snapshot.getString("pair");
        Map<String,JSONObject> operations=new LinkedHashMap<>();
        if("empty".equals(oldQueue.opt("kind"))){
            require(oldQueue.length()==2&&version(oldQueue),"초기 파일에 다른 데이터가 있습니다.");
        }else{
            require(version(oldQueue)&&"phone-edits".equals(oldQueue.opt("kind"))&&pair.equals(oldQueue.opt("pair")),
                "같은 플래너의 Android 변경 파일을 선택하세요.");
            add(operations,oldQueue.getJSONArray("operations"));
        }
        add(operations,local.getJSONArray("ops"));
        JSONObject receipts=snapshot.getJSONObject("receipts");
        JSONArray pending=new JSONArray();
        for(Map.Entry<String,JSONObject> entry:operations.entrySet()){
            if(receipts.has(entry.getKey()))continue;
            if(revoked(snapshot,entry.getValue()))continue;
            require(snapshot.optInt("mobileVersion")>=18||!"detach".equals(entry.getValue().optString("action")),
                "회차 수정은 Mac 2.9.3 이상에서 동기화하세요.");
            require(snapshot.optInt("mobileVersion")>=16||!PLANNING.contains(entry.getValue().getString("action")),
                "목표·프로젝트 상세 편집을 전송하려면 Mac 2.9.1 이상에서 다시 동기화하세요.");
            require(snapshot.optInt("mobileVersion")>=15||!ADVANCED.contains(entry.getValue().getString("action")),
                "Mac 앱을 2.9.0 이상으로 업데이트하고 다시 동기화하세요.");
            pending.put(entry.getValue());
        }
        require(pending.length()<=LIMIT,"먼저 Mac에서 대기 중인 변경을 처리하세요.");
        JSONObject result=new JSONObject().put("format",1).put("kind","phone-edits").put("pair",pair).put("operations",pending);
        String text=result.toString();
        require(text.getBytes(StandardCharsets.UTF_8).length<=12*1024*1024,"변경 파일이 12 MB를 넘습니다.");
        return new JSONObject(text);
    }

    static JSONObject restore(JSONObject local,JSONObject data) throws Exception {
        if(!"mobile-session".equals(data.opt("kind")))return receive(local,data);
        require(version(data),"지원하지 않는 백업 버전입니다.");
        JSONObject prev=local.optJSONObject("snapshot"),incoming=data.isNull("snapshot")?null:data.getJSONObject("snapshot");
        if(incoming!=null)validate(incoming);
        JSONObject latest=prev;
        if(incoming!=null&&(prev==null||incoming.optLong("revision",0)>prev.optLong("revision",0)||
            (incoming.optLong("revision",0)==prev.optLong("revision",0)&&
                (incoming.getJSONObject("receipts").length()>prev.getJSONObject("receipts").length()||
                 incoming.optInt("mobileVersion")>prev.optInt("mobileVersion")))))latest=incoming;
        if(latest!=null){checkHistory(prev,latest);checkHistory(incoming,latest);}
        return apply(local,latest,data);
    }

    private static void restoreClock(JSONObject next,JSONObject data,Set<String> known,JSONObject receipts) throws Exception {
        Set<String> discarded=new LinkedHashSet<>();
        for(JSONObject source:new JSONObject[]{next,data}){
            JSONArray ids=optionalArray(source,"discarded");
            for(int i=0;i<ids.length();i++){
                require(uuid(ids.get(i)),"타이머 기록을 확인하세요.");
                discarded.add(ids.getString(i));
            }
        }
        next.put("discarded",new JSONArray(discarded));
        if(data.isNull("clock"))return;
        JSONObject clock=data.getJSONObject("clock");
        String id=clock.optString("id","");
        if(!id.isEmpty()&&(known.contains(id)||receipts.has(id)||discarded.contains(id)))return;
        if(!next.isNull("clock"))require(same(next.get("clock"),clock),"진행 중인 타이머를 먼저 종료하세요.");
        next.put("clock",clock);
    }

    static JSONObject exceptionEdit(JSONObject item,String day,boolean skip)throws org.json.JSONException{
        JSONArray old=item.optJSONArray("excluded"),days=new JSONArray();
        if(old!=null)for(int i=0;i<old.length();i++)if(!day.equals(old.getString(i)))days.put(old.getString(i));
        if(skip)days.put(day);
        JSONObject data=new JSONObject().put("stamp",item.getString("stamp")).put("metadataOnly",true)
            .put("zone",item.getString("eventZone")).put("frequency",item.getString("frequency"))
            .put("allDay",item.getBoolean("allDay")).put("excluded",days);
        return new JSONObject().put("item",item.getString("id")).put("title",item.getString("title"))
            .put("category",item.getString("category")).put("action","edit").put("payload",data.toString());
    }

    static JSONObject noteEdit(JSONObject project,JSONArray values)throws Exception{
        JSONObject data=new JSONObject().put("prior",project.getJSONArray("sharedNotes"))
            .put("values",values).put("token",project.getString("notesToken"));
        return new JSONObject().put("action","sharedNotes").put("item",project.getString("id")).put("payload",data.toString());
    }
}
