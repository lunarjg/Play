"""Private-repository updater. Only the installed copy of this helper runs the handoff."""
import ctypes
import fcntl
import json
import os
import plistlib
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
import zipfile
from pathlib import Path, PurePosixPath

REPO = "https://api.github.com/repos/lunarjg/Play/"
BRANCH = "winter-planner-standalone"
APP = Path("/Applications/Winter Planner.app")
IDENTIFIER = "io.github.lunarjg.WinterPlanner"
WIDGET = Path("Contents/PlugIns/WinterPlannerWidget.appex")
ROOT = Path.home() / "Library/Application Support/WinterPlanner/Updates"


class Problem(Exception):
    pass


def require(ok, message):
    if not ok:
        raise Problem(message)


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def credential():
    token = sys.stdin.readline().strip()
    if not token:
        for path in ("/opt/homebrew/bin/gh", "/usr/local/bin/gh"):
            if Path(path).is_file():
                result = subprocess.run([path, "auth", "token", "--hostname", "github.com"],
                                        capture_output=True, text=True, timeout=15)
                if result.returncode == 0:
                    token = result.stdout.strip()
                    break
    require(re.fullmatch(r"[a-zA-Z0-9_]{1,512}", token),
            "GitHub 읽기 토큰을 저장하거나 GitHub CLI에 로그인하세요.")
    return token


def request(path, token, archive=False):
    opener = urllib.request.build_opener(NoRedirect)
    req = urllib.request.Request(REPO + path, headers={
        "Authorization": "Bearer " + token, "Accept": (
            "application/vnd.github.raw+json" if path.startswith("contents/") else "application/vnd.github+json"),
        "User-Agent": "WinterPlanner-Mac"})
    try:
        return opener.open(req, timeout=40)
    except urllib.error.HTTPError as error:
        # Never forward the API credential to the signed download URL.
        target = error.headers.get("Location", "")
        if archive and error.code == 302 and target.startswith("https://codeload.github.com/lunarjg/Play/"):
            return opener.open(target, timeout=90)
        if error.code in (401, 403, 404):
            raise Problem("GitHub 접근 실패. Play 저장소의 Contents 읽기 권한과 토큰 만료일을 확인하세요.")
        raise


def fetch(path, token):
    with request(path, token) as response:
        return response.read(2_000_000)


def version(info):
    name, number = info["CFBundleShortVersionString"], info["CFBundleVersion"]
    require(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", name) and re.fullmatch(r"[0-9]+", number),
            "버전 정보가 올바르지 않습니다.")
    return name, int(number)


def newer(candidate, current):
    def parts(name):
        return tuple(map(int, name.split(".")))
    return candidate[1] > current[1] and parts(candidate[0]) >= parts(current[0])


def latest(token):
    commit = json.loads(fetch("commits?sha=" + BRANCH + "&per_page=1", token))[0]
    sha = commit["sha"]
    require(re.fullmatch("[0-9a-f]{40}", sha), "커밋 정보가 올바르지 않습니다.")
    metadata = fetch("contents/WinterPlanner/Resources/Info.plist?ref=" + sha, token)
    name, build = version(plistlib.loads(metadata))
    return dict(sha=sha, version=name, build=build, notes=commit["commit"]["message"][:600])


def unpack(archive, folder):
    with zipfile.ZipFile(archive) as bundle:
        size = 0
        for member in bundle.infolist():
            path = PurePosixPath(member.filename)
            require(not path.is_absolute() and ".." not in path.parts and
                    not stat.S_ISLNK(member.external_attr >> 16), "안전하지 않은 소스 경로입니다.")
            if len(path.parts) < 3 or path.parts[1] != "WinterPlanner" or member.is_dir():
                continue
            size += member.file_size
            require(size <= 128 * 1024 * 1024, "압축 해제 용량을 초과했습니다.")
            target = folder.joinpath(*path.parts[2:])
            target.parent.mkdir(parents=True, exist_ok=True)
            with bundle.open(member) as src, target.open("xb") as out:
                shutil.copyfileobj(src, out)


def info(bundle):
    return plistlib.loads((bundle / "Contents/Info.plist").read_bytes())


def verify(bundle, expected, team=None):
    require(not bundle.is_symlink(), "앱 바로가기는 교체할 수 없습니다.")
    for part, suffix in [(bundle, ""), (bundle / WIDGET, ".Widget")]:
        data = info(part)
        require(data["CFBundleIdentifier"] == IDENTIFIER + suffix and version(data) == expected,
                "앱 또는 위젯의 식별자와 버전이 일치하지 않습니다.")
        subprocess.run(["/usr/bin/codesign", "--verify", "--strict", "--deep", part],
                       check=True, capture_output=True)
        signed = subprocess.run(["/usr/bin/codesign", "-dv", "--verbose=4", part],
                                check=True, capture_output=True, text=True).stderr
        match = re.search(r"^TeamIdentifier=([A-Z0-9]{10})$", signed, re.M)
        require(match and (not team or team == match[1]), "앱과 위젯의 서명 팀이 다릅니다.")
        team = match[1]
    return team


def prepare(job, expected, sha, token):
    current = version(info(APP))
    require(newer(expected, current), "현재 설치된 버전보다 새로운 빌드가 아닙니다.")
    team = verify(APP, current)
    release = latest(token)
    require((release["version"], release["build"], release["sha"]) == (*expected, sha),
            "확인 이후 배포 버전이 바뀌었습니다. 다시 확인하세요.")
    with tempfile.TemporaryDirectory() as temp:
        folder = Path(temp)
        archive = folder / "source.zip"
        with request("zipball/" + sha, token, archive=True) as response, archive.open("xb") as out:
            while True:
                chunk = response.read(1024 * 1024)
                if not chunk:
                    break
                require(out.tell() + len(chunk) <= 64 * 1024 * 1024, "소스 다운로드 용량 초과")
                out.write(chunk)
        source = folder / "source"
        unpack(archive, source)
        require(version(plistlib.loads((source / "Resources/Info.plist").read_bytes())) == expected,
                "다운로드한 버전이 다릅니다.")
        with (job / "build.log").open("xb") as log:
            environment = {k: os.environ[k] for k in
                           ("HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "DEVELOPER_DIR") if k in os.environ}
            environment.update(PLANNER_TEAM=team, PATH="/usr/bin:/bin:/usr/sbin:/sbin")
            result = subprocess.run(["/bin/bash", "Scripts/build.sh", job], cwd=source,
                                    env=environment, stdin=subprocess.DEVNULL,
                                    stdout=log, stderr=subprocess.STDOUT, timeout=1800)
        require(result.returncode == 0, "Xcode 빌드 실패. 인증서와 build.log를 확인하세요.")
    candidate = job / APP.name
    verify(candidate, expected, team)
    require((candidate / "Contents/Resources/PlannerUpdate.py").is_file(), "업데이트 도우미가 누락됐습니다.")
    # Check write access before asking the running app to quit.
    try:
        with tempfile.TemporaryDirectory(dir=APP.parent, prefix=".winter-check-"):
            pass
    except PermissionError:
        raise Problem("응용 프로그램 폴더에 쓰기 권한이 없습니다. 빌드 폴더에서 직접 대치할 수 있습니다.")


def exchange(first, second):
    # Atomic directory swap on macOS. Both paths must be on the same volume.
    lib = ctypes.CDLL(None, use_errno=True)
    if lib.renamex_np(os.fsencode(first), os.fsencode(second), 2) != 0:  # RENAME_SWAP
        raise OSError(ctypes.get_errno(), "앱 교체 권한을 확인하세요.")


def launch(job):
    ready = job / "ready"
    process = subprocess.Popen(["/usr/bin/open", "-n", "-W", APP, "--args",
                                "--planner-updated", job.name])
    for _ in range(300):
        if ready.exists():
            return True
        if process.poll() is not None:
            return ready.exists()
        time.sleep(0.2)
    return None  # Never replace an app that could still be running.


def install(job, expected, parent):
    require(parent > 1, "Invalid parent")
    for _ in range(300):
        try:
            os.kill(parent, 0)
        except ProcessLookupError:
            break
        time.sleep(0.1)
    else:
        raise Problem("기존 앱이 종료되지 않아 설치를 중단했습니다.")
    lock = (ROOT.parent / "instance.lock").open("a")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        lock.close()
        raise Problem("다른 Winter Planner가 열려 있어 교체하지 않았습니다.")
    stage = None
    swapped = False
    try:
        current = version(info(APP))
        require(newer(expected, current), "설치된 버전이 변경되었습니다.")
        team = verify(APP, current)
        stage = Path(tempfile.mkdtemp(dir=APP.parent, prefix=".winter-install-"))
        other = stage / APP.name
        subprocess.run(["/usr/bin/ditto", job / APP.name, other], check=True)
        verify(other, expected, team)
        exchange(APP, other)
        swapped = True
        verify(APP, expected, team)
        lock.close()
        result = launch(job)
        if result is None:
            stage = None  # keep old bundle for manual recovery
            raise Problem("새 앱의 시작 확인이 지연됐습니다. 이전 앱 위치 " + str(other))
        require(result, "새 앱이 시작되지 않아 이전 버전으로 복구했습니다.")
        shutil.rmtree(job / APP.name, ignore_errors=True)
    except Exception:
        if swapped and stage is not None:
            try:
                exchange(APP, other)
            except Exception as exc:
                stage = None
                raise Problem("이전 앱 수동 복구 위치 " + str(other)) from exc
        lock.close()
        if not swapped or stage is not None:
            subprocess.run(["/usr/bin/open", APP], check=False)
        raise
    finally:
        lock.close()
        if stage is not None:
            shutil.rmtree(stage, ignore_errors=True)


def main(args):
    os.umask(0o077)
    if args == ["check"]:
        print(json.dumps(latest(credential())))
        return
    mode, key, name, number, value = args
    require(re.fullmatch(r"[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}", key), "Invalid update ID")
    job = ROOT / key
    require(job.is_dir() and not job.is_symlink(), "업데이트 폴더를 확인하세요.")
    expected = version(dict(CFBundleShortVersionString=name, CFBundleVersion=number))
    if mode == "prepare":
        prepare(job, expected, value, credential())
    elif mode == "install":
        try:
            install(job, expected, int(value))
        except Exception as error:
            (job / "failure.txt").write_text(str(error))
            subprocess.run(["/usr/bin/open", job], check=False)
            raise


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except Problem as exc:
        sys.exit(str(exc))
    except Exception:
        sys.exit("업데이트에 실패했습니다. 네트워크, 설치 경로, 서명 또는 빌드 기록을 확인하세요.")
