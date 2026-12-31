#!/usr/bin/env bash
# Builds build/mx-dirt.apk. Needs: godot + Android templates, a JDK, apksigner.
# ANDROID_HOME is used when it exists; otherwise a minimal stand-in is made from the
# system's apksigner and adb, which is all a non-Gradle export uses.
set -euo pipefail
cd "$(dirname "$0")/.."
G=${GODOT:-godot}
JAVA_HOME=${JAVA_HOME:-$(dirname "$(dirname "$(readlink -f "$(command -v java)")")")}
SDK=${ANDROID_HOME:-}
if [ -z "$SDK" ]; then
  SDK=$PWD/build/sdk
  mkdir -p "$SDK/platform-tools" "$SDK/build-tools/36.1.0" "$SDK/platforms/android-36" "$SDK/cmdline-tools/latest" "$SDK/cmake/3.10.2.4988404" "$SDK/ndk/28.1.13356709"
  ln -sf "$(command -v adb)" "$SDK/platform-tools/adb"
  ln -sf "$(command -v apksigner)" "$SDK/build-tools/36.1.0/apksigner"
fi
mkdir -p build; touch build/.gdignore
VER=$("$G" --version | cut -d. -f1,2)
CFG=${XDG_CONFIG_HOME:-$HOME/.config}/godot
mkdir -p "$CFG"
cat > "$CFG/editor_settings-$VER.tres" <<T
[gd_resource type="EditorSettings" format=3]

[resource]
export/android/java_sdk_path = "$JAVA_HOME"
export/android/android_sdk_path = "$SDK"
export/android/debug_keystore = "$PWD/android/test.keystore"
export/android/debug_keystore_user = "mxdirt"
export/android/debug_keystore_pass = "android"
T
export GODOT_ANDROID_KEYSTORE_DEBUG_PATH="$PWD/android/test.keystore" GODOT_ANDROID_KEYSTORE_DEBUG_USER=mxdirt GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD=android
"$G" --headless --import >/dev/null 2>&1 || true
"$G" --headless --export-debug Android build/mx-dirt.apk
apksigner verify --print-certs build/mx-dirt.apk | head -3
ls -lh build/mx-dirt.apk
