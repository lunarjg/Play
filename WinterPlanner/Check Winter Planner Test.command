#!/bin/bash
set -u
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
python3 - <<'PY'
from pathlib import Path
import json, plistlib, re, subprocess, time, platform, tempfile

home = Path.home()
report = []
def say(*args):
    line = ' '.join(map(str,args))
    print(line,flush=True)
    report.append(line)
def run(*args):
    try:
        p = subprocess.run(list(map(str,args)),capture_output=True,timeout=20)
        return p.returncode,p.stdout.decode(errors='replace'),p.stderr.decode(errors='replace')
    except (OSError,subprocess.TimeoutExpired):
        return 99,'',''
def location(path):
    s=str(path)
    if 'DerivedData/' in s: return 'Xcode Debug' if '/Debug/' in s else 'Xcode Release'
    if s.startswith('/Applications/'): return 'Applications'
    if s.startswith(str(home/'Applications')+'/'): return '사용자 Applications'
    return '기타'
def info(bundle):
    try: return plistlib.loads((bundle/'Contents/Info.plist').read_bytes())
    except (OSError,ValueError): return {}
def team(bundle):
    _,_,err=run('codesign','-dv','--verbose=4',bundle)
    m=re.search(r'^TeamIdentifier=([A-Z0-9]{10})$',err,re.M)
    return m.group(1) if m else None
def sandbox(ext):
    for flags in [('--entitlements','-','--xml'),('--entitlements',':-')]:
        rc,out,_=run('codesign','-d',*flags,ext)
        if not rc:
            try: return plistlib.loads(out.encode()).get('com.apple.security.app-sandbox',False)
            except ValueError: pass
    return '?'
def crashes(exe):
    root=home/'Library/Logs/DiagnosticReports'
    try: files=sorted(root.glob(exe+'*.ips'),key=lambda x:x.stat().st_mtime,reverse=True)
    except OSError: return say('충돌 폴더 접근 불가')
    for f in files[:5]:
        try:
            text=f.read_text(encoding='utf-8-sig').strip()
            r,end=json.JSONDecoder().raw_decode(text)
            if text[end:].strip(): r=json.loads(text[end:])
            if r.get('procName')!=exe: continue
            v=r.get('bundleInfo') or {}
            say('최근 충돌',str(r.get('captureTime'))[:19],location(r.get('procPath')),v.get('CFBundleShortVersionString'),v.get('CFBundleVersion'),r.get('exception',{}).get('type'),r.get('termination',{}).get('namespace'))
            frames=r['threads'][r.get('faultingThread',0)]['frames']
            for frame in frames[:4]:
                img=r['usedImages'][frame['imageIndex']]
                say(' ',img.get('name'),frame.get('symbol','?')[:150],frame.get('symbolLocation',''))
            return
        except (OSError,ValueError,AttributeError,KeyError,TypeError,IndexError): continue
    say('읽을 수 있는 충돌 보고서 없음')
def check(probe):
    name='Winter Planner Test' if probe else 'Winter Planner'
    exe='WinterPlannerProbeWidget' if probe else 'WinterPlannerWidget'
    expected='io.github.lunarjg.WinterPlanner'+('Probe' if probe else '')+'.Widget'
    say('---',name,'---')
    apps=[folder/(name+'.app') for folder in (Path('/Applications'),home/'Applications')]
    root=home/'Library/Developer/Xcode/DerivedData'
    apps+=list(root.glob('*/Build/Products/*/'+name+'.app'))
    _,processes,_=run('ps','-ax','-o','comm=')
    for line in processes.splitlines():
        if '/'+name+'.app/Contents/MacOS/' in line: apps.append(Path(line.split('/Contents/MacOS/')[0]))
    apps=sorted({p.resolve() for p in apps if p.is_dir()},key=lambda p:p.stat().st_mtime,reverse=True)
    if not apps: say('표준 설치 위치와 Xcode 빌드 폴더에서 앱을 찾지 못함')
    for app in apps[:4]:
        meta=info(app)
        ext=app/'Contents/PlugIns'/(exe+'.appex')
        say(location(app),meta.get('CFBundleShortVersionString','?'),'실행 중' if str(app)+'/Contents/MacOS/' in processes else '실행 미확인')
        if not ext.is_dir():
            say('확장 누락')
            continue
        e=info(ext)
        bid=e.get('CFBundleIdentifier','')
        if not re.fullmatch(r'[a-zA-Z0-9.-]+',bid):
            say('확장 ID 오류')
            continue
        point=e.get('NSExtension',{}).get('NSExtensionPointIdentifier')
        a,b=team(app),team(ext)
        say('ID 일치',bid==expected,'WidgetKit',point=='com.apple.widgetkit-extension','실행 파일',(ext/'Contents/MacOS'/e.get('CFBundleExecutable','')).is_file())
        say('서명 검증',run('codesign','--verify','--deep','--strict',app)[0]==0,'Team',('동일' if a==b else '다름') if a and b else '미확인','Sandbox',sandbox(ext))
        for label,extra in [('기본',[]),('모든 버전',['-A','-D'])]:
            rc,out,_=run('pluginkit','-m','-v',*extra,'-p','com.apple.widgetkit-extension','-i',bid)
            hits=[line for line in out.splitlines() if bid in line]
            same=[line for line in hits if str(ext) in line]
            state='제외(-)' if any(l.strip().startswith('-') for l in same) else '일치' if same else '다른 경로' if hits else '조회 오류' if rc else '미발견'
            say('PlugInKit',label,state,'건수',len(hits))
    crashes(exe)
    predicate='(process == "'+exe+'") OR ((process == "chronod" OR process == "pkd" OR process == "WidgetKitExtension") AND eventMessage CONTAINS[c] "'+expected+'")'
    rc,out,_=run('/usr/bin/log','show','--last','10m','--style','compact','--info','--predicate',predicate)
    if rc: say('최근 로그 조회 불가')
    else:
        keys=['getAllDescriptors','4099','bootstrap','denied','rejected','disabled','invalid signature','sandbox','crash','WP_WIDGET_INIT','WP_TIMELINE_RETURNED','WP_PREVIEW_RETURNED','WP_GROUP_UNAVAILABLE']
        say('최근 10분 로그 키워드',', '.join(k for k in keys if k.lower() in out.lower()) or '해당 기록 없음')
say('macOS',platform.mac_ver()[0])
for probe in (True,False):
    try: check(probe)
    except Exception as exc: say('검사 중단',type(exc).__name__)
with tempfile.NamedTemporaryFile(mode='w',encoding='utf-8',prefix='WinterPlanner-Check-',suffix='.txt',dir=home/'Downloads',delete=False) as f:
    f.write('\n'.join(report)+'\n')
print('다운로드 폴더에 저장했습니다.',Path(f.name).name)
run('open','-R',f.name)
PY
read -r -p "Enter 키로 종료합니다. " || true
