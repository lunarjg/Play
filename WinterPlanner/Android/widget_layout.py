"""Generate static, launcher-compatible RemoteViews for AAPT2."""
from pathlib import Path
import sys
folder=Path(sys.argv[1])/'layout'
folder.mkdir(exist_ok=True)
for mode in ['month','agenda']:
    layout=['''<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
        android:id="@+id/panel" android:layout_width="match_parent" android:layout_height="match_parent"
        android:background="@drawable/widget_panel" android:orientation="vertical" android:padding="12dp">
        <LinearLayout android:layout_width="match_parent" android:layout_height="38dp" android:gravity="center_vertical">
            <TextView style="@style/WidgetLabel" android:id="@+id/headline" android:layout_width="0dp"
                android:layout_weight="1" android:text="Winter Planner" android:textSize="18sp" android:textStyle="bold"/>
            <TextView style="@style/WidgetLabel" android:id="@+id/plus" android:text="＋" android:textStyle="bold"
                android:textSize="22sp" android:gravity="center" android:layout_width="38dp" android:layout_height="38dp"
                android:contentDescription="오늘 일정 추가" android:background="@drawable/widget_today" android:textColor="#103B30"/>
        </LinearLayout>''']
    if mode=='month':
        for row in range(7):
            layout.append('<LinearLayout android:layout_width="match_parent" android:layout_height="0dp" android:layout_weight="1">')
            for col in range(7):
                detail=f'android:id="@+id/day{7*(row-1)+col}"' if row else f'android:id="@+id/weekday{col}" android:text="{"일월화수목금토"[col]}" android:textColor="#A8C8BC" android:textSize="11sp"'
                layout.append(f'<TextView style="@style/DayCell" {detail}/>')
            layout.append('</LinearLayout>')
    else:
        for i in range(6):
            layout.append(f'<TextView style="@style/AgendaRow" android:id="@+id/row{i}"/>')
    layout.append('''<TextView style="@style/WidgetLabel" android:id="@+id/footer" android:textColor="#B6DACA"
        android:layout_width="match_parent" android:textSize="11sp" android:text="앱에서 일정 불러오기"/>
        </LinearLayout>''')
    (folder/(mode+'.xml')).write_text('\n'.join(layout))
    (folder/(mode+'_light.xml')).write_text('\n'.join(layout).replace('@drawable/widget_panel"', '@drawable/widget_panel_light"'))
    preview='\n'.join(layout).replace('앱에서 일정 불러오기','Winter Planner')
    if mode=='month':
        preview=preview.replace('android:text="Winter Planner"', 'android:text="12월"')
        for i in range(42):
            number=i-1
            label=(str(number)+('·' if number in (3,7,10,14,22,24) else '')) if 1<=number<=31 else ''
            preview=preview.replace(f'android:id="@+id/day{i}"',f'android:text="{label}"')
    else:
        for i,label in enumerate(['09:00  독서','14:30  스터디','18:00  산책','','','']):
            preview=preview.replace(f'android:id="@+id/row{i}"',f'android:text="{label}"'+(' android:visibility="gone"' if not label else ''))
    (folder/(mode+'_preview.xml')).write_text(preview)
