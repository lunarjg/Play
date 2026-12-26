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
    page.click('[data-tab=agenda]')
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
    browser.close()
