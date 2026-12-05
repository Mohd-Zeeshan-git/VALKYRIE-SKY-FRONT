#!/usr/bin/env bash
# Builds the release APK from this exact source tree.
#
# This is the build recipe an F-Droid listing (or CI) can run unattended:
#   GODOT_BIN=/path/to/godot ./tools/build_apk.sh
#
# Requires the Godot 4.7 export templates to be installed, and an Android SDK /
# JDK configured in the editor settings. Signing is read from the environment so
# no keystore or password ever lands in the repo:
#
#   export GODOT_ANDROID_KEYSTORE_RELEASE_PATH=/path/to/release.keystore
#   export GODOT_ANDROID_KEYSTORE_RELEASE_USER=your-alias
#   export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=...
#
# Without those, Godot falls back to the debug key and the APK is unsigned for
# store distribution (F-Droid signs the APK it builds itself).
set -euo pipefail

GODOT_BIN="${GODOT_BIN:-godot}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${OUT:-$ROOT/build/VALKYRIE-SKY-FRONT.apk}"

if ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
  echo "error: Godot binary '$GODOT_BIN' not found; set GODOT_BIN" >&2
  exit 1
fi

mkdir -p "$(dirname "$OUT")"

# Import first: a clean checkout has no .godot cache, and exporting without it
# silently ships an empty package.
"$GODOT_BIN" --headless --path "$ROOT" --import
"$GODOT_BIN" --headless --path "$ROOT" --export-release "Android" "$OUT"

if [ ! -s "$OUT" ]; then
  echo "error: export produced no APK at $OUT" >&2
  exit 1
fi

echo "built $OUT ($(du -h "$OUT" | cut -f1))"
