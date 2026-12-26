"""Bundle the same protocol, catalog and offline store as the Mac web companion."""
from pathlib import Path
import sys
root=Path(__file__).resolve().parent
mobile=root.parent/'Mobile'
page=(mobile/'Index.html').read_text()
server=(mobile/'Code.gs').read_text()
def replace(old,new):
    global page
    assert page.count(old)==1,old
    page=page.replace(old,new)
replace('<html lang="en">','<html lang="ko">')
replace('<style>',"""<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'"><style>""")
replace('</style>',(root/'phone.css').read_text()+'</style>')
replace('const cloud=typeof google!==\'undefined\' && !!google.script?.run;', 'const cloud=true;')
replace('if(navigator.onLine===false)throw Error(\'Offline.\');','')
replace('await requestSync(local)','await phoneExchange(local)')
def splice(start,end,body):
    global page
    i=page.index(start)
    page=page[:i]+body+page[page.index(end,i):]
splice('function requestSync(local)', 'async function exchange(', '')
splice('function saveFile(name,data){', "$('portable').onclick", 'const saveFile=nativeSave;\n')
splice("$('snapshot').onchange", "$('download').onclick", '')
replace('<input type="file" id="snapshot" accept="application/json,.json">','')
replace('<h2>Agenda</h2>','<button id="quickAdd" aria-label="일정 추가">＋</button>')
replace('function tab(name){view=name;', 'function tab(name){window.scrollTo(0,0);view=name;')
replace('<h1>Winter Planner</h1>','<h1>Winter Planner</h1><small id="badge"></small>')
replace("$('pending').textContent=state.ops.length", "$('badge').textContent=state.ops.length?state.ops.length+'건 대기':'';$('pending').textContent=state.ops.length")
replace("const day=$('day').value;", "const day=$('day').value;monthGrid(day,agenda);")
replace('window.addEventListener(\'online\'',server[server.index('function validOperation_'):server.index('function exchange(')]+'\n'+(root/'phone.js').read_text()+"\nwindow.addEventListener('online'")
replace('<section id="agenda">','''<section id="agenda">'''+(root/'views.html').read_text()+'''<div class="block calendar">
<div class="row"><button id="prev" aria-label="이전 달">‹</button><h2 id="month"></h2><button id="next" aria-label="다음 달">›</button></div>
<div id="dates"></div><div id="period" hidden></div></div>''')
replace('<h2>Device sync</h2>','''<h2>Mac과 연결</h2>
<p>Mac 설정 → Android에서 공유 폴더를 연결하고 Sync now를 누르세요. 같은 폴더에서 아래 두 파일을 차례로 선택하세요. 파일 하나만 받았다면 아래 수동 파일 교환을 이용하세요.</p>
<small>WinterPlanner-Mac.json · 읽기</small><button id="mac">① Mac 파일 선택</button>
<small>WinterPlanner-Android.json · 읽기 및 쓰기</small><button id="phone">② Android 파일 선택</button>
<button id="disconnect" hidden>연결 해제</button>''')
replace('<label class="file" tabindex="0">Open snapshot or session','<button id="openFile">Mac 일정 또는 세션 열기</button><label hidden>')
replace('<button class="primary">Add item</button>', '<div class="row"><button class="primary">저장</button><button id="undated" type="button">날짜 미정으로</button></div>')
# Only translate UI strings, never protocol values or user data in the catalog.
a,b=page.split('<script type="application/json"',1)
for en,ko in {'Agenda':'일정','Focus session':'집중 타이머','Focus':'집중','Goals':'목표','Sync now':'지금 동기화','Sync':'연결','Today':'오늘','Plans without dates':'날짜 미정','New item':'새 일정','Title':'제목','Date · optional':'날짜','Category':'분류','Project':'프로젝트','Finish &amp; log':'종료 및 기록','Discard session':'타이머 삭제','Log minutes manually':'직접 기록할 시간(분)','Save time':'시간 저장','New focus goal':'새 집중 목표','Goal title':'목표 이름','Target hours':'목표 시간','Save goal':'목표 저장','Projects':'프로젝트','Link a textbook':'교재 연결','Save Android changes':'Android 변경 파일 저장','Save mobile session':'세션 백업','File transfer':'수동 파일 교환','On Mac, open Settings → Android and export a mobile snapshot. Import it here to start or refresh.':'Mac 설정 → Android → Export mobile snapshot에서 저장한 JSON을 여세요.'}.items():
    a=a.replace('>'+en+'<','>'+ko+'<')
page=a+'<script type="application/json"'+b
for en,ko in {'Auto-sync while this page is visible':'앱이 열려 있는 동안 자동 동기화','Drive sync after edits and every minute while visible.':'편집 직후와 매분 확인합니다.','Manual Drive sync. Tap Sync now to connect or exchange changes.':'두 파일이 연결되면 지금 동기화를 누르세요.','Checking Drive…':'공유 파일 확인 중…','Drive checked ':'마지막 확인 ','Sync paused. Pending edits stay on this device. ':'전송 보류 · 편집은 기기에 유지됩니다. ',' edits awaiting Mac confirmation.':'건이 Mac 확인 대기 중입니다.',"'Reopen':'Complete'":"'재개':'완료'","'Pause':'Resume'):'Start'":"'일시정지':'계속'):'시작'",'Open a Mac snapshot in Sync.':'연결 탭에서 Mac 일정을 불러오세요.','No scheduled items.':'예정된 일정이 없습니다.','No undated plans.':'날짜 미정 계획이 없습니다.','Outside the exported agenda range.':'내보낸 일정 범위를 벗어났습니다.','Agenda in ':'시간대 ','All day':'종일','No goals in the latest snapshot.':'등록한 목표가 없습니다.'}.items():
    page=page.replace(en,ko)
replace('return {items:[...items.values()],agenda};','return projectEdits(items,agenda);')
replace('  return r;\n}', '  decorateRow(r,item);return r;\n}')
replace("monthGrid(day,agenda);","monthGrid(day,agenda);renderExtra(day,agenda,m);")
replace('<button class="primary">저장</button>', '<button class="primary">저장</button><button type="button" id="resetEvent">취소</button>')
replace('<div class="row"><button class="primary">저장', (root/'event.html').read_text()+'<div class="row"><button class="primary">저장')
replace('</form></section>\n<section id="focus"', '</form><details class="block"><summary>휴지통</summary><div id="deleted"></div></details></section>\n<section id="focus"')
replace("window.addEventListener('online'",(root/'event.js').read_text()+'\n'+(root/'views.js').read_text()+"\nwindow.addEventListener('online'")
replace('</nav>', '<button data-tab="stats">통계</button></nav>')
replace('<section id="sync"',(root/'study.html').read_text()+'<section id="sync"')
replace('<form id="manual">','<div id="shelf"></div><form id="manual">')
replace('<div id="projects"></div>', '<button id="newProject">프로젝트 추가</button><div id="projects"></div>')
replace("'시작';tick();","'시작';tick();renderStudy();")
replace("</script></body>",(root/'study.js').read_text()+"\n</script></body>")
replace('<div class="block" id="dated"></div>', '<div class="block" id="dated"></div>'+(root/'device.html').read_text())
replace("</script></body>",(root/'device.js').read_text()+"\n</script></body>")
replace("renderExtra(day,agenda,m);","renderExtra(day,agenda,m);publishWidget(agenda,m);")
replace("tab(state.snapshot?'agenda':'sync');","tab(state.snapshot?'agenda':'sync');nativeFile('ready').catch(()=>{});")
for module in ["widgets","update"]:
    replace("</section>\n</main>",(root/(module+".html")).read_text()+"</section>\n</main>")
    replace("</script></body>",(root/(module+".js")).read_text()+"\n</script></body>")
import re
page=page.replace("@VERSION@",re.search(r'versionName="([^"]+)"',(root/"AndroidManifest.xml").read_text())[1])
Path(sys.argv[1]).write_text(page)
