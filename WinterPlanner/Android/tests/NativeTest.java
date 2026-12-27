package io.github.lunarjg.winterplanner;
import org.junit.*;
import org.junit.runner.RunWith;
import static org.junit.Assert.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.ShadowAlertDialog;
import android.widget.*;
import android.app.*;
import android.view.*;
import java.time.*;
import org.json.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk={26,34,35})
public class NativeTest {
    private String text(View v){
        if(v instanceof TextView)return ((TextView)v).getText().toString()+" ";
        StringBuilder s=new StringBuilder();
        if(v instanceof ViewGroup)for(int i=0;i<((ViewGroup)v).getChildCount();i++)s.append(text(((ViewGroup)v).getChildAt(i)));
        return s.toString();
    }
    private EditText input(View v){
        if(v instanceof EditText)return (EditText)v;
        if(v instanceof ViewGroup)for(int i=0;i<((ViewGroup)v).getChildCount();i++){
            EditText x=input(((ViewGroup)v).getChildAt(i));if(x!=null)return x;
        }
        return null;
    }
    private View button(View v,String title){
        if(title.contentEquals(v.getContentDescription()==null?"":v.getContentDescription()))return v;
        if(v instanceof TextView&&title.contentEquals(((TextView)v).getText()))return v;
        if(v instanceof ViewGroup)for(int i=0;i<((ViewGroup)v).getChildCount();i++){
            View hit=button(((ViewGroup)v).getChildAt(i),title);if(hit!=null)return hit;
        }
        return null;
    }
    private String uuid(){return java.util.UUID.randomUUID().toString().toUpperCase(java.util.Locale.ROOT);}
    @Test public void reviewRejectedChange()throws Exception{
        Application app=RuntimeEnvironment.getApplication();
        app.getSharedPreferences("links",0).edit().putBoolean("checkDaily",false).commit();
        Planner p=Robolectric.buildActivity(Planner.class).setup().get();
        String original=uuid(),editID=uuid(),date=LocalDate.now().toString();
        JSONObject item=new JSONObject().put("id",original).put("title","Mac 원본").put("category","Personal")
            .put("frequency","None").put("allDay",true).put("startDay",date).put("stamp","new").put("status","Confirmed");
        JSONObject details=new JSONObject().put("task",true).put("priority","High").put("color","FFFFFF").put("estimate",2);
        JSONObject d=new JSONObject().put("allDay",true).put("first",date).put("last",date).put("zone","Asia/Seoul")
            .put("frequency","None").put("stamp","old").put("details",details);
        JSONObject op=new JSONObject().put("id",editID).put("item",original).put("action","edit").put("title","휴대폰 초안")
            .put("category","Personal").put("payload",d.toString());
        JSONObject snap=new JSONObject().put("mobileVersion",18).put("format",1).put("kind","mobile-snapshot")
            .put("pair",uuid()).put("asOf",date).put("dailySeconds",new JSONObject()).put("zone","Asia/Seoul")
            .put("receipts",new JSONObject().put(editID,"원본 변경")).put("items",new JSONArray().put(item));
        for(String key:new String[]{"trash","projects","goals","agenda"})snap.put(key,new JSONArray());
        JSONObject local=Sync.empty().put("deviceNotes",new JSONObject().put(original,"기기 전용"));
        local.getJSONArray("ops").put(op);
        p.local=Sync.receive(local,snap);
        assertEquals(1,ChangeReview.unread(p.local));
        p.go(4);button(p.body,"연동").performClick();
        button(p.body,"확인할 변경 · 1").performClick();
        ShadowAlertDialog.getLatestAlertDialog().getListView().performItemClick(null,0,0);
        AlertDialog review=ShadowAlertDialog.getLatestAlertDialog();
        String content=text(review.getWindow().getDecorView());
        assertTrue(content,content.contains("휴대폰 초안")&&content.contains("Mac 원본"));
        review.getButton(-1).performClick();
        Shadows.shadowOf(android.os.Looper.getMainLooper()).idle();
        AlertDialog edit=ShadowAlertDialog.getLatestAlertDialog();
        assertEquals("휴대폰 초안",input(edit.getWindow().getDecorView()).getText().toString());
        edit.getButton(-2).performClick();
        Shadows.shadowOf(android.os.Looper.getMainLooper()).idle();
        assertEquals(0,p.local.getJSONArray("ops").length());assertEquals(1,ChangeReview.unread(p.local));
        p.calendar.recover(ChangeReview.draft(p.local,op));
        ShadowAlertDialog.getLatestAlertDialog().getButton(-1).performClick();
        assertEquals(0,ChangeReview.unread(p.local));
        JSONObject copy=p.local.getJSONArray("ops").getJSONObject(0);
        assertEquals("schedule",copy.getString("action"));assertFalse(copy.has("item"));
        assertNotEquals(editID,copy.getString("id"));
        assertFalse(copy.toString().contains("기기 전용"));
        assertEquals("기기 전용",p.local.getJSONObject("deviceNotes").getString(copy.getString("id")));
        assertEquals("Mac 원본",p.calendar.find(original).getString("title"));
        assertEquals("FFFFFF",new JSONObject(copy.getString("payload")).getJSONObject("details").getString("color"));
        JSONObject backup=new JSONObject(p.local.toString()).put("kind","mobile-session").put("format",1);
        JSONObject prior=Sync.receive(local,snap);
        for(String state:new String[]{"seen",""}){
            ChangeReview.mark(prior,editID,state);
            JSONObject merged=Sync.restore(prior,backup);
            assertEquals("copy/"+copy.getString("id"),ChangeReview.state(merged,editID));
            assertEquals(1,merged.getJSONArray("ops").length());
        }
        ChangeReview.mark(prior,editID,"copy/"+uuid());
        try{Sync.restore(prior,backup);fail("duplicate recovery accepted");}catch(IllegalArgumentException expected){}
        JSONObject restored=Sync.restore(Sync.restore(Sync.empty(),backup),backup);
        assertEquals(0,ChangeReview.unread(restored));
        assertEquals(1,restored.getJSONArray("ops").length());assertEquals(1,restored.getJSONArray("rejected").length());
        JSONObject outgoing=Sync.merge(restored,snap,new JSONObject().put("kind","empty").put("format",1));
        assertEquals(1,outgoing.getJSONArray("operations").length());
        assertFalse(outgoing.toString().contains("기기 전용"));
        assertFalse(outgoing.toString().contains(editID));
    }
    @Test public void icsSelectionAndStats()throws Exception{
        String file="BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nSUMMARY:연구\\,\r\n 모임\r\nDTSTART;VALUE=DATE:20270301\r\nDTEND;VALUE=DATE:20270303\r\nDESCRIPTION:private\r\nEND:VEVENT\r\n"
            +"BEGIN:VEVENT\nDTSTART:20270301T230000Z\nDTEND;TZID=Asia/Seoul:20270302T093000\nBEGIN:VALARM\nSUMMARY:alarm\nEND:VALARM\nEND:VEVENT\n"
            +"BEGIN:VEVENT\nDTSTART:20270301\nRRULE:FREQ=DAILY\nEND:VEVENT\nEND:VCALENDAR\n"
            +"BEGIN:VCALENDAR\nBEGIN:VEVENT\nDTSTART:20270301\nEND:VEVENT\nMETHOD:CANCEL\nEND:VCALENDAR";
        ICalendar data=new ICalendar(file.getBytes("UTF-8"),ZoneId.of("Asia/Seoul"));
        assertEquals(2,data.rows.length());assertEquals(2,data.skipped);
        assertEquals("연구,모임",data.rows.getJSONObject(0).getString("title"));
        assertEquals("2027-03-02",data.rows.getJSONObject(0).getString("last"));
        JSONObject timed=data.rows.getJSONObject(1);
        assertEquals("2027-03-02",timed.getString("first"));assertEquals(5400,timed.getLong("finish")-timed.getLong("begin"));
        JSONObject notes=new JSONObject();
        JSONArray result=CalendarScreen.copies(data.rows,new boolean[]{true,false},java.util.Collections.emptyList(),false,notes);
        assertFalse(result.toString().contains("private"));assertEquals("private",notes.getString(result.getJSONObject(0).getString("id")));
        JSONObject days=new JSONObject().put("2028-02-29",80).put("2028-03-01",17);
        assertEquals(80,Study.sum(days,LocalDate.parse("2028-02-01"),LocalDate.parse("2028-03-01")));
    }
    @Test public void copySelection()throws Exception{
        JSONObject day=new JSONObject().put("title","A").put("first","2027-01-01").put("last","2027-01-01")
            .put("allDay",true).put("begin",1234).put("finish",1235);
        JSONObject timed=new JSONObject(day.toString()).put("allDay",false);
        JSONArray rows=new JSONArray().put(day).put(timed).put(day).put(timed);
        boolean[] checked={true,true,true,false};
        java.util.List<JSONObject> existing=java.util.Collections.singletonList(timed);
        assertEquals(1,CalendarScreen.copies(rows,checked,existing,false).length());
        assertEquals(3,CalendarScreen.copies(rows,checked,existing,true).length());
    }
    @Test public void migrationAndSeriesZone()throws Exception{
        JSONObject item=new JSONObject().put("id","event").put("color","FFFFFF").put("task",true)
            .put("eventZone","Unknown/Zone");
        JSONObject occurrence=new JSONObject().put("time",Instant.parse("2027-01-01T23:30:00Z").getEpochSecond());
        assertNull(CalendarScreen.exceptionDate(item,occurrence));
        item.put("eventZone","Asia/Seoul");
        assertEquals("2027-01-02",CalendarScreen.exceptionDate(item,occurrence));
        JSONObject snapshot=new JSONObject().put("mobileVersion",15).put("items",new JSONArray().put(item));
        JSONObject local=Sync.empty().put("snapshot",snapshot).put("legacyDetails",
            new JSONObject().put("event",new JSONObject().put("color","000000").put("task",false)));
        assertEquals("000000",Events.project(local,LocalDate.now()).getJSONArray("items").getJSONObject(0).getString("color"));
        snapshot.put("mobileVersion",16);item.put("detailStamp","current");
        JSONObject current=Events.project(local,LocalDate.now()).getJSONArray("items").getJSONObject(0);
        assertEquals("FFFFFF",current.getString("color"));assertTrue(current.getBoolean("task"));
    }
    @Test public void colorsAndIntervals()throws Exception{
        Application app=RuntimeEnvironment.getApplication();
        app.getSharedPreferences("links",0).edit().putBoolean("checkDaily",false).putBoolean("dark",true).commit();
        Planner p=Robolectric.buildActivity(Planner.class).setup().get();
        p.go(4);
        for(String name:Appearance.names)assertNotNull(name,button(p.body,name));
        button(p.body,"흰색").performClick();
        assertEquals(0xffffffff,p.green);
        assertEquals(0xffffffff,Appearance.selected(p.prefs));
        assertTrue(android.graphics.Color.luminance(Appearance.display(0xffffffff,false))<=.135);
        assertEquals(0xff8accad,Appearance.display(0xff21614d,true));
        p.go(0);p.calendar.editor(null,p.day,null);
        AlertDialog edit=ShadowAlertDialog.getLatestAlertDialog();View root=edit.getWindow().getDecorView();
        input(root).setText("하얀색 과제");button(root,"할 일로 관리").performClick();
        button(root,"오늘 화면에 D-Day 표시").performClick();
        button(root,"일정 색상 · 분류 기본색").performClick();
        AlertDialog picker=ShadowAlertDialog.getLatestAlertDialog();
        button(picker.getWindow().getDecorView(),"흰색").performClick();picker.getButton(-1).performClick();
        edit.getButton(-1).performClick();JSONObject row=p.projection.getJSONArray("items").getJSONObject(0);
        assertEquals(0xffffffff,p.calendar.color(row));assertTrue(row.getBoolean("task"));
        p.go(5);assertTrue(text(p.body),text(p.body).contains("D-Day"));
        p.prefs.edit().putBoolean("dark",false).commit();
        Planner light=Robolectric.buildActivity(Planner.class).setup().get();assertFalse(light.dark);
        assertEquals(0xffffffff,light.calendar.color(light.projection.getJSONArray("items").getJSONObject(0)));
        JSONObject clock=new JSONObject().put("interval",25).put("since",1000000L).put("elapsed",300);
        assertEquals(2200L,Study.focusEnd(clock));assertEquals(299,Study.restRemaining(clock,2201));
        clock.put("interval",50).put("round",300);
        assertEquals(4000L,Study.focusEnd(clock));assertEquals(599,Study.restRemaining(clock,4001));
    }
    @Test public void offlineStudyAndReminders()throws Exception{
        Application app=RuntimeEnvironment.getApplication();
        app.getSharedPreferences("links",0).edit().putBoolean("checkDaily",false).commit();
        Planner p=Robolectric.buildActivity(Planner.class).setup().get();
        p.enqueue(new JSONObject().put("action","link").put("book","leon").put("title","선형대수")
            .put("stages",6).put("from",2).put("through",5));
        p.go(1);assertTrue(text(p.body),text(p.body).contains("선형대수"));
        p.go(7);assertTrue(text(p.body),text(p.body).contains("0 / 4장"));
        LocalDate tomorrow=LocalDate.now().plusDays(1);
        JSONObject op=new JSONObject().put("action","add").put("title","제출").put("category","Deadline")
            .put("day",tomorrow.toString()).put("zone",ZoneId.systemDefault().getId());
        p.enqueue(op);p.go(5);
        assertTrue(text(p.body),text(p.body).contains("D−1"));
        String id=op.getString("id");
        JSONObject item=p.calendar.find(id);
        assertTrue(Alerts.eligible(item));
        long when=Alerts.trigger(item,0,ZoneId.systemDefault());
        assertEquals(tomorrow.atTime(9,0).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli(),when);
        Alerts.put(p,item,0,when);
        String before=Alerts.label(p,id);
        assertTrue(before.endsWith("09:00"));
        op.put("day",tomorrow.plusDays(1).toString());p.persist();
        assertNotEquals(before,Alerts.label(p,id));
        p.go(6);((LinearLayout)p.body.getChildAt(0)).getChildAt(2).performClick();
        assertTrue(text(p.body),text(p.body).contains("제출"));
        p.enqueue(new JSONObject().put("action","complete").put("item",id).put("before","Confirmed"));
        assertFalse(Alerts.has(p,id));
        JSONObject timed=new JSONObject().put("startDay",tomorrow.toString()).put("allDay",false).put("begin",2000000000);
        assertEquals(1999999400000L,Alerts.trigger(timed,10,ZoneId.of("Asia/Seoul")));
        JSONObject rule=new JSONObject().put("when",when).put("lead",1440).put("all",false);
        assertTrue(Alerts.expires(rule,ZoneId.systemDefault())>when+90*60000L);
        assertFalse(Alerts.eligible(timed.put("frequency","Weekly")));
        // Missed lead time during shutdown, event still in the future. Deliver once on boot.
        timed.put("frequency","None").put("id","late").put("title","회의");
        Alerts.put(p,timed,1440,System.currentTimeMillis()-90*60000L);
        Alerts receiver=new Alerts();
        receiver.onReceive(p,new android.content.Intent(android.content.Intent.ACTION_BOOT_COMPLETED));
        assertFalse(Alerts.has(p,"late"));
        NotificationManager nm=p.getSystemService(NotificationManager.class);
        assertEquals(1,nm.getActiveNotifications().length);
        assertEquals("회의",nm.getActiveNotifications()[0].getNotification().extras.getString(Notification.EXTRA_TITLE));
        receiver.onReceive(p,new android.content.Intent(android.content.Intent.ACTION_BOOT_COMPLETED));
        assertEquals(1,nm.getActiveNotifications().length);
    }
    @Test public void daylightSavingOccurrence()throws Exception{
        ZoneId zone=ZoneId.of("America/New_York");
        double begin=Instant.parse("2027-11-07T05:50:34Z").getEpochSecond()+.25;
        double end=Instant.parse("2027-11-07T06:10:11Z").getEpochSecond();
        JSONObject prior=new JSONObject().put("begin",begin).put("finish",end);
        assertEquals(begin,CalendarScreen.endpoint(prior,"begin",zone,LocalDateTime.parse("2027-11-07T01:50")),0);
        assertEquals(end,CalendarScreen.endpoint(prior,"finish",zone,LocalDateTime.parse("2027-11-07T01:10")),0);
        JSONObject first=new JSONObject().put("first","2027-03-14").put("time",Instant.parse("2027-03-13T15:30:00Z").getEpochSecond());
        JSONObject next=new JSONObject().put("first","2027-03-14").put("time",Instant.parse("2027-03-14T14:30:00Z").getEpochSecond());
        assertNotEquals(Events.occurrenceKey(first),Events.occurrenceKey(next));
    }
    @Test public void widgetOccurrence()throws Exception{
        Application app=RuntimeEnvironment.getApplication();
        app.getSharedPreferences("links",0).edit().putBoolean("checkDaily",false).putBoolean("dark",false).commit();
        Planner p=Robolectric.buildActivity(Planner.class).setup().get();
        String date=p.day.toString(),id=java.util.UUID.randomUUID().toString().toUpperCase(java.util.Locale.ROOT);
        JSONObject item=new JSONObject().put("id",id).put("title","주간 회의").put("category","Personal")
            .put("allDay",true).put("frequency","Weekly").put("stamp","original").put("detailStamp","details")
            .put("eventZone","Asia/Seoul").put("status","Confirmed").put("startDay",p.day.minusWeeks(1).toString());
        JSONObject row=new JSONObject().put("item",id).put("first",date).put("last",date);
        JSONObject snap=new JSONObject().put("mobileVersion",18).put("items",new JSONArray().put(item))
            .put("agenda",new JSONArray().put(row)).put("zone",ZoneId.systemDefault().getId());
        p.local=Sync.empty().put("snapshot",snap);p.render();
        JSONObject widget=Events.widget(p.local,p.projection,false);
        String route=widget.getJSONObject("days").getJSONObject(date).getJSONArray("routes").getString(0);
        assertEquals(date+"/"+id+"/"+date,route);
        assertFalse(Events.widget(p.local,p.projection,true).toString().contains(id));
        Widgets.save(p,widget.toString());
        android.appwidget.AppWidgetManager manager=android.appwidget.AppWidgetManager.getInstance(p);
        for(boolean dark:new boolean[]{false,true}){
            p.prefs.edit().putBoolean("dark",dark).commit();
            RemoteViews view=Widgets.views(p,manager,100,false);
            assertEquals(dark?R.layout.agenda:R.layout.agenda_light,view.getLayoutId());
            assertTrue(text(view.apply(p,new FrameLayout(p))).contains("주간 회의"));
            assertNotNull(Widgets.views(p,manager,100,true).apply(p,new FrameLayout(p)));
        }
        p.prefs.edit().putBoolean("hide",true).commit();
        assertFalse(text(Widgets.views(p,manager,100,false).apply(p,new FrameLayout(p))).contains("주간 회의"));
        p.prefs.edit().putBoolean("hide",false).commit();
        p.onNewIntent(new android.content.Intent().setAction(Widgets.OPEN+route));
        AlertDialog actions=ShadowAlertDialog.getLatestAlertDialog();
        assertTrue(actions.getListView().getItemAtPosition(0).toString().startsWith("이 회차만 수정"));
        actions.getListView().performItemClick(null,0,0);
        AlertDialog edit=ShadowAlertDialog.getLatestAlertDialog();
        input(edit.getWindow().getDecorView()).setText("변경 회의");edit.getButton(-1).performClick();
        JSONObject op=p.local.getJSONArray("ops").getJSONObject(0);
        assertEquals("detach",op.getString("action"));assertEquals(date,op.getString("day"));
        assertEquals(1,p.projection.getJSONArray("agenda").length());
        assertEquals("변경 회의",p.calendar.find(op.getString("id")).getString("title"));
        assertTrue(p.calendar.find(id).getBoolean("pending"));
    }
    @Test public void nativeScreens()throws Exception{
        Application app=RuntimeEnvironment.getApplication();
        app.getSharedPreferences("links",0).edit().putBoolean("checkDaily",false).commit();
        Planner p=Robolectric.buildActivity(Planner.class).setup().get();
        assertTrue(text(p.body),text(p.body).contains("오늘"));
        LocalDate initial=p.day;p.calendar.shift(1);assertEquals(initial.plusMonths(1),p.day);p.day=initial;p.render();
        p.prefs.edit().putString("template","기존 템플릿").commit();assertEquals("기존 템플릿",p.calendar.templates().get(0));
        p.calendar.editor(null,p.day,null);
        AlertDialog dialog=ShadowAlertDialog.getLatestAlertDialog();
        input(dialog.getWindow().getDecorView()).setText("수학 공부");
        dialog.getButton(-1).performClick();
        assertTrue(text(p.body),text(p.body).contains("수학 공부"));
        assertEquals(1,p.local.getJSONArray("ops").length());
        assertEquals(7,p.nav.getChildCount());
        for(int i=0;i<7;i++){
            String[] pages={"달력","오늘","계획","목표","프로젝트","Focus","통계"};
            assertEquals(pages[i],p.nav.getChildAt(i).getContentDescription());
            p.nav.getChildAt(i).performClick();
            assertTrue(text(p.header),text(p.header).contains(pages[i])||text(p.body).contains(pages[i]));
            if(i==1)assertTrue(text(p.body).contains("오늘 집중 시간"));
            String body=text(p.body);
            assertFalse(body,body.contains("오류가 발생"));
            assertFalse(body,body.trim().isEmpty());
        }
        p.go(4);
        for(int i=0;i<5;i++){
            ((LinearLayout)p.body.getChildAt(0)).getChildAt(i).performClick();
            assertFalse(text(p.body),text(p.body).contains("오류가 발생"));
        }
        p.onBackPressed();assertEquals(3,p.tab);
        p.calendar.quick();
        AlertDialog quick=ShadowAlertDialog.getLatestAlertDialog();
        input(quick.getWindow().getDecorView()).setText("매주 월요일 14:00~16:00 미적분");
        quick.getButton(-1).performClick();
        AlertDialog draft=ShadowAlertDialog.getLatestAlertDialog();
        assertEquals("미적분",input(draft.getWindow().getDecorView()).getText().toString());
        assertTrue(text(draft.getWindow().getDecorView()).contains("14:00"));
        draft.dismiss();
        Planner q=Robolectric.buildActivity(Planner.class).setup().get();
        assertTrue(text(q.body),text(q.body).contains("수학 공부"));
        for(int i=0;i<3;i++){
            q.mode=i;q.render();
            assertTrue(text(q.body),text(q.body).contains("수학 공부"));
        }
    }
}
