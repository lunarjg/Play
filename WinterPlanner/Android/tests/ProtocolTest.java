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
    }
}
