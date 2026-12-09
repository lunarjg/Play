"""Build the Android companion ZIP from the mobile interface and Google Apps Script source."""
import argparse
import importlib.util
import json
import sys
import zipfile
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("archive", type=Path)
args = parser.parse_args()
mobile = Path(__file__).resolve().parents[1] / "Mobile"
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("refresh_catalog", Path(__file__).with_name("refresh-catalog.py"))
refresh = importlib.util.module_from_spec(spec)
spec.loader.exec_module(refresh)
source = (mobile / "Index.html").read_text(encoding="utf-8")
# The packaged page always carries the catalog bundled with the Mac app (Resources/catalog.json).
html = refresh.inject(source, json.loads(refresh.RESOURCE.read_text(encoding="utf-8")))
if html != source:
    print("warning: Mobile/Index.html catalog was stale; packaged the Resources copy. "
          "Run Scripts/refresh-catalog.py to update the source.", file=sys.stderr)
server = (mobile / "Code.gs").read_text()
template = "HtmlService.createHtmlOutputFromFile('Index')"
assert server.count(template) == 1
bundled = server.replace(template, "HtmlService.createHtmlOutput(" + json.dumps(html) + ")")
with zipfile.ZipFile(args.archive, "w", compression=zipfile.ZIP_DEFLATED) as archive:
    archive.writestr("Google/Code.gs", bundled)
    archive.write(mobile / "appsscript.json", "Google/appsscript.json")
    archive.writestr("WinterPlanner.html", html)
    archive.write(mobile / "GUIDE-KO.md", "START-HERE.md")
