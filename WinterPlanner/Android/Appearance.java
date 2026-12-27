package io.github.lunarjg.winterplanner;

import android.app.*;
import android.content.*;
import android.graphics.*;
import android.graphics.drawable.GradientDrawable;
import android.view.*;
import android.widget.*;
import java.util.*;
import java.util.function.*;
import java.time.*;
import java.time.temporal.ChronoUnit;

/** Android counterpart of PlannerAccent, AccentSettings and PlannerPeriod. */
final class Appearance {
    static final String[] names={"포레스트","블루","인디고","퍼플","로즈","오렌지","청록","그래파이트","흰색","검정"};
    static final int[] presets={0xff21614d,0xff007aff,0xff5856d6,0xffaf52de,0xffff2d55,0xffff9500,0xff0097a7,0xff66666d,Color.WHITE,Color.BLACK};
    static final int[] categories={0xffc46b92,0xff4879d1,0xff9169bc,0xff44885f,0xff288c89,0xffc77d32,0xffc85c59,0xffb59226,0xff75818a};
    final Planner p;
    final SharedPreferences prefs;
    Appearance(Planner p){this.p=p;prefs=p.prefs;}
    static String hex(int color){return String.format(Locale.ROOT,"#%06X",color&0xffffff);}
    static int selected(SharedPreferences prefs){
        if(prefs.contains("plannerAccentRGB"))return prefs.getInt("plannerAccentRGB",presets[0]);
        int old=prefs.getInt("accent",0);
        int[] legacy={0xff196b54,0xff235ab3,0xff7544a4,0xffaf4141,0xff7a5724};
        for(int i=0;i<legacy.length;i++)if(old==legacy[i])return presets[new int[]{0,1,3,4,5}[i]];
        return presets[0];
    }
    static int display(int base,boolean dark){
        if(dark&&base==presets[0])return 0xff8accad;
        if(dark?Color.luminance(base)>=.40:Color.luminance(base)<=.135)return base;
        int lo=0,hi=255;
        while(lo<hi){
            int m=(lo+hi)/2,c=mix(base,dark,m);
            if(dark?Color.luminance(c)>=.40:Color.luminance(c)<=.135)hi=m;else lo=m+1;
        }
        return mix(base,dark,hi);
    }
    private static int mix(int c,boolean dark,int m){
        int n=255-m,offset=dark?m:0;
        return Color.rgb(Color.red(c)*n/255+offset,Color.green(c)*n/255+offset,Color.blue(c)*n/255+offset);
    }
    private void swatches(LinearLayout box,Integer selected,IntConsumer action){
        LinearLayout row=null;
        for(int i=0;i<presets.length;i++){
            if(i%5==0){row=p.row();box.addView(row);}
            int c=presets[i];boolean active=selected!=null&&selected==c;
            LinearLayout target=p.column();target.setGravity(Gravity.CENTER);target.setMinimumHeight(p.dp(65));
            target.setContentDescription(names[i]);target.setSelected(active);target.setFocusable(true);
            TextView disk=p.label(active?"✓":"",18,true);disk.setGravity(Gravity.CENTER);disk.setPadding(0,0,0,0);
            disk.setTextColor(Color.luminance(c)>.35?Color.BLACK:Color.WHITE);
            GradientDrawable g=p.rounded(c,22);g.setStroke(p.dp(active?3:1),active?p.green:p.muted);
            disk.setBackground(g);target.addView(disk,p.dp(35),p.dp(35));
            TextView title=p.label(names[i],11,active);title.setGravity(Gravity.CENTER);target.addView(title);
            target.setOnClickListener(v->action.accept(c));p.weight(row,target);
        }
    }
    void choose(String title,int initial,IntConsumer picked,Runnable reset){
        LinearLayout box=p.column();box.setPadding(p.dp(15),p.dp(6),p.dp(15),p.dp(10));
        ScrollView scroll=new ScrollView(p);scroll.addView(box);
        AlertDialog dialog=new AlertDialog.Builder(p).setTitle(title).setView(scroll).setNegativeButton("취소",null)
            .setNeutralButton("기본값",(d,i)->reset.run()).setPositiveButton("적용",null).create();
        TextView preview=p.label("",16,true);preview.setGravity(Gravity.CENTER);preview.setMinHeight(p.dp(50));box.addView(preview);
        EditText code=p.input("#RRGGBB",hex(initial));box.addView(code);
        SeekBar[] sliders=new SeekBar[3];boolean[] updating={false};
        IntConsumer update=c->{
            preview.setText(hex(c));preview.setTextColor(Color.luminance(c)>.35?Color.BLACK:Color.WHITE);preview.setBackground(p.rounded(c,14));
            updating[0]=true;
            sliders[0].setProgress(Color.red(c));sliders[1].setProgress(Color.green(c));sliders[2].setProgress(Color.blue(c));
            updating[0]=false;
        };
        for(int i=0;i<3;i++){
            LinearLayout line=p.row();box.addView(line);line.addView(p.label(new String[]{"R","G","B"}[i],14,true));
            SeekBar bar=p.slider();sliders[i]=bar;bar.setMax(255);bar.setMinimumHeight(p.dp(42));p.weight(line,bar);
            bar.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
                public void onStartTrackingTouch(SeekBar v){}
                public void onStopTrackingTouch(SeekBar v){}
                public void onProgressChanged(SeekBar v,int n,boolean user){
                    if(!updating[0]&&user)code.setText(hex(Color.rgb(sliders[0].getProgress(),sliders[1].getProgress(),sliders[2].getProgress())));
                }
            });
        }
        code.addTextChangedListener(new android.text.TextWatcher(){
            public void beforeTextChanged(CharSequence s,int a,int b,int c){}
            public void onTextChanged(CharSequence s,int a,int b,int c){}
            public void afterTextChanged(android.text.Editable s){
                String value=s.toString().trim();
                if(value.matches("#?[0-9a-fA-F]{6}"))update.accept(Color.parseColor(value.startsWith("#")?value:"#"+value));
            }
        });
        update.accept(initial);swatches(box,null,c->code.setText(hex(c)));
        dialog.show();dialog.getButton(-1).setOnClickListener(v->{
            String value=code.getText().toString().trim();
            if(!value.matches("#?[0-9a-fA-F]{6}")){code.setError("6자리 RGB를 입력하세요.");return;}
            picked.accept(Color.parseColor(value.startsWith("#")?value:"#"+value));dialog.dismiss();
        });
    }
    void accent(int color){
        prefs.edit().putInt("plannerAccentRGB",color).apply();p.palette();p.render();Widgets.refresh(p);
    }
    private void theme(boolean dark){
        if(p.dark==dark)return;
        prefs.edit().putBoolean("dark",dark).apply();Widgets.refresh(p);p.recreate();
    }
    void settings(){
        LinearLayout colors=p.card();colors.addView(p.label("화면 모드",17,true));
        LinearLayout modes=p.row();colors.addView(modes);p.segmented(modes);
        p.weight(modes,p.segment("흰색 · 라이트",!p.dark,()->theme(false)));
        p.weight(modes,p.segment("다크",p.dark,()->theme(true)));
        int value=selected(prefs);
        colors.addView(p.label("테마 색상",17,true));swatches(colors,value,this::accent);
        colors.addView(p.button("직접 선택   "+hex(value),()->choose("테마 색상",value,this::accent,()->accent(presets[0]))));
        colors.addView(p.button("기본색으로 복원",()->accent(presets[0])));
        if(value!=p.green)colors.addView(p.label("글자 대비를 위해 화면에서는 "+hex(p.green)+"로 표시합니다.",13,false));
        LinearLayout view=p.card();view.addView(p.label("달력 표시",17,true));
        p.toggle(view,"애니메이션 효과",p.motion(),()->prefs.edit().putBoolean("motion",!p.motion()).apply());
        p.toggle(view,"월요일부터 한 주 시작",prefs.getBoolean("monday",false),()->{
            prefs.edit().putBoolean("monday",!prefs.getBoolean("monday",false)).apply();Widgets.refresh(p);
        });
        range(view,"달력 글자 크기","type",12,19,14);
        range(view,"날짜별 일정 줄 수","rows",1,12,2);
        LinearLayout palette=p.card();palette.addView(p.label("분류별 색상",17,true));
        for(int i=0;i<categories.length;i++){
            String key="category."+CalendarScreen.CATEGORIES[i],name=CalendarScreen.NAMES[i];
            int c=prefs.getInt(key,categories[i]);
            TextView button=p.button(name+"    "+hex(c),()->choose(name,c,n->{prefs.edit().putInt(key,n).apply();p.render();},
                ()->{prefs.edit().remove(key).apply();p.render();}));
            GradientDrawable dot=p.rounded(c,12);dot.setStroke(p.dp(1),p.muted);dot.setBounds(0,0,p.dp(22),p.dp(22));
            button.setCompoundDrawables(dot,null,null,null);palette.addView(button);
        }
        palette.addView(p.button("분류 색상 모두 복원",()->{
            SharedPreferences.Editor e=prefs.edit();for(String name:CalendarScreen.CATEGORIES)e.remove("category."+name);e.apply();p.render();
        }));
    }
    private void range(LinearLayout box,String title,String key,int min,int max,int initial){
        int n=prefs.getInt(key,initial);
        TextView label=p.label(title+"   "+n,15,true);box.addView(label);
        SeekBar slider=p.slider();slider.setMax(max-min);slider.setProgress(n-min);slider.setMinimumHeight(p.dp(40));box.addView(slider);
        slider.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
            public void onStartTrackingTouch(SeekBar v){}
            public void onStopTrackingTouch(SeekBar v){}
            public void onProgressChanged(SeekBar v,int i,boolean user){
                label.setText(title+"   "+(min+i));if(user)prefs.edit().putInt(key,min+i).apply();
            }
        });
    }
    LocalDate first(){return LocalDate.parse(prefs.getString("first",LocalDate.now().toString()));}
    LocalDate last(){return LocalDate.parse(prefs.getString("last",first().plusDays(29).toString()));}
    void period(){
        LinearLayout box=p.card();box.addView(p.label("기간 설정",20,true));
        CheckBox show=p.checkbox();show.setText("기간 표시");show.setChecked(prefs.getBoolean("period",false));box.addView(show);
        EditText name=p.input("예: 여름 방학, 1학기",prefs.getString("periodName","내 기간"));box.addView(name);
        TextView a=p.calendar.dateButton(first()),b=p.calendar.dateButton(last());
        box.addView(p.label("시작일",14,false));box.addView(a);box.addView(p.label("종료일",14,false));box.addView(b);
        box.addView(p.primary("저장",()->{
            if(LocalDate.parse(a.getText()).isAfter(LocalDate.parse(b.getText()))){p.toast("종료일을 확인하세요.");return;}
            String title=name.getText().toString().trim();
            prefs.edit().putBoolean("period",show.isChecked()).putString("periodName",title.isEmpty()?"내 기간":title)
                .putString("first",a.getText().toString()).putString("last",b.getText().toString()).apply();p.render();p.toast("기간을 저장했습니다.");
        }));
        box.addView(p.button("겨울 방학 기본값 사용",()->{show.setChecked(true);name.setText("겨울 방학");a.setText("2026-12-21");b.setText("2027-02-28");}));
        footer();
    }
    void footer(){
        if(!prefs.getBoolean("period",false))return;
        long days=ChronoUnit.DAYS.between(first(),last())+1,elapsed=ChronoUnit.DAYS.between(first(),LocalDate.now()),left=days-elapsed;
        String summary=elapsed<0?"시작 D−"+(-elapsed):left<=0?"종료":left==1?"오늘까지":left+"일 남음";
        LinearLayout box=p.card();box.addView(p.button(prefs.getString("periodName","내 기간")+"  ·  "+summary,p::periodSettings));
        ProgressBar bar=new ProgressBar(p,null,android.R.attr.progressBarStyleHorizontal);bar.setMax((int)days);bar.setProgress((int)Math.max(0,Math.min(days,elapsed)));
        bar.setProgressTintList(android.content.res.ColorStateList.valueOf(p.green));box.addView(bar);
    }
}
