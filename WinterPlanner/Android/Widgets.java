package io.github.lunarjg.winterplanner;

import android.app.PendingIntent;
import android.appwidget.*;
import android.content.*;
import android.graphics.Color;
import android.os.Bundle;
import android.view.View;
import android.widget.RemoteViews;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.util.Locale;
import org.json.*;

public abstract class Widgets extends AppWidgetProvider {
    public static final class Agenda extends Widgets {}
    public static final class Month extends Widgets {}
    static final String OPEN="io.github.lunarjg.winterplanner.WIDGET.";
    private static final int[] WEEK={R.id.weekday0,R.id.weekday1,R.id.weekday2,R.id.weekday3,R.id.weekday4,R.id.weekday5,R.id.weekday6};
    private static final int[] ROWS={R.id.row0,R.id.row1,R.id.row2,R.id.row3,R.id.row4,R.id.row5};
    private static final int[] DAYS={
        R.id.day0,R.id.day1,R.id.day2,R.id.day3,R.id.day4,R.id.day5,R.id.day6,
        R.id.day7,R.id.day8,R.id.day9,R.id.day10,R.id.day11,R.id.day12,R.id.day13,
        R.id.day14,R.id.day15,R.id.day16,R.id.day17,R.id.day18,R.id.day19,R.id.day20,
        R.id.day21,R.id.day22,R.id.day23,R.id.day24,R.id.day25,R.id.day26,R.id.day27,
        R.id.day28,R.id.day29,R.id.day30,R.id.day31,R.id.day32,R.id.day33,R.id.day34,
        R.id.day35,R.id.day36,R.id.day37,R.id.day38,R.id.day39,R.id.day40,R.id.day41,
    };
    private static SharedPreferences cache(Context c){
        return c.getSharedPreferences("widget",Context.MODE_PRIVATE);
    }
    static void save(Context c,String data) throws JSONException {
        if(data.length()>400000)throw new JSONException("위젯 데이터가 너무 큽니다.");
        new JSONObject(data);
        if(!data.equals(cache(c).getString("agenda",""))){
            cache(c).edit().putString("agenda",data).apply();
        }
        refresh(c);
    }
    static void refresh(Context c){
        AppWidgetManager m=AppWidgetManager.getInstance(c);
        for(Class<?> type:new Class<?>[]{Agenda.class,Month.class}){
            int[] ids=m.getAppWidgetIds(new ComponentName(c,type));
            for(int id:ids)draw(c,m,id,type==Month.class);
        }
    }
    static boolean pin(Context c,String mode){
        AppWidgetManager m=AppWidgetManager.getInstance(c);
        return m.isRequestPinAppWidgetSupported()&&m.requestPinAppWidget(
            new ComponentName(c,mode.equals("month")?Month.class:Agenda.class),null,null);
    }
    private static PendingIntent open(Context c,String route){
        Intent intent=new Intent(c,Planner.class).setAction(OPEN+route);
        return PendingIntent.getActivity(c,0,intent,PendingIntent.FLAG_IMMUTABLE);
    }
    @Override public void onUpdate(Context c,AppWidgetManager m,int[] ids){
        for(int id:ids)draw(c,m,id,this instanceof Month);
    }
    @Override public void onAppWidgetOptionsChanged(Context c,AppWidgetManager m,int id,Bundle options){
        draw(c,m,id,this instanceof Month);
    }
    @Override public void onReceive(Context c,Intent intent){
        String action=intent.getAction();
        if(Intent.ACTION_DATE_CHANGED.equals(action)||Intent.ACTION_TIME_CHANGED.equals(action)||
            Intent.ACTION_TIMEZONE_CHANGED.equals(action))onUpdate(c,AppWidgetManager.getInstance(c),
            AppWidgetManager.getInstance(c).getAppWidgetIds(new ComponentName(c,getClass())));
        else super.onReceive(c,intent);
    }
    private static void draw(Context c,AppWidgetManager m,int id,boolean month){
        m.updateAppWidget(id,views(c,m,id,month));
    }
    static RemoteViews views(Context c,AppWidgetManager m,int id,boolean month){
        JSONObject data;
        try {data=new JSONObject(cache(c).getString("agenda","{}"));}
        catch(JSONException e){data=new JSONObject();}
        LocalDate today=LocalDate.now();
        boolean linked=data.optBoolean("linked");
        String pattern=month?"yyyy년 M월":"M월 d일 EEEE";

        SharedPreferences settings=c.getSharedPreferences("links",0);
        boolean dark=settings.getBoolean("dark",true),hide=settings.getBoolean("hide",false);
        RemoteViews v=new RemoteViews(c.getPackageName(),month?(dark?R.layout.month:R.layout.month_light)
            :(dark?R.layout.agenda:R.layout.agenda_light));
        int ink=dark?0xfff5f5f7:0xff202124,contrast=dark?Color.BLACK:Color.WHITE;
        int accent=Appearance.display(Appearance.selected(settings),dark);
        v.setTextColor(R.id.plus,contrast);
        v.setTextColor(R.id.headline,accent);v.setTextColor(R.id.footer,accent);
        v.setInt(R.id.plus,"setBackgroundColor",accent);
        v.setTextViewText(R.id.headline,today.format(DateTimeFormatter.ofPattern(pattern,Locale.KOREAN)));
        v.setOnClickPendingIntent(R.id.panel,open(c,"today"));
        v.setOnClickPendingIntent(R.id.plus,open(c,"add"));
        String footer=linked?data.optString("footer"):"앱에서 Mac 일정을 불러오세요";
        JSONObject days=data.optJSONObject("days");
        if(days==null)days=new JSONObject();
        if(month){
            if(linked&&!days.has(today.toString()))footer="앱에서 일정을 새로고침하세요";
            int offset=settings.getBoolean("monday",false)?1:0;
            for(int i=0;i<7;i++){
                v.setTextViewText(WEEK[i],String.valueOf("일월화수목금토".charAt((i+offset)%7)));
                v.setTextColor(WEEK[i],dark?0xffc6c6cc:0xff55555a);
            }
            boolean roomy=m.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT,0)>=335;
            int start=(today.withDayOfMonth(1).getDayOfWeek().getValue()-offset)%7;
            for(int i=0;i<42;i++){
                int day=i-start+1,cell=DAYS[i];
                boolean inside=day>=1&&day<=today.lengthOfMonth();
                v.setViewVisibility(cell,inside?View.VISIBLE:View.INVISIBLE);
                if(!inside)continue;
                LocalDate date=today.withDayOfMonth(day);
                boolean selected=date.equals(today);
                JSONObject row=days.optJSONObject(date.toString());
                int n=row==null?0:row.optInt("count");
                JSONArray lines=row==null?null:row.optJSONArray("lines");
                boolean detail=roomy&&lines!=null&&lines.length()>0&&!settings.getBoolean("hide",false);
                String title=detail?lines.optString(0).replaceFirst("^.*?  ",""):"";
                v.setTextViewText(cell,day+(detail?"\n"+title:n>0?"·":""));
                v.setContentDescription(cell,day+"일"+(row==null?"":", 일정 "+n+"건"));
                v.setTextColor(cell,selected?contrast:n>0?accent:(i+offset)%7==0?(dark?0xffffbfb6:0xffba2727):ink);
                v.setInt(cell,"setBackgroundColor",selected?accent:Color.TRANSPARENT);
                v.setOnClickPendingIntent(cell,open(c,date.toString()));
            }
        }else{
            JSONObject info=days.optJSONObject(today.toString());
            JSONArray lines=info==null||hide?null:info.optJSONArray("lines");
            JSONArray routes=info==null||hide?null:info.optJSONArray("routes");
            int count=info==null?0:info.optInt("count");
            int height=m.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT,140);
            float font=Math.max(1f,c.getResources().getConfiguration().fontScale);
            int slots=Math.min(6,Math.max(1,(int)((height-78)/(23*font))));
            int visible=Math.min(slots,lines==null?0:lines.length());
            for(int i=0;i<ROWS.length;i++){
                String text=i<visible?lines.optString(i):i!=0?"":
                    !linked?"Winter Planner":info==null?"앱에서 일정을 새로고침하세요":
                    count==0?"오늘은 예정된 일정이 없습니다":count+"건 · 제목 숨김";
                v.setViewVisibility(ROWS[i],text.isEmpty()?View.GONE:View.VISIBLE);
                v.setTextViewText(ROWS[i],text);
                v.setTextColor(ROWS[i],ink);
                v.setOnClickPendingIntent(ROWS[i],open(c,i<visible&&routes!=null?routes.optString(i,"today"):"today"));
            }
            if(count>visible&&visible>0)footer="외 "+(count-visible)+"건 · "+footer;
        }
        v.setTextViewText(R.id.footer,footer);
        return v;
    }
}
