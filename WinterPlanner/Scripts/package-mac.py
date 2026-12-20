"""Package tracked source from a single committed Winter Planner revision."""
import argparse
import io
import plistlib
import subprocess
import zipfile
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("output", type=Path, help="existing destination directory")
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]


def git(*args):
    return subprocess.check_output(["git", *args], cwd=root)


prefix = git("rev-parse", "--show-prefix").decode().strip()
revision = git("rev-parse", "HEAD").decode().strip()
tree = revision + ":" + prefix.rstrip("/")
with zipfile.ZipFile(io.BytesIO(git("-C", git("rev-parse", "--show-toplevel").decode().strip(), "archive", "--format=zip", tree))) as source:
    app, widget = [plistlib.loads(source.read(folder + "/Info.plist"))
                   for folder in ("Resources", "Widget")]
    for key in ("CFBundleShortVersionString", "CFBundleVersion"):
        if app[key] != widget[key]:
            raise ValueError("App and widget disagree on " + key)
    folder = "WinterPlanner-" + app["CFBundleShortVersionString"]
    archive = args.output / (folder + "-Mac.zip")
    files = {"Build Winter Planner.command", "Scripts/build.sh", "Scripts/signing-team.py",
             "WinterPlanner.xcodeproj/project.pbxproj", "Sources/App/Application.swift",
             "Widget/WinterPlannerWidget.swift", "Resources/PlannerUpdate.py"}
    if not files.issubset(source.namelist()):
        raise ValueError("Missing build inputs")
    with zipfile.ZipFile(archive, "x", compression=zipfile.ZIP_DEFLATED) as out:
        out.comment = revision.encode()
        for entry in source.infolist():
            if entry.is_dir() or entry.filename.startswith("Verification/"):
                continue
            name = entry.filename
            if name.endswith(".command") and not (entry.external_attr >> 16 & 0o111):
                raise ValueError("Lost executable mode for " + name)
            data = source.read(entry)
            entry.filename = folder + "/" + name
            out.writestr(entry, data)
with zipfile.ZipFile(archive) as check:
    if check.testzip() is not None:
        raise ValueError("Invalid archive")
print(archive, revision)
