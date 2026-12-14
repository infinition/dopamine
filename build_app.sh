#!/usr/bin/env bash
set -euo pipefail

echo "Compilation de Dopamine V2 (Release, optimisee)..."
swift build -c release

APP_DIR="Dopamine.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp .build/release/Dopamine "$APP_DIR/Contents/MacOS/Dopamine"
cp Info.plist "$APP_DIR/Contents/Info.plist"

codesign --force --deep --sign - "$APP_DIR"
echo "Build termine : $APP_DIR"
open "$APP_DIR"
