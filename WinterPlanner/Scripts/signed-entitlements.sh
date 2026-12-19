#!/bin/bash
# Keep diagnostics on stderr. Only emit a validated plist on stdout.
set -eu
bundle="$1"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
read_plist() {
  codesign -d "$@" "$bundle" > "$tmp/signed.plist" &&
    test -s "$tmp/signed.plist" &&
    plutil -lint "$tmp/signed.plist" >/dev/null
}
# New codesign can default to a human-readable [Dict] instead of XML.
if ! read_plist --entitlements - --xml && ! read_plist --entitlements :-; then
  echo "서명 권한을 plist로 읽지 못했습니다. 권한 여부를 판정할 수 없습니다. $bundle" >&2
  exit 1
fi
cat "$tmp/signed.plist"
