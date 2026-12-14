#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

INSTALL=0
DMG=0
LAUNCH=1

for arg in "$@"; do
    case "$arg" in
        --install) INSTALL=1 ;;
        --dmg) DMG=1 ;;
        --no-launch) LAUNCH=0 ;;
        -h|--help)
            echo "Usage: scripts/build_app.sh [--install] [--dmg] [--no-launch]"
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)"
APP_NAME="Dopamine"
BUNDLE_ID="com.infinition.Dopamine"
DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"

echo "Building release binary..."
swift build -c release

BIN="$ROOT/.build/release/$APP_NAME"
if [ ! -x "$BIN" ]; then
    echo "Missing binary at $BIN" >&2
    exit 1
fi

if [ ! -f "$ROOT/Resources/AppIcon.icns" ]; then
    echo "Generating app icon..."
    swift "$ROOT/scripts/generate_icon.swift" "$ROOT/Resources/AppIcon.icns" "$ROOT/.github/dopamine.png"
fi

echo "Assembling $APP..."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

for lproj in "$ROOT"/Resources/*.lproj; do
    [ -d "$lproj" ] || continue
    cp -R "$lproj" "$APP/Contents/Resources/"
done

rm -rf "$APP/Contents/Resources/locales"
cp -R "$ROOT/locales" "$APP/Contents/Resources/locales"

echo "Signing ad-hoc..."
codesign --force --deep --sign - --identifier "$BUNDLE_ID" "$APP"
codesign --verify --deep --strict "$APP"

if [ "$DMG" -eq 1 ]; then
    echo "Creating DMG..."
    STAGE="$(mktemp -d)"
    cp -R "$APP" "$STAGE/$APP_NAME.app"
    ln -s /Applications "$STAGE/Applications"
    DMG_PATH="$DIST/$APP_NAME-$VERSION.dmg"
    rm -f "$DMG_PATH"
    hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG_PATH" >/dev/null
    rm -rf "$STAGE"
    echo "DMG: $DMG_PATH"
fi

if [ "$INSTALL" -eq 1 ]; then
    echo "Installing to /Applications..."
    pkill -x "$APP_NAME" 2>/dev/null || true
    sleep 0.5
    rm -rf "/Applications/$APP_NAME.app"
    cp -R "$APP" "/Applications/$APP_NAME.app"
    xattr -cr "/Applications/$APP_NAME.app"
    echo "Installed /Applications/$APP_NAME.app"
fi

if [ "$LAUNCH" -eq 1 ]; then
    pkill -x "$APP_NAME" 2>/dev/null || true
    sleep 0.5
    if [ "$INSTALL" -eq 1 ]; then
        open "/Applications/$APP_NAME.app"
    else
        open "$APP"
    fi
    echo "Launched $APP_NAME"
fi
