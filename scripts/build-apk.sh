#!/usr/bin/env bash
# Compila y firma el APK de Archivo Epstein: Verdad Documentada sin Gradle:
# aapt2 + javac + d8 + zipalign + apksigner. © 2026 Héctor Valencia.
# La llave vive FUERA del repo, en ../archivo-epstein-en-espanol/keys/,
# y jamás se sube ni se comparte.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOOLS="${TOOLS:-$HOME/workspace/tools}"
JAVA_HOME="${JAVA_HOME:-$TOOLS/jdk-17.0.21.1+2}"
export JAVA_HOME
export PATH="$JAVA_HOME/bin:$PATH"
ANDROID_JAR="${ANDROID_JAR:-$TOOLS/android-35/android.jar}"
BUILD_TOOLS="${BUILD_TOOLS:-$TOOLS/android-15}"
KEYSTORE="${KEYSTORE:-$ROOT/../archivo-epstein-en-espanol/keys/el-archivo-sin-humo.keystore}"
KEY_PASS_FILE="${KEY_PASS_FILE:-$ROOT/../archivo-epstein-en-espanol/keys/pass.txt}"
OUT="${OUT:-$ROOT/archivo-epstein-verdad-documentada.apk}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

test -f "$ROOT/index.html"
mkdir -p "$WORK/assets" "$WORK/classes" "$WORK/dex" "$WORK/compiled"
for item in index.html hv-intro.js qr-descarga.png LICENSE AUTORIA.md CREDITOS-FOTOS.md; do
  cp "$ROOT/$item" "$WORK/assets/"
done
cp -r "$ROOT/fotos" "$WORK/assets/"
cp -r "$ROOT/audio" "$WORK/assets/"

"$BUILD_TOOLS/aapt2" compile --dir "$ROOT/android/app/src/main/res" -o "$WORK/compiled/res.zip"
"$BUILD_TOOLS/aapt2" link \
  -I "$ANDROID_JAR" \
  --manifest "$ROOT/android/app/src/main/AndroidManifest.xml" \
  -A "$WORK/assets" \
  -o "$WORK/unsigned.apk" \
  "$WORK/compiled/res.zip"

javac -encoding UTF-8 -source 17 -target 17 -cp "$ANDROID_JAR" -d "$WORK/classes" \
  "$ROOT/android/app/src/main/java/com/hectorvalencia/elarchivosinhumo/MainActivity.java"
"$BUILD_TOOLS/d8" --lib "$ANDROID_JAR" --min-api 24 --output "$WORK/dex" \
  $(find "$WORK/classes" -name '*.class')
cp "$WORK/unsigned.apk" "$WORK/with-dex.apk"
(cd "$WORK/dex" && zip -q "$WORK/with-dex.apk" classes.dex)

"$BUILD_TOOLS/zipalign" -p -f 4 "$WORK/with-dex.apk" "$WORK/aligned.apk"
head -n 1 "$KEY_PASS_FILE" > "$WORK/pass.txt"
head -n 1 "$KEY_PASS_FILE" >> "$WORK/pass.txt"
chmod 600 "$WORK/pass.txt"
"$BUILD_TOOLS/apksigner" sign \
  --ks "$KEYSTORE" --ks-key-alias elarchivosinhumo \
  --ks-pass "file:$WORK/pass.txt" --key-pass "file:$WORK/pass.txt" \
  --out "$OUT" "$WORK/aligned.apk"
rm -f "$OUT.idsig"
"$BUILD_TOOLS/apksigner" verify --verbose --print-certs "$OUT" | head -8
"$BUILD_TOOLS/zipalign" -c -p 4 "$OUT"
"$BUILD_TOOLS/aapt" dump badging "$OUT" | head -5
sha256sum "$OUT"
ls -lh "$OUT"
