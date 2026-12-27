package io.github.lunarjg.winterplanner;

import android.app.*;
import android.content.*;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import java.time.*;
import java.time.format.DateTimeFormatter;
import java.util.*;
import org.json.*;

/** Device-only notification rules keyed by stable planner IDs. No title is sent to a server. */
public final class Alerts extends BroadcastReceiver {
    private static final String CHANNEL="planner_dates", FIRE="io.github.lunarjg.winterplanner.DUE";
    private static final long GRACE=60*60*1000L;
    private static final int ASK=37;
    private static final DateTimeFormatter WHEN=DateTimeFormatter.ofPattern("M월 d일 HH:mm");
    private static SharedPreferences prefs(Context c){return c.getSharedPreferences("event-alerts",0);}
    static boolean has(Context c,String id){return prefs(c).contains(id);}
    static boolean eligible(JSONObject item){
        return item!=null&&!item.isNull("startDay")&&"None".equals(item.optString("frequency","None"))&&
            !Arrays.asList("Completed","Cancelled").contains(item.optString("status"));
    }
    static long trigger(JSONObject item,int lead,ZoneId zone){
        if(!eligible(item))return 0;
        if(item.optBoolean("allDay",true))
            return LocalDate.parse(item.optString("startDay")).minusDays(lead/1440).atTime(9,0).atZone(zone).toInstant().toEpochMilli();
        return item.optLong("begin")*1000L-lead*60000L;
    }
    private static PendingIntent alarm(Context c,String id){
        Intent i=new Intent(c,Alerts.class).setAction(FIRE).setData(Uri.fromParts("planner",id,null));
        return PendingIntent.getBroadcast(c,0,i,PendingIntent.FLAG_IMMUTABLE);
    }
    private static void schedule(Context c,String id,long time){
        c.getSystemService(AlarmManager.class).setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,time,alarm(c,id));
    }
    static void cancel(Context c,String id){
        prefs(c).edit().remove(id).apply();
        c.getSystemService(AlarmManager.class).cancel(alarm(c,id));
        c.getSystemService(NotificationManager.class).cancel(id,1);
    }
    private static boolean allowed(Context c){
        NotificationManager nm=c.getSystemService(NotificationManager.class);
        NotificationChannel channel=nm.getNotificationChannel(CHANNEL);
        return nm.areNotificationsEnabled()&&(channel==null||channel.getImportance()!=NotificationManager.IMPORTANCE_NONE);
    }
    static void pick(Planner p,JSONObject item){
        if(!eligible(item)){p.toast("날짜가 있는 단일 일정에만 알림을 설정할 수 있습니다.");return;}
        String id=item.optString("id");
        boolean all=item.optBoolean("allDay",true);
        String[] labels=all?new String[]{"당일 오전 9시","전날 오전 9시","이틀 전 오전 9시"}:
            new String[]{"시작할 때","10분 전","30분 전","1시간 전","하루 전"};
        int[] leads=all?new int[]{0,1440,2880}:new int[]{0,10,30,60,1440};
        AlertDialog.Builder dlg=new AlertDialog.Builder(p).setTitle("휴대폰 알림 · "+item.optString("title"))
            .setItems(labels,(d,i)->{
                p.alertId=id;p.alertLead=leads[i];
                if(Build.VERSION.SDK_INT>=33&&p.checkSelfPermission("android.permission.POST_NOTIFICATIONS")!=0)
                    p.requestPermissions(new String[]{"android.permission.POST_NOTIFICATIONS"},ASK);
                else confirm(p);
            }).setNegativeButton("닫기",null);
        if(has(p,id))dlg.setNeutralButton("알림 해제",(d,i)->{cancel(p,id);p.render();});
        dlg.show();
    }
    static void permission(Planner p,int request){if(request==ASK)confirm(p);}
    private static void confirm(Planner p){
        if(p.alertId==null)return;
        String id=p.alertId;p.alertId=null;
        if(!allowed(p)){
            new AlertDialog.Builder(p).setMessage("기기 설정에서 Winter Planner 알림을 허용한 후 다시 선택하세요.")
                .setNegativeButton("닫기",null).setPositiveButton("설정",(d,i)->p.startActivity(
                    new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE,p.getPackageName()))).show();
            return;
        }
        try{
            JSONObject item=p.calendar.find(id);
            if(!eligible(item)){p.toast("일정이 변경되었습니다.");return;}
            long time=trigger(item,p.alertLead,ZoneId.systemDefault());
            if(time<=System.currentTimeMillis()){p.toast("이미 지난 시각입니다. 다른 알림을 선택하세요.");return;}
            put(p,item,p.alertLead,time);p.toast(format(time)+" 알림 예약");p.render();
        }catch(Exception e){p.problem(e);}
    }
    static long expires(JSONObject rule,ZoneId zone)throws Exception{
        if(rule.optBoolean("all"))return LocalDate.parse(rule.getString("day")).plusDays(1)
            .atStartOfDay(zone).toInstant().toEpochMilli();
        return rule.getLong("when")+rule.getInt("lead")*60000L+GRACE;
    }
    static void put(Context c,JSONObject item,int lead,long time)throws Exception{
        put(c,item,lead,time,false);
    }
    private static void put(Context c,JSONObject item,int lead,long time,boolean force)throws Exception{
        String id=item.getString("id");
        String value=new JSONObject().put("when",time).put("lead",lead).put("title",item.getString("title"))
            .put("day",item.getString("startDay")).put("all",item.optBoolean("allDay",true)).toString();
        if(!force&&value.equals(prefs(c).getString(id,null)))return;
        schedule(c,id,time);prefs(c).edit().putString(id,value).apply();
    }
    private static String format(long time){return WHEN.format(Instant.ofEpochMilli(time).atZone(ZoneId.systemDefault()));}
    static String label(Context c,String id){
        try{return format(new JSONObject(prefs(c).getString(id,"{}")).getLong("when"));}
        catch(Exception e){return "";}
    }
    static List<String> ids(Context c){
        List<String> ids=new ArrayList<>(prefs(c).getAll().keySet());
        ids.sort(Comparator.comparingLong(id->{
            try{return new JSONObject(prefs(c).getString(id,"{}")).getLong("when");}catch(Exception e){return Long.MAX_VALUE;}
        }));
        return ids;
    }
    static void reconcile(Planner p,boolean force){
        for(String id:prefs(p).getAll().keySet()){
            try{
                JSONObject item=p.calendar.find(id);
                if(!eligible(item)){cancel(p,id);continue;}
                JSONObject old=new JSONObject(prefs(p).getString(id,"{}"));
                int lead=old.getInt("lead");
                boolean all=item.optBoolean("allDay",true);
                if(all!=old.optBoolean("all"))lead=0;
                long time=trigger(item,lead,ZoneId.systemDefault());
                old.put("when",time).put("lead",lead).put("all",all).put("day",item.getString("startDay"));
                if(System.currentTimeMillis()>=expires(old,ZoneId.systemDefault()))cancel(p,id);
                else put(p,item,lead,time,force);
            }catch(Exception ignored){/* Preserve rules if the system service is temporarily unavailable. */}
        }
    }
    @Override public void onReceive(Context c,Intent intent){
        boolean firing=FIRE.equals(intent.getAction());
        for(String id:prefs(c).getAll().keySet()){
            if(firing&&(intent.getData()==null||!id.equals(intent.getData().getSchemeSpecificPart())))continue;
            try{
                JSONObject rule=new JSONObject(prefs(c).getString(id,"{}"));
                long time=rule.getLong("when"),now=System.currentTimeMillis();
                if(rule.optBoolean("all")){
                    time=LocalDate.parse(rule.getString("day")).minusDays(rule.getInt("lead")/1440)
                        .atTime(9,0).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli();
                    prefs(c).edit().putString(id,rule.put("when",time).toString()).apply();
                }
                if(time>now){schedule(c,id,time);continue;}
                if(now<expires(rule,ZoneId.systemDefault())&&allowed(c)){
                    NotificationManager nm=c.getSystemService(NotificationManager.class);
                    nm.createNotificationChannel(new NotificationChannel(CHANNEL,"일정 알림",NotificationManager.IMPORTANCE_HIGH));
                    Intent open=new Intent(c,Planner.class).setAction(Widgets.OPEN+rule.getString("day"));
                    PendingIntent click=PendingIntent.getActivity(c,0,open,PendingIntent.FLAG_IMMUTABLE);
                    boolean hide=c.getSharedPreferences("links",0).getBoolean("hide",false);
                    Notification notice=new Notification.Builder(c,CHANNEL).setSmallIcon(R.drawable.ic_calendar)
                        .setContentTitle(hide?"Winter Planner":rule.getString("title"))
                        .setContentText(rule.getString("day")+" · 달력에서 보기")
                        .setVisibility(Notification.VISIBILITY_PRIVATE).setAutoCancel(true).setContentIntent(click).build();
                    nm.notify(id,1,notice);
                }
                prefs(c).edit().remove(id).apply();
            }catch(Exception ignored){/* Retain the rule for a later retry. */}
        }
    }
}
