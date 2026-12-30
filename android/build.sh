#!/bin/sh
# Builds leave-planner.apk with an Android SDK or the Ubuntu CLI tools.
# Usage: KEYSTORE=/path/key.p12 KEYPASS=... ./build.sh (never commit the key)
set -eu
cd "$(dirname "$0")"

SDK_ROOT=${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}
if [ -z "$SDK_ROOT" ] && [ -d "$HOME/Library/Android/sdk" ]; then
  SDK_ROOT="$HOME/Library/Android/sdk"
fi
if [ -z "$SDK_ROOT" ] && [ -d /usr/lib/android-sdk ]; then
  SDK_ROOT=/usr/lib/android-sdk
fi

if [ -n "$SDK_ROOT" ]; then
  if [ -z "${ANDROID_JAR:-}" ]; then
    PLATFORM=$(find "$SDK_ROOT/platforms" -mindepth 1 -maxdepth 1 -type d -name 'android-*' | sort -V | tail -n 1)
    ANDROID_JAR="$PLATFORM/android.jar"
  fi
  if [ -n "${ANDROID_BUILD_TOOLS:-}" ]; then
    BT="$ANDROID_BUILD_TOOLS"
  else
    BT=$(find "$SDK_ROOT/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -n 1)
  fi
  AAPT="$BT/aapt"
  ZIPALIGN="$BT/zipalign"
  APKSIGNER="$BT/apksigner"
else
  ANDROID_JAR=${ANDROID_JAR:-/usr/lib/android-sdk/platforms/android-23/android.jar}
  AAPT=$(command -v aapt)
  ZIPALIGN=$(command -v zipalign)
  APKSIGNER=$(command -v apksigner)
fi

if [ -z "${KEYSTORE:-}" ] || [ -z "${KEYPASS:-}" ]; then
  echo 'Set KEYSTORE and KEYPASS to an Android signing key.' >&2
  exit 1
fi
if [ ! -f "$ANDROID_JAR" ]; then
  echo "Android platform jar not found: $ANDROID_JAR" >&2
  exit 1
fi

rm -rf build && mkdir -p build/gen build/cls build/dex
"$AAPT" package -f -m -M AndroidManifest.xml -S res -I "$ANDROID_JAR" -J build/gen -F build/a.apk
javac -nowarn -source 8 -target 8 -bootclasspath "$ANDROID_JAR" -d build/cls $(find src build/gen -name '*.java')

if [ -n "$SDK_ROOT" ] && [ -x "$BT/d8" ]; then
  jar cf build/compiled.jar -C build/cls .
  "$BT/d8" --lib "$ANDROID_JAR" --min-api 23 --output build/dex build/compiled.jar
  (cd build && "$AAPT" add -k a.apk dex/classes.dex >/dev/null)
else
  dalvik-exchange --dex --min-sdk-version=23 --output=build/classes.dex build/cls
  (cd build && "$AAPT" add -k a.apk classes.dex >/dev/null)
fi

"$ZIPALIGN" -f 4 build/a.apk build/aligned.apk
KEYPASS="$KEYPASS" "$APKSIGNER" sign --ks "$KEYSTORE" --ks-pass env:KEYPASS --out build/leave-planner.apk build/aligned.apk
"$APKSIGNER" verify --verbose --print-certs build/leave-planner.apk
