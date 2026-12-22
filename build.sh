#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

VERSION="1.0.0"
BUILD="$(date +%Y%m%d%H%M)"
APP="build/Pi-door.app"

if [ ! -f Resources/AppIcon.icns ]; then
    echo "Rendering app icon…"
    tmp="$(mktemp -d)/AppIcon.iconset"
    swift tools/make-icon.swift Resources/pihole-logo.svg "$tmp"
    iconutil -c icns "$tmp" -o Resources/AppIcon.icns
fi

FLAGS=(-c release)
if [ "${1:-}" = "--release" ]; then
    FLAGS+=(--arch arm64 --arch x86_64)
    SIGN_IDENTITY="-"
fi
swift build "${FLAGS[@]}"
BIN="$(swift build "${FLAGS[@]}" --show-bin-path)/PiDoor"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Pi-door"
strip -x "$APP/Contents/MacOS/Pi-door"
cp Resources/AppIcon.icns Resources/pihole-logo.svg "$APP/Contents/Resources/"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"

IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null \
    | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')}"
codesign --force --options runtime --timestamp=none --sign "${IDENTITY:--}" "$APP"
echo "Signed with: ${IDENTITY:-ad hoc}"
echo "Built $APP"

if [ "${1:-}" = "--release" ]; then
    ZIP="build/Pi-door-$VERSION.zip"
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
    echo "Packaged $ZIP"
fi

if [ "${1:-}" = "--install" ]; then
    pkill -x Pi-door 2>/dev/null && sleep 1 || true
    rm -rf /Applications/Pi-door.app
    cp -R "$APP" /Applications/
    echo "Installed to /Applications/Pi-door.app"
    open /Applications/Pi-door.app
fi
