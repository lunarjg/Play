#!/usr/bin/env bash
# Creates the Google Play *upload key* and prints what to put into GitHub Secrets and Google Cloud.
# Run on your own computer (needs Java's keytool). Keep the .jks file and password safe:
# losing them means asking Google support to reset the upload key.
set -euo pipefail

out="${1:-noteviewer-upload.jks}"
alias="${2:-upload}"
if [ -e "$out" ]; then echo "$out already exists — not overwriting." >&2; exit 1; fi

read -rsp "Keystore password (min 6 chars): " pw; echo
read -rsp "Repeat password: " pw2; echo
[ "$pw" = "$pw2" ] || { echo "Passwords differ." >&2; exit 1; }

keytool -genkeypair -keystore "$out" -alias "$alias" -keyalg RSA -keysize 2048 -validity 10000 \
  -storepass "$pw" -keypass "$pw" -dname "CN=Note Viewer" >/dev/null

base64 < "$out" | tr -d '\n' > "$out.base64.txt"

cat <<INFO

Created $out

GitHub → repository Settings → Secrets and variables → Actions → New repository secret:
  UPLOAD_KEYSTORE_BASE64   = contents of $out.base64.txt
  UPLOAD_KEYSTORE_PASSWORD = the password you just typed
  UPLOAD_KEY_ALIAS         = $alias
  UPLOAD_KEY_PASSWORD      = the password you just typed

Upload key fingerprints (add the SHA-1 as another Android OAuth client in Google Cloud):
INFO
keytool -list -v -keystore "$out" -alias "$alias" -storepass "$pw" | grep -E 'SHA1|SHA256'
echo
echo "Delete $out.base64.txt after copying it into GitHub."
