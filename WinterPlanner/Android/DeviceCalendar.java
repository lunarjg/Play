package io.github.lunarjg.winterplanner;

import android.app.Activity;
import android.content.*;
import android.database.Cursor;
import android.net.Uri;
import android.provider.CalendarContract;
import android.provider.CalendarContract.Instances;
import android.provider.CalendarContract.Events;
import java.time.*;
import org.json.*;

final class DeviceCalendar {
    private static final String[] FIELDS = { Instances.TITLE, Instances.BEGIN, Instances.END,
        Instances.ALL_DAY, Instances.CALENDAR_DISPLAY_NAME, Instances.EVENT_ID };

    // Read only the visible calendars and the requested month. The system
    // expands recurring events and applies its exceptions for us.
    static String read(Activity app,String day) throws Exception {
        YearMonth month=YearMonth.from(LocalDate.parse(day));
        ZoneId zone=ZoneId.systemDefault();
        long start=month.atDay(1).atStartOfDay(zone).toInstant().toEpochMilli();
        long end=month.plusMonths(1).atDay(1).atStartOfDay(zone).toInstant().toEpochMilli();
        Uri.Builder b=Instances.CONTENT_URI.buildUpon();
        ContentUris.appendId(b,start-86400000L);
        ContentUris.appendId(b,end+86400000L);
        JSONArray rows=new JSONArray();
        try(Cursor c=app.getContentResolver().query(b.build(),FIELDS,
            Instances.VISIBLE+"=1 AND ("+Instances.STATUS+" IS NULL OR "+Instances.STATUS+"!=2)",null,Instances.BEGIN+" ASC")){
            if(c==null)throw new IllegalStateException();
            while(c.moveToNext()){
                long begin=c.getLong(1),finish=c.getLong(2);
                boolean all=c.getInt(3)!=0;
                ZoneId display=all?ZoneOffset.UTC:zone;
                LocalDate first=Instant.ofEpochMilli(begin).atZone(display).toLocalDate();
                LocalDate last=Instant.ofEpochMilli(Math.max(begin,finish-1)).atZone(display).toLocalDate();
                if(first.isAfter(month.atEndOfMonth())||last.isBefore(month.atDay(1)))continue;
                if(rows.length()>=1500)throw new IllegalStateException();
                String title=c.getString(0);
                rows.put(new JSONObject().put("title",title==null||title.trim().isEmpty()?"제목 없음":title)
                    .put("calendar",c.getString(4)).put("source",c.getLong(5)+"-"+begin)
                    .put("first",first.toString()).put("last",last.toString()).put("allDay",all)
                    .put("begin",begin/1000).put("finish",finish/1000));
            }
        }
        return rows.toString();
    }
    // The chosen calendar app displays its editor and owns the save action.
    static Intent draft(String raw) throws Exception {
        JSONObject item=new JSONObject(raw);
        boolean all=item.getBoolean("allDay");
        long start=all?LocalDate.parse(item.getString("startDay")).atStartOfDay(ZoneOffset.UTC)
            .toInstant().toEpochMilli():item.getLong("begin")*1000;
        long end=all?LocalDate.parse(item.getString("lastDay")).plusDays(1).atStartOfDay(ZoneOffset.UTC)
            .toInstant().toEpochMilli():item.getLong("finish")*1000;
        return new Intent(Intent.ACTION_INSERT,Events.CONTENT_URI)
            .putExtra(Events.TITLE,item.getString("title"))
            .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME,start)
            .putExtra(CalendarContract.EXTRA_EVENT_END_TIME,end)
            .putExtra(CalendarContract.EXTRA_EVENT_ALL_DAY,all);
    }
}
