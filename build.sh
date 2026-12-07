#!/bin/bash
# Builds build/HeadphonesBar.app (and build/sonyctl).
# Usage: ./build.sh            build only
#        ./build.sh install    also copy the app to ~/Applications and launch it
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release --product HeadphonesBar
swift build -c release --product sonyctl
BIN="$(swift build -c release --show-bin-path)"

APP="build/HeadphonesBar.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN/HeadphonesBar" "$APP/Contents/MacOS/HeadphonesBar"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp "$BIN/sonyctl" build/sonyctl

# Ad-hoc signature: enough for macOS to remember the Bluetooth permission.
codesign --force --sign - "$APP"
echo "built: $(pwd)/$APP"

if [ "${1:-}" = "install" ]; then
    pkill -x HeadphonesBar 2>/dev/null || true
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/HeadphonesBar.app"
    cp -R "$APP" "$HOME/Applications/"
    open "$HOME/Applications/HeadphonesBar.app"
    echo "installed: $HOME/Applications/HeadphonesBar.app"
fi
