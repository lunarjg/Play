"""Exercise the installed updater with disposable bundles and no account access."""
import io
import json
import os
import plistlib
import shutil
import sys
import tempfile
import unittest
import urllib.error
import zipfile
from pathlib import Path
from unittest.mock import patch, Mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Resources"))
import PlannerUpdate as u

OLD = ("2.0.1", 21)
NEW = ("2.1.0", 22)
SHA = "a" * 40
TEAM = "ABCDE12345"


def metadata(ver, suffix=""):
    return plistlib.dumps(dict(CFBundleIdentifier=u.IDENTIFIER + suffix,
                               CFBundleShortVersionString=ver[0], CFBundleVersion=str(ver[1])))


def bundle(path, ver):
    for sub, suffix in [(path, ""), (path / u.WIDGET, ".Widget")]:
        (sub / "Contents").mkdir(parents=True)
        (sub / "Contents/Info.plist").write_bytes(metadata(ver, suffix))
    (path / "Contents/Resources").mkdir()
    (path / "Contents/Resources/PlannerUpdate.py").touch()


def archive(name="Resources/Info.plist"):
    data = io.BytesIO()
    with zipfile.ZipFile(data, "w") as z:
        z.writestr("root/WinterPlanner/" + name, metadata(NEW))
        z.writestr("root/AnotherApp/file", "excluded")
    data.seek(0)
    return data


class UpdateTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        home = Path(temp.name)
        self.job = home / "Updates/job"
        self.job.mkdir(parents=True)
        self.app = home / "Winter Planner.app"
        self.patch(u, "ROOT", self.job.parent)
        self.patch(u, "APP", self.app)
        bundle(self.app, OLD)
        self.team = TEAM
        self.reopened = False
        self.patch(u.subprocess, "run", self.command)
        self.patch(u.os, "kill", Mock(side_effect=ProcessLookupError))
        self.patch(u, "latest", lambda token: dict(sha=SHA, version=NEW[0], build=NEW[1]))
        self.patch(u, "request", lambda *args, **kw: archive())
        if sys.platform != "darwin":
            self.patch(u, "exchange", self.swap)

    def patch(self, obj, name, value):
        change = patch.object(obj, name, value)
        change.start()
        self.addCleanup(change.stop)

    def command(self, args, **kw):
        if args[0] == "/usr/bin/ditto":
            shutil.copytree(args[1], args[2])
        elif args[0] == "/usr/bin/open":
            self.reopened = True
        elif args[0] == "/bin/bash":
            self.assertEqual(args[1], "Scripts/build.sh")
            self.assertEqual(kw["env"]["PLANNER_TEAM"], TEAM)
            self.assertNotIn("GH_TOKEN", kw["env"])
            self.assertFalse((kw["cwd"] / "AnotherApp").exists())
            bundle(self.job / self.app.name, NEW)
        else:
            self.assertEqual(args[0], "/usr/bin/codesign")
        return Mock(returncode=0, stderr="TeamIdentifier=" + self.team)

    @staticmethod
    def swap(a, b):
        interim = a.parent / "tmp"
        a.rename(interim)
        b.rename(a)
        interim.rename(b)

    def test_version(self):
        self.assertTrue(u.newer(NEW, OLD))
        self.assertFalse(u.newer(OLD, NEW))
        self.assertFalse(u.newer(("2.0.0", 99), NEW))
        self.assertFalse(u.newer(NEW, NEW))

    def test_wrong_team(self):
        self.team = "ZZZZZ99999"
        with self.assertRaises(u.Problem):
            u.verify(self.app, OLD, TEAM)

    def test_missing_widget(self):
        (self.app / u.WIDGET / "Contents/Info.plist").unlink()
        with self.assertRaises(FileNotFoundError):
            u.verify(self.app, OLD)

    def test_changed_head(self):
        with self.assertRaises(u.Problem):
            u.prepare(self.job, NEW, "b" * 40, "unused")
        self.assertFalse((self.job / self.app.name).exists())

    def test_paths(self):
        with self.assertRaises(u.Problem):
            u.unpack(archive("../escape"), self.job)

    def test_update(self):
        u.prepare(self.job, NEW, SHA, "unused")
        self.patch(u, "launch", lambda job: True)
        u.install(self.job, NEW, 100)
        self.assertEqual(u.version(u.info(self.app)), NEW)
        self.assertFalse(self.reopened)

    def test_rollback(self):
        u.prepare(self.job, NEW, SHA, "unused")
        self.patch(u, "launch", lambda job: False)
        with self.assertRaises(u.Problem):
            u.install(self.job, NEW, 100)
        self.assertEqual(u.version(u.info(self.app)), OLD)
        self.assertTrue(self.reopened)

    def test_timeout_retains_old(self):
        u.prepare(self.job, NEW, SHA, "unused")
        self.patch(u, "launch", lambda job: None)
        with self.assertRaises(u.Problem):
            u.install(self.job, NEW, 100)
        self.assertEqual(u.version(u.info(self.app)), NEW)
        old = next(self.app.parent.glob(".winter-install-*")) / self.app.name
        self.assertEqual(u.version(u.info(old)), OLD)
        self.assertFalse(self.reopened)

    def test_no_swap_on_failure(self):
        u.prepare(self.job, NEW, SHA, "unused")
        self.patch(u, "exchange", Mock(side_effect=PermissionError))
        with self.assertRaises(PermissionError):
            u.install(self.job, NEW, 100)
        self.assertEqual(u.version(u.info(self.app)), OLD)
        self.assertTrue(self.reopened)


class NetworkTests(unittest.TestCase):
    def test_pin(self):
        def fetch(path, token):
            if path.startswith("commits?sha=winter-planner-standalone"):
                return json.dumps([dict(sha=SHA, commit=dict(message="release"))]).encode()
            self.assertEqual(path, "contents/WinterPlanner/Resources/Info.plist?ref=" + SHA)
            return metadata(NEW)
        with patch.object(u, "fetch", fetch):
            self.assertEqual(u.latest("unused")["sha"], SHA)

    def test_download_origin(self):
        for target in ["https://codeload.github.com/lunarjg/Play/legacy.zip/" + SHA,
                       "https://other.example/"]:
            redirect = urllib.error.HTTPError("url", 302, "", {"Location": target}, None)
            opener = Mock()
            opener.open.side_effect = [redirect, "archive"]
            with patch.object(u.urllib.request, "build_opener", return_value=opener):
                if "other.example" in target:
                    with self.assertRaises(urllib.error.HTTPError):
                        u.request("zipball/" + SHA, "secret", True)
                    self.assertEqual(opener.open.call_count, 1)
                else:
                    self.assertEqual(u.request("zipball/" + SHA, "secret", True), "archive")
                    self.assertEqual(opener.open.call_args[0], (target,))


if __name__ == "__main__":
    unittest.main(verbosity=2)
