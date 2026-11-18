#!/bin/zsh
# Builds Perch.app next to this script. Pass "run" to (re)launch it.
set -e
cd "$(dirname "$0")"
swift build -c release
APP=Perch.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp .build/release/Perch "$APP/Contents/MacOS/Perch"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP" >/dev/null 2>&1
echo "Built $PWD/$APP"
if [[ "$1" == "run" ]]; then
  pkill -x Perch 2>/dev/null && sleep 1 || true
  open "$APP"
fi
