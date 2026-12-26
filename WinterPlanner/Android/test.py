"""Run the APK's actual bundled page in Chromium with a simulated Android file picker."""
import json, sys, zipfile, shutil, subprocess
from pathlib import Path
from playwright.sync_api import sync_playwright

html = zipfile.ZipFile(sys.argv[1]).read('assets/index.html')
fixture = (Path(__file__).resolve().parents[1]/'Tests/mobile-fixture.json').read_text()
with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=shutil.which("chromium"),args=['--no-sandbox'])
    page = browser.new_page(viewport={'width':360,'height':800},locale='ko-KR')
    page.set_default_timeout(4000)
    def wait(expression):
        for _ in range(80):
            if page.evaluate(expression): return
            page.wait_for_timeout(50)
        raise AssertionError((expression,errors,page.inner_text("#transfer")))
    errors=[]
    page.on('pageerror',lambda e: errors.append(str(e)))
    page.route('**/*',lambda r:r.fulfill(body=html,content_type='text/html'))
    page.add_init_script("""window.macData="""+fixture+""";
    window.phoneData={format:1,kind:'empty'};
    const answers={};
    window.PlannerFiles={
      take(id){return answers[id]},
      request(id,op,arg){
        if(op==='commit')phoneData=JSON.parse(arg);
        if(op==='widget')window.widgetCache=JSON.parse(arg);
        if(op==='pin')window.pinnedKind=arg;
        if(op==='save')window.saved=JSON.parse(arg);
        answers[id]=JSON.stringify({status:{mac:true,phone:true},import:macData,snapshot:macData,queue:phoneData}[op]||'');
        setTimeout(()=>plannerReply(id,''),0);
      }
    };""")
    page.goto('https://appassets.androidplatform.net/planner')
    page.wait_for_selector('#syncNow')
    def sync():
        page.click('#syncNow')
        wait("!busy && document.getElementById('transfer').textContent.includes('마지막 확인')")
    sync()
    wait("window.widgetCache?.linked")
    page.click('#pinMonth')
    wait("window.pinnedKind==='month'")
    page.click('#pinAgenda')
    wait("window.pinnedKind==='agenda'")
    page.check('#hideTitles')
    wait("Object.values(widgetCache.days).every(d=>!d.lines.length)")
    page.uncheck('#hideTitles')
    page.evaluate("widgetRoute('2026-12-25')")
    assert page.input_value('#day')=='2026-12-25' and page.is_visible('#agenda')
    assert page.evaluate('''()=>{
        const days=widgetData(state.snapshot,projected().agenda,new Map(state.snapshot.items.map(x=>[x.id,x])),'2026-12-25',false).days;
        return days['2026-12-25'].lines.some(x=>x.includes('Winter Break'))&&days['2026-12-25'].count>=1;
    }''')
    assert page.evaluate("""()=>{
      const first='2026-12-25',id=uuid(),d={first,last:first,zone:'UTC',allDay:true,frequency:'Daily'};
      const op={action:'schedule',id,title:'매일 독서',category:'Rest',payload:JSON.stringify(d)};
      const original=$('day').value;
      try{
        $('day').value='2027-05-05';state.ops.push(op);
        const {items,agenda}=projected();
        const date=widgetData(state.snapshot,agenda,new Map(items.map(i=>[i.id,i])),first,false).days[first];
        return date.lines.some(line=>line.includes('매일 독서'));
      }finally{state.ops.pop();$('day').value=original}
    }""")
    page.evaluate("widgetRoute('add')")
    assert page.input_value('#when')==page.evaluate('civil()')
    print('PASS both launcher pin requests, privacy, multi-day, date and add shortcuts')
    page.fill('#day','2026-12-25')
    assert 'Winter Break' in page.inner_text('#dated')
    page.click('#next')
    assert page.input_value('#day')=='2027-01-01'
    page.click('#dates button[aria-label^="2027-01-05"]')
    assert page.input_value('#when')=='2027-01-05'
    page.fill('#title','기하학 공부')
    page.click('#add .primary')
    wait("state.ops.length===1")
    page.locator('#dated .item').filter(has_text='기하학 공부').locator('button').click()
    wait("state.ops.length===2")
    page.reload()
    wait("state.ops.length===2")
    for tab in ['agenda','focus','goals','sync']:
        page.click('[data-tab='+tab+']')
        assert page.evaluate('document.documentElement.scrollWidth<=innerWidth'),tab
    sync()
    ops=page.evaluate('phoneData.operations')
    assert [x['action'] for x in ops]==['add','complete'] and ops[0]['day']=='2027-01-05'
    assert ops[0]['id']==ops[1]['item']
    sync()
    assert page.evaluate('phoneData.operations')==ops
    page.click('#download')
    wait('!!window.saved')
    assert json.loads(page.evaluate('saved.text'))['operations']==ops
    page.evaluate("window.oldPair=macData.pair;macData.pair='00000000-0000-0000-0000-000000000000'")
    page.click('#syncNow')
    wait("!busy && document.getElementById('transfer').textContent.includes('전송 보류')")
    assert page.evaluate('phoneData.operations')==ops
    if len(sys.argv)>2:
        data = page.evaluate('JSON.stringify(phoneData)')
        snapshot=json.loads(subprocess.check_output([sys.argv[2],str(Path(__file__).resolve().parents[1]/'Tests/mobile-fixture.json')],input=data.encode()))
        page.evaluate('(s)=>window.macData=s',snapshot)
        print("PASS Swift phone queue decode, merge twice and snapshot")
    else:
        page.evaluate('macData.pair=oldPair;macData.revision++;for(const op of phoneData.operations)macData.receipts[op.id]=""')
    sync()
    assert page.evaluate('state.ops.length===0 && phoneData.operations.length===0')
    page.click('#openFile')
    page.wait_for_selector('#agenda')
    if len(sys.argv)>2:
        page.fill('#day','2027-01-05')
        assert '기하학 공부' in page.inner_text('#dated') and '재개' in page.inner_text('#dated')
    page.click('[data-tab=sync]')
    page.check('#autoSync')
    wait("state.automatic && !busy")
    page.click('[data-tab=agenda]')
    page.fill('#title','자동 전송 확인')
    page.click('#add .primary')
    wait("phoneData.operations.length===1 && phoneData.operations[0].title==='자동 전송 확인'")
    print('PASS foreground automatic send after edit')
    assert not errors,errors
    print('PASS snapshot, month, add/complete, offline restart, width, retries, export, pair mismatch, receipts, import')
    if len(sys.argv)>3:
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            def backend(data=''):
                return json.loads(subprocess.check_output([sys.argv[3],tmp+'/store.json'],input=data.encode()))
            page.evaluate("async()=>{await change(s=>Object.assign(s,structuredClone(initial)));phoneData={format:1,kind:'empty'}}")
            page.evaluate('s=>{macData=s}',backend())
            page.evaluate('exchange(true)')
            page.evaluate("selectDay('2027-01-05')")
            def apply():
                wait('state.ops.length>0')
                page.evaluate('exchange(true)')
                edits=page.evaluate('JSON.stringify(phoneData)')
                assert json.loads(edits)['operations'],page.inner_text('#transfer')
                snap=backend(edits)
                assert not any(snap['receipts'].values()),snap['receipts']
                page.evaluate('s=>{macData=s}',snap)
                page.evaluate('exchange(true)')
                wait('state.ops.length===0')
                return snap
            assert page.evaluate("!validOp({id:uuid(),action:'edit',payload:'zz'})")
            page.click('#quickAdd')
            page.fill('#title','세미나')
            page.uncheck('#allDay')
            page.fill('#begin','22:00')
            page.fill('#finishTime','00:00')
            page.fill('#lastDate','2027-01-06')
            page.select_option('#frequency','Weekly')
            page.click('#add .primary')
            wait("state.ops.length===1")
            assert page.evaluate("projected().agenda.some(e=>e.first==='2027-01-12'&&e.last===e.first)")
            snap=apply()
            assert len(snap['items'])==2
            page.click('[data-mode=table]')
            assert page.locator('.hours .chip').count()==2
            page.click('[data-mode=week]')
            assert page.locator('.weekLine').count()==7
            page.click('[data-mode=month]')
            page.evaluate("window.scrollTo(0,0)")
            page.locator('#dated .dragHandle').drag_to(page.locator('#dates button[data-drop="2027-01-06"]'))
            snap=apply()
            assert snap['items'][0]['startDay']=='2027-01-06'
            page.locator('#dated .actions button').first.click()
            page.fill('#title','제목 변경')
            page.click('#add .primary')
            assert apply()['items'][0]['title']=='제목 변경'
            page.on('dialog',lambda dialog:dialog.accept())
            page.locator('#dated .actions button').nth(1).click()
            assert len(apply()['trash'])==1
            page.locator('#agenda details').last.locator('summary').click()
            page.click('#deleted button')
            assert not apply()['trash']
            page.click('[data-tab=goals]')
            page.click('#newProject')
            page.fill('#studyTitle','신규 프로젝트')
            page.fill('#studyHours','4')
            page.click('#studyForm .primary')
            assert apply()['projects'][0]['weekly']==4
            page.click('#goalList button')
            page.fill('#studyHours','8')
            page.click('#studyForm .primary')
            assert apply()['goals'][0]['target']==8
            page.click('[data-tab=focus]')
            page.click('#shelf button')
            wait('!!state.clock')
            page.evaluate("change(s=>{s.clock.since-=65000})")
            page.click('#finish')
            assert apply()['projects'][0]['title']=='신규 프로젝트'
            page.click('[data-tab=stats]')
            assert page.locator('#trend progress').count()==7
            page.click('[data-tab=agenda]')
            page.click('#device summary')
            page.evaluate("""()=>{const old=PlannerFiles.request;PlannerFiles.request=(id,op,arg)=>{
              if(op==='calendar'){const take=PlannerFiles.take;PlannerFiles.take=i=>i===id?
              JSON.stringify([{title:'외부 일정',calendar:'Google',first:'2027-01-06',last:'2027-01-06',allDay:true}]):take(i);
              plannerReply(id,'')}else old(id,op,arg)}}""")
            page.click('#deviceRead')
            page.click('#deviceList button')
            assert apply()['items'][-1]['title']=='외부 일정'
            assert page.is_disabled('#deviceList button')
            assert not errors,errors
            print('PASS timed repeats, midnight, timetable, week, drag, edit, trash, restore, project, goal, focus, stats, calendar copy')
    browser.close()
