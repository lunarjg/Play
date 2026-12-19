#!/bin/bash
# Read only the latest widget crash, never the planner database. No network access.
set -u
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
python3 - <<'PY'
import json, plistlib, re, subprocess
from pathlib import Path

def clean(text):
    text = re.sub(r'/Users/[^/\s]+', '/Users/USER', str(text))
    text = re.sub(r'[\w.+-]+@[\w.-]+', 'EMAIL', text)
    text = re.sub(r'(?i)\b[0-9a-f]{8}-[0-9a-f-]{27}\b', 'UUID', text)
    return ' '.join(text.split())[:480]

def sandbox():
    for folder in (Path('/Applications'), Path.home() / 'Applications'):
        ext = folder / 'Winter Planner.app/Contents/PlugIns/WinterPlannerWidget.appex'
        if not ext.is_dir():
            continue
        for opts in (['--entitlements', '-', '--xml'], ['--entitlements', ':-']):
            result = subprocess.run(['/usr/bin/codesign','-d',*opts,str(ext)],capture_output=True)
            if result.returncode:
                continue
            try:
                ent = plistlib.loads(result.stdout)
            except (ValueError, plistlib.InvalidFileException):
                continue
            return str(ent.get('com.apple.security.app-sandbox',False))
    return 'unknown'

def summary(report):
    info = report.get('bundleInfo') or {}
    print('Version:', info.get('CFBundleShortVersionString','?'), 'build', info.get('CFBundleVersion','?'))
    print('Exception:', clean(report.get('exception') or 'unknown'))
    print('Termination:', clean(report.get('termination') or 'unknown'))
    for key in ('asi', 'asiBacktraces', 'ktriage'):
        if report.get(key):
            print(key, clean(report[key]))
    images = report.get('usedImages',[])
    threads = report.get('threads',[])
    idx = report.get('faultingThread')
    thread = next((t for t in threads if t.get('triggered')),None)
    if thread is None and isinstance(idx,int) and 0 <= idx < len(threads):
        thread = threads[idx]
    frames = (thread or {}).get('frames') or report.get('lastExceptionBacktrace') or []
    for frame in frames[:18]:
        i = frame.get('imageIndex')
        image = images[i] if isinstance(i,int) and 0 <= i < len(images) else {}
        print(clean(image.get('name','?')), clean(frame.get('symbol') or frame.get('imageOffset','?')))

print('=== Winter Planner Widget ===')
print('Sandbox:', sandbox())
root = Path.home() / 'Library/Logs/DiagnosticReports'
files = sorted(root.rglob('WinterPlannerWidget*.ips'),key=lambda p:p.stat().st_mtime,reverse=True)
decoder = json.JSONDecoder()
for file in files:
    try:
        text = file.read_text(encoding='utf-8-sig').strip()
        report,end = decoder.raw_decode(text)
        if text[end:].strip():
            report = json.loads(text[end:])
        if not isinstance(report,dict) or not ('termination' in report or 'exception' in report):
            continue
        summary(report)
        break
    except (OSError,ValueError,TypeError,AttributeError):
        continue
else:
    print('분석 가능한 위젯 충돌 보고서가 없습니다.')
print('=== 끝 ===')
PY
echo "이 결과는 전송되지 않습니다. 공유 전 개인 정보가 없는지 확인하세요."
read -r -p "종료하려면 Enter 키를 누르세요. " answer || true
