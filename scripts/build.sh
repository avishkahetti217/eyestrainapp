#!/bin/bash
# Builds EyeRest.app into ./build. Pass --install to copy it to /Applications and launch it.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP="build/EyeRest.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/EyeRest "$APP/Contents/MacOS/EyeRest"
cp Resources/Info.plist "$APP/Contents/Info.plist"

if [ ! -f build/AppIcon.icns ]; then
  rm -rf build/AppIcon.iconset
  swift scripts/make_icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$APP"
echo "Built $APP"

if [ "${1:-}" = "--install" ]; then
  DEST="/Applications"
  if [ ! -w "$DEST" ]; then DEST="$HOME/Applications"; mkdir -p "$DEST"; fi
  pkill -x EyeRest 2>/dev/null || true
  sleep 0.5
  rm -rf "$DEST/EyeRest.app"
  cp -R "$APP" "$DEST/"
  open "$DEST/EyeRest.app"
  echo "Installed to $DEST/EyeRest.app and launched."
fi
