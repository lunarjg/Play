"""Build the Android companion ZIP from the mobile interface and Google Apps Script source."""
import argparse
import json
import zipfile
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("archive", type=Path)
args = parser.parse_args()
mobile = Path(__file__).resolve().parents[1] / "Mobile"
html = (mobile / "Index.html").read_text()
server = (mobile / "Code.gs").read_text()
template = "HtmlService.createHtmlOutputFromFile('Index')"
assert server.count(template) == 1
bundled = server.replace(template, "HtmlService.createHtmlOutput(" + json.dumps(html) + ")")
with zipfile.ZipFile(args.archive, "w", compression=zipfile.ZIP_DEFLATED) as archive:
    archive.writestr("Google/Code.gs", bundled)
    archive.write(mobile / "appsscript.json", "Google/appsscript.json")
    archive.write(mobile / "Index.html", "WinterPlanner.html")
    archive.write(mobile / "GUIDE-KO.md", "START-HERE.md")
