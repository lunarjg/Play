package io.github.lunarjg.winterplanner;

import java.io.*;
import java.util.*;
import org.json.*;
import static java.nio.charset.StandardCharsets.UTF_8;

public class ProtocolTest {
    static JSONObject backend(String[] args, JSONObject queue) throws Exception {
        Process p=new ProcessBuilder(args).redirectError(ProcessBuilder.Redirect.INHERIT).start();
        try(OutputStream out=p.getOutputStream()){
            if(queue!=null)out.write(queue.toString().getBytes(UTF_8));
        }
        ByteArrayOutputStream bytes=new ByteArrayOutputStream();
        byte[] data=new byte[8192];
        int n;
        while((n=p.getInputStream().read(data))!=-1)bytes.write(data,0,n);
        if(p.waitFor()!=0)throw new AssertionError("Swift backend failed");
        return new JSONObject(new String(bytes.toByteArray(),UTF_8));
    }
    static String id(){return UUID.randomUUID().toString().toUpperCase(Locale.ROOT);}
    static void check(boolean b){if(!b)throw new AssertionError();}
    public static void main(String[] args)throws Exception{
        JSONObject snap=backend(args,null),local=Sync.empty();
        JSONObject q=new JSONObject().put("format",1).put("kind","empty");
        JSONObject add=new JSONObject().put("id",id()).put("action","schedule").put("title","공부").put("category","Personal")
            .put("payload",new JSONObject().put("allDay",true).put("frequency","Weekly").put("zone","Asia/Seoul")
                .put("first","2027-01-05").put("last","2027-01-05").toString());
        JSONObject backup=Sync.empty().put("format",1).put("kind","mobile-session")
            .put("localTrash",new JSONArray().put(new JSONObject().put("title","공부").put("ops",new JSONArray().put(add))));
        local=Sync.restore(Sync.restore(local,backup),backup);
        check(local.getJSONArray("localTrash").length()==1);
        local=Sync.empty();
        for(String action:new String[]{"schedule","trash","restore"}){
            JSONObject op=add;
            if(!action.equals("schedule")){
                JSONArray source=snap.getJSONArray(action.equals("trash")?"items":"trash");
                JSONObject item=source.getJSONObject(0);
                for(int i=0;i<source.length();i++)if("공부".equals(source.getJSONObject(i).getString("title")))item=source.getJSONObject(i);
                check("공부".equals(item.getString("title")));
                op=new JSONObject().put("action",action).put("id",id()).put("item",item.getString("id"))
                    .put("payload",new JSONObject().put("stamp",item.getString("stamp")).toString());
            }
            local.getJSONArray("ops").put(op);
            q=Sync.merge(local,snap,q);
            snap=backend(args,q);
            local=Sync.receive(local,snap);
            check(local.getJSONArray("ops").length()==0&&local.getJSONArray("rejected").length()==0);
            check(snap.getJSONArray("items").length()==(action.equals("trash")?1:2));
            System.out.println(action+" OK");
        }
        if(snap.optInt("mobileVersion")>=16){
            for(boolean skip:new boolean[]{true,false}){
                JSONArray items=snap.getJSONArray("items");
                JSONObject series=items.getJSONObject(0);
                if(!"공부".equals(series.optString("title")))series=items.getJSONObject(1);
                local.getJSONArray("ops").put(Sync.exceptionEdit(series,"2027-01-12",skip).put("id",id()));
                q=Sync.merge(local,snap,q);
                snap=backend(args,q);
                local=Sync.receive(local,snap);
                check(local.getJSONArray("rejected").length()==0);
                items=snap.getJSONArray("items");
                series=items.getJSONObject(0);
                if(!"공부".equals(series.optString("title")))series=items.getJSONObject(1);
                check(skip?series.getJSONArray("excluded").getString(0).equals("2027-01-12"):series.isNull("excluded"));
            }
            System.out.println("recurrence skip/restore OK");
            String task=id(),goal=id();
            JSONObject details=new JSONObject().put("task",true).put("countdown",true).put("priority","High")
                .put("estimate",3.5).put("color","FFFFFF");
            JSONObject d=new JSONObject().put("allDay",true).put("frequency","None").put("zone","Asia/Seoul")
                .put("first","2027-01-06").put("details",details);
            JSONObject op=new JSONObject().put("id",task).put("action","schedule").put("title","하얀색 할 일")
                .put("category","Personal").put("payload",d.toString());
            local.getJSONArray("ops").put(op).put(new JSONObject().put("action","goalPlan").put("id",goal).put("title","체크리스트")
                .put("payload",new JSONObject().put("start","2027-01-01").put("due","2027-01-10").put("steps",new JSONArray().put(task)).toString()));
            q=Sync.merge(local,snap,q);snap=backend(args,q);local=Sync.receive(local,snap);
            check(local.getJSONArray("rejected").length()==0);
            JSONObject row=snap.getJSONArray("items").getJSONObject(2);
            check(row.getBoolean("task")&&row.getBoolean("countdown")&&row.getBoolean("explicitColor")
                &&"FFFFFF".equals(row.getString("color"))&&row.getDouble("estimate")==3.5);
            JSONObject g=snap.getJSONArray("goals").getJSONObject(1);
            check(task.equals(g.getJSONArray("steps").getString(0))&&"2027-01-10".equals(g.getString("due")));
            details.remove("color");details.put("prior",row.getString("detailStamp"));
            d.put("stamp",row.getString("stamp")).put("metadataOnly",true);
            local.getJSONArray("ops").put(op.put("id",id()).put("action","edit").put("item",task).put("payload",d.toString()))
                .put(new JSONObject().put("id",id()).put("action","removeGoal").put("item",goal)
                    .put("payload",new JSONObject().put("stamp",g.getString("planStamp")).toString()));
            q=Sync.merge(local,snap,q);snap=backend(args,q);local=Sync.receive(local,snap);
            check(local.getJSONArray("rejected").length()==0&&!snap.getJSONArray("items").getJSONObject(2).getBoolean("explicitColor"));
            check(snap.getJSONArray("goals").length()==1);
            System.out.println("white task, countdown, checklist and category reset OK");
        }
        if(snap.optInt("mobileVersion")>=18){
            JSONArray items=snap.getJSONArray("items");JSONObject series=items.getJSONObject(1);
            check("Weekly".equals(series.getString("frequency")));
            JSONObject details=new JSONObject().put("task",false).put("countdown",false).put("priority","High")
                .put("estimate",1).put("prior",series.getString("detailStamp"));
            JSONObject data=new JSONObject().put("first","2027-01-13").put("allDay",true).put("zone","Asia/Seoul")
                .put("frequency","None").put("stamp",series.getString("stamp")).put("details",details);
            JSONObject edit=new JSONObject().put("id",id()).put("action","detach").put("item",series.getString("id"))
                .put("title","보강").put("category","Coursework").put("day","2027-01-12").put("payload",data.toString());
            local.getJSONArray("ops").put(edit);
            snap=backend(args,Sync.merge(local,snap,q));local=Sync.receive(local,snap);
            items=snap.getJSONArray("items");
            check(items.length()==4&&items.getJSONObject(1).getJSONArray("excluded").getString(0).equals("2027-01-12"));
            check("2027-01-13".equals(items.getJSONObject(3).getString("startDay"))&&"None".equals(items.getJSONObject(3).getString("frequency")));
            System.out.println("single occurrence edit and replay OK");
        }
        if(args.length>2){
            JSONObject book=new JSONObject(new String(java.nio.file.Files.readAllBytes(java.nio.file.Paths.get(args[2])),UTF_8))
                .getJSONArray("books").getJSONObject(0);
            String project=id();
            JSONArray ops=local.getJSONArray("ops");
            ops.put(new JSONObject().put("action","link").put("id",project).put("book",book.getString("id"))
                .put("title",book.getString("title")).put("from",2).put("through",3).put("finished",false)
                .put("stages",book.getJSONArray("stages").length()));
            ops.put(new JSONObject().put("action","chapter").put("id",id()).put("project",project)
                .put("chapter",2).put("book",book.getString("id")).put("marked",true));
            ops.put(new JSONObject().put("action","focus").put("id",id()).put("project",project)
                .put("book",book.getString("id")).put("seconds",1500).put("time",1799107200L));
            StudyQueue queue=new StudyQueue(snap,ops,java.time.LocalDate.parse("2027-01-05"));
            check(queue.projects.length()==1&&queue.projects.getJSONObject(0).getLong("monthSeconds")==1500);
            check(snap.getJSONArray("projects").length()==0);
            snap=backend(args,Sync.merge(local,snap,q));
            local=Sync.receive(local,snap);
            check(local.getJSONArray("ops").length()==0&&local.getJSONArray("rejected").length()==0);
            JSONObject pr=snap.getJSONArray("projects").getJSONObject(0);
            check(pr.getString("id").equals(project)&&pr.getInt("baseline")==1&&pr.getJSONArray("done").getInt(0)==2);
            check(pr.getLong("monthSeconds")==1500);
            System.out.println("offline book, chapter and focus OK");
            if(snap.optInt("mobileVersion")>=18){
                JSONObject series=snap.getJSONArray("items").getJSONObject(1);
                JSONObject data=new JSONObject().put("first","2027-01-20").put("allDay",true).put("frequency","None")
                    .put("stamp",series.getString("stamp")).put("zone","Asia/Seoul")
                    .put("details",new JSONObject().put("prior",series.getString("detailStamp")).put("priority","Normal")
                        .put("estimate",0).put("task",false).put("countdown",false));
                JSONObject bad=new JSONObject().put("action","detach").put("id",id()).put("item",series.getString("id"))
                    .put("title","invalid").put("day","2027-01-20").put("category","Personal").put("payload",data.toString());
                local.getJSONArray("ops").put(bad);
                JSONObject rejected=backend(args,Sync.merge(local,snap,q));
                check(Sync.receive(local,rejected).getJSONArray("rejected").length()==1);
                check(rejected.getJSONArray("items").length()==4&&rejected.getJSONArray("items").getJSONObject(1).getJSONArray("excluded").length()==1);
                System.out.println("invalid occurrence rejected atomically OK");
                JSONObject session=Sync.receive(local,rejected);
                JSONObject empty=new JSONObject().put("format",1).put("kind","empty");
                double t=java.time.Instant.parse("2027-03-07T15:30:23Z").getEpochSecond()+0.25;
                JSONObject timed=new JSONObject().put("frequency","Weekly").put("allDay",false).put("zone","America/New_York")
                    .put("first","2027-03-07").put("last","2027-03-07").put("begin",t).put("finish",t+3600);
                session.getJSONArray("ops").put(new JSONObject().put("id",id()).put("action","schedule")
                    .put("title","DST").put("category","Personal").put("payload",timed.toString()));
                JSONObject before=backend(args,Sync.merge(session,rejected,empty));
                session=Sync.receive(session,before);
                JSONObject original=before.getJSONArray("items").getJSONObject(4);
                double start=t+7*86400-3600;
                timed.put("frequency","None").put("zone","Asia/Seoul").put("first","2027-03-14").put("last","2027-03-15")
                    .put("begin",start).put("finish",start+3600).put("stamp",original.getString("stamp"))
                    .put("details",data.getJSONObject("details").put("prior",original.getString("detailStamp")));
                session.getJSONArray("ops").put(new JSONObject().put("id",id()).put("action","detach").put("item",original.getString("id"))
                    .put("title","DST changed").put("category","Personal").put("day","2027-03-14").put("payload",timed.toString()));
                JSONObject after=backend(args,Sync.merge(session,before,empty));
                check(after.getJSONArray("items").getJSONObject(5).getDouble("begin")==start);
                check("2027-03-14".equals(after.getJSONArray("items").getJSONObject(4).getJSONArray("excluded").getString(0)));
                System.out.println("DST and overnight timed occurrence OK");
            }
            if(snap.optInt("mobileVersion")>=17){
                check(!pr.has("sharedNotes")&&pr.getLong("lifetime")==1500&&pr.getJSONObject("daily").length()==1);
                String[] notes=Arrays.copyOf(args,4);notes[1]+=".notes";notes[3]="--notes";
                JSONObject first=backend(notes,null),research=first.getJSONArray("projects").getJSONObject(0);
                JSONArray values=new JSONArray(research.getJSONArray("sharedNotes").toString()).put(1,"new").put(5,"idea");
                JSONObject session=Sync.receive(Sync.empty(),first);
                session.getJSONArray("ops").put(Sync.noteEdit(research,values).put("id",id()));
                JSONObject outgoing=Sync.merge(session,first,new JSONObject().put("format",1).put("kind","empty"));
                JSONObject disabled=new JSONObject(first.toString());
                disabled.getJSONArray("projects").getJSONObject(0).remove("notesToken");
                check(Sync.merge(session,disabled,outgoing).getJSONArray("operations").length()==0);
                JSONObject held=Sync.receive(session,disabled);
                check(held.getJSONArray("ops").length()==0&&held.getJSONObject("noteDrafts").length()==1);
                JSONObject updated=backend(notes,outgoing);
                check(updated.getJSONArray("projects").getJSONObject(0).getJSONArray("sharedNotes").toString().equals(values.toString()));
                session=Sync.receive(session,updated);
                session.getJSONArray("ops").put(Sync.noteEdit(research,values.put(1,"stale")).put("id",id()));
                JSONObject conflict=backend(notes,Sync.merge(session,updated,new JSONObject().put("format",1).put("kind","empty")));
                check(Sync.receive(session,conflict).getJSONArray("rejected").length()==1);
                check("new".equals(conflict.getJSONArray("projects").getJSONObject(0).getJSONArray("sharedNotes").getString(1)));
                System.out.println("shared research notes, stale edit and private default OK");
            }
        }
    }
}
