#!/bin/zsh
# Builds a universal Perch.app and zips it into dist/ for a GitHub release.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release --arch arm64 --arch x86_64 2>&1 | tail -1
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Perch"

# Assemble and sign outside the project folder: synced folders such as Documents keep adding
# Finder attributes to the bundle, and codesign refuses a bundle that has them.
WORK="$(mktemp -d)"
APP="$WORK/Perch.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Perch"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
echo -n "APPL????" > "$APP/Contents/PkgInfo"
xattr -cr "$APP"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"

rm -rf dist && mkdir dist
ditto -c -k --norsrc --keepParent "$APP" dist/Perch.zip
lipo -archs "$APP/Contents/MacOS/Perch"
rm -rf "$WORK"
ls -lh dist/Perch.zip
