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
@Config(manifest=Config.NONE,sdk={26,34,35})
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
        p.calendar.editor(null,p.day,null);
        AlertDialog dialog=ShadowAlertDialog.getLatestAlertDialog();
        input(dialog.getWindow().getDecorView()).setText("수학 공부");
        dialog.getButton(-1).performClick();
        assertTrue(text(p.body),text(p.body).contains("수학 공부"));
        assertEquals(1,p.local.getJSONArray("ops").length());
        for(int i=0;i<5;i++){
            p.nav.getChildAt(i).performClick();
            String body=text(p.body);
            assertFalse(body,body.contains("오류가 발생"));
            assertFalse(body,body.trim().isEmpty());
        }
        Planner q=Robolectric.buildActivity(Planner.class).setup().get();
        assertTrue(text(q.body),text(q.body).contains("수학 공부"));
        for(int i=0;i<3;i++){
            q.mode=i;q.render();
            assertTrue(text(q.body),text(q.body).contains("수학 공부"));
        }
    }
}
