set -eu
cd "$(dirname "$0")/.."
r=$(mktemp -d)
trap 'rm -rf "$r"' EXIT
: "${ROBOLECTRIC_DIR:?Set ROBOLECTRIC_DIR}"
mkdir -p "$r/classes" "$r/gen"
cp -R res "$r/resTemp"
python3 widget_layout.py "$r/resTemp"
"$BUILD_TOOLS/aapt2" compile --dir "$r/resTemp" -o "$r/res.zip"
"$BUILD_TOOLS/aapt2" link --java "$r/gen" -I "$PLATFORM_JAR" --manifest AndroidManifest.xml -o "$r/test.apk" "$r/res.zip"
cp=$(echo "$ROBOLECTRIC_DIR"/libs/*.jar | tr ' ' ':')
java -jar "$ECJ" -1.8 -proc:none -nowarn -bootclasspath "$PLATFORM_JAR:$BUILD_TOOLS/core-lambda-stubs.jar" -cp "$cp" -d "$r/classes" *.java "$r/gen/io/github/lunarjg/winterplanner/R.java" tests/NativeTest.java
java -Drobolectric.offline=true -Drobolectric.dependency.dir="$ROBOLECTRIC_DIR/sdk" -cp "$r/classes:$cp:$ROBOLECTRIC_DIR/sdk/*" org.junit.runner.JUnitCore io.github.lunarjg.winterplanner.NativeTest
