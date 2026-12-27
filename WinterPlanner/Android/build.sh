#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
sdk=${ANDROID_HOME:?Set ANDROID_HOME}
tools=${BUILD_TOOLS:-$sdk/build-tools/35.0.0}
platform=${PLATFORM_JAR:-$sdk/platforms/android-35/android.jar}
out=${OUTPUT:-$PWD/WinterPlanner.apk}
key=${KEYSTORE:?Provide a private APK signing keystore outside the repository}
: "${STORE_PASSWORD:?Provide STORE_PASSWORD}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp"/{assets,classes,dex}
cp -R res "$tmp/res"
python3 widget_layout.py "$tmp/res"
cp ../Resources/catalog.json "$tmp/assets/catalog.json"
"$tools/aapt2" compile --dir "$tmp/res" -o "$tmp/res.zip"
"$tools/aapt2" link --java "$tmp/gen" -I "$platform" --manifest AndroidManifest.xml -A "$tmp/assets" -o "$tmp/base.apk" "$tmp/res.zip"
if [[ -n ${ECJ:-} ]]; then
  java -jar "$ECJ" -1.8 -proc:none -bootclasspath "$platform:$tools/core-lambda-stubs.jar" -d "$tmp/classes" [A-Z]*.java "$tmp/gen/io/github/lunarjg/winterplanner/R.java"
else
  javac -source 8 -target 8 -bootclasspath "$platform:$tools/core-lambda-stubs.jar" -d "$tmp/classes" [A-Z]*.java "$tmp/gen/io/github/lunarjg/winterplanner/R.java"
fi
"$tools/d8" --lib "$platform" --min-api 26 --output "$tmp/dex" "$tmp"/classes/io/github/lunarjg/winterplanner/*.class
(cd "$tmp/dex" && zip -q ../base.apk classes.dex)
"$tools/zipalign" -f 4 "$tmp/base.apk" "$tmp/aligned.apk"
"$tools/apksigner" sign --ks "$key" --ks-pass env:STORE_PASSWORD --out "$out" "$tmp/aligned.apk"
"$tools/apksigner" verify --verbose "$out"
"$tools/aapt" dump badging "$out" | grep -E 'package:|launchable-activity:|sdkVersion|targetSdkVersion'
