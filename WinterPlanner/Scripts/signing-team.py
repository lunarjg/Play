"""Resolve a macOS Release team locally. Only the team ID goes to stdout."""
import json
import re
import subprocess
import sys
from pathlib import Path


def command(*args, data=None):
    try:
        p = subprocess.run(args, input=data, capture_output=True, check=True)
        return (p.stdout + p.stderr).decode(errors="replace")
    except (OSError, subprocess.CalledProcessError):
        return ""


def valid(value):
    return bool(re.fullmatch(r"[A-Z0-9]{10}", value))


def development_teams():
    # The suffix in an identity's display name can be a personal ID.
    # Match usable identities to public certificates and use the subject OU.
    identities = command("security", "find-identity", "-v", "-p", "codesigning")
    hashes = set(re.findall(r'\b([0-9A-Fa-f]{40})\s+"Apple Development:', identities))
    hashes = {h.upper() for h in hashes}
    if not hashes:
        return set()
    pem = command("security", "find-certificate", "-a", "-c", "Apple Development:", "-p")
    teams = set()
    for cert in re.findall(r"-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----", pem, re.S):
        text = command("openssl", "x509", "-noout", "-sha1", "-fingerprint",
                       "-subject", "-nameopt", "RFC2253", data=(cert + "\n").encode())
        fingerprint = re.search(r"fingerprint\s*=\s*([0-9a-f:]+)", text, re.I)
        unit = re.search(r"(?:^subject=\s*|,)OU=([A-Z0-9]{10})(?:,|$)", text, re.M)
        if fingerprint and unit and fingerprint[1].replace(":", "").upper() in hashes:
            teams.add(unit[1])
    return teams


def project_teams(scheme):
    raw = command("plutil", "-convert", "json", "-o", "-", "WinterPlanner.xcodeproj/project.pbxproj")
    try:
        objects = json.loads(raw)["objects"]
        teams = set()
        for target in objects.values():
            if target.get("isa") != "PBXNativeTarget" or target.get("name") not in (scheme, scheme + "Widget"):
                continue
            for key in objects[target["buildConfigurationList"]]["buildConfigurations"]:
                config = objects[key]
                value = config["buildSettings"].get("DEVELOPMENT_TEAM", "")
                if config["name"] == "Release" and valid(value):
                    teams.add(value)
        return teams
    except (ValueError, KeyError, TypeError):
        return set()


def prior_team(app):
    text = command("codesign", "-dv", "--verbose=4", str(app))
    if not re.search(r"^Identifier=io\.github\.lunarjg\.WinterPlanner$", text, re.M):
        return None
    team = re.search(r"^TeamIdentifier=([A-Z0-9]{10})$", text, re.M)
    return team[1] if team else None


def resolve(scheme):
    project = project_teams(scheme)
    if len(project) == 1:
        return project.pop(), "Xcode 프로젝트"
    teams = development_teams()
    if not project:
        for folder in (Path("/Applications"), Path.home() / "Applications"):
            app = folder / "Winter Planner.app"
            if app.is_dir():
                previous = prior_team(app)
                if previous and (not teams or previous in teams):
                    return previous, "기존 설치본"
        if len(teams) == 1:
            return teams.pop(), "Apple Development 인증서"
    choices = sorted(teams | project)
    if choices:
        print("서명할 Team을 선택하세요.", file=sys.stderr)
        for index, team in enumerate(choices, 1):
            print(f"  {index}. {team}", file=sys.stderr)
    if sys.stdin.isatty():
        print("팀 번호 또는 Team ID 10자를 입력하세요. 빈칸은 취소입니다." if choices else
              "Team ID 10자를 입력하세요. 모르면 Enter로 취소하세요.", file=sys.stderr)
        value = sys.stdin.readline().strip().upper()
        if valid(value):
            return value, "입력한 Team"
        if value in [str(i) for i in range(1, len(choices) + 1)]:
            return choices[int(value) - 1], "선택한 Team"
    raise SystemExit(f"팀을 결정하지 못했습니다. 이 폴더의 WinterPlanner.xcodeproj에서 "
                     f"{scheme} 및 {scheme}Widget → Signing & Capabilities → All → Team을 지정하세요.")


if __name__ == "__main__":
    team, source = resolve(sys.argv[1])
    print(f"{source}에서 확인한 Team을 앱과 위젯에 함께 적용합니다.", file=sys.stderr)
    print(team)
