#!/bin/zsh
# Builds a universal Perch.app and zips it into dist/ for a GitHub release.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release --arch arm64 --arch x86_64 2>&1 | tail -1

APP="dist/Perch.app"
rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Perch" "$APP/Contents/MacOS/Perch"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
echo -n "APPL????" > "$APP/Contents/PkgInfo"
xattr -cr "$APP" # stray Finder attributes make codesign refuse the bundle
codesign --force --deep --sign - "$APP"
ditto -c -k --sequesterRsrc --keepParent "$APP" dist/Perch.zip
lipo -archs "$APP/Contents/MacOS/Perch"
ls -lh dist/Perch.zip
