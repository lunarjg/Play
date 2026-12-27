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
        for(int i=0;i<4;i++){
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
