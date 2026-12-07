#!/bin/bash
# Builds build/Muffle.app (universal: Apple silicon + Intel) and build/sonyctl.
#
# Usage: ./build.sh [install]
#   install   also copy the app to ~/Applications and launch it
#
# Env:
#   VERSION   marketing version (default: from the latest git tag, else 0.0.0-dev)
#   SIGN_ID   codesigning identity (default: the first "Developer ID Application" in the
#             keychain, else ad-hoc "-", which runs locally but can't be notarized)
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${VERSION:-$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)}"
VERSION="${VERSION:-0.0.0-dev}"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 0)"
if [ -z "${SIGN_ID:-}" ]; then
    SIGN_ID="$(security find-identity -v -p codesigning \
        | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)"
    SIGN_ID="${SIGN_ID:--}"
fi

swift build -c release --arch arm64 --arch x86_64 --product Muffle
swift build -c release --arch arm64 --arch x86_64 --product sonyctl
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

APP="build/Muffle.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Muffle" "$APP/Contents/MacOS/Muffle"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"
cp "$BIN/sonyctl" build/sonyctl

# Hardened runtime + secure timestamp are both required for notarization.
if [ "$SIGN_ID" = "-" ]; then
    echo "warning: no Developer ID found, signing ad-hoc (local use only)" >&2
    codesign --force --sign - "$APP"
    codesign --force --sign - build/sonyctl
else
    codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
    codesign --force --options runtime --timestamp --sign "$SIGN_ID" build/sonyctl
fi
codesign --verify --strict "$APP"
echo "built: $(pwd)/$APP  (v$VERSION build $BUILD_NUMBER, signed: $SIGN_ID)"

if [ "${1:-}" = "install" ]; then
    pkill -x Muffle 2>/dev/null || true
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/Muffle.app"
    cp -R "$APP" "$HOME/Applications/"
    open "$HOME/Applications/Muffle.app"
    echo "installed: $HOME/Applications/Muffle.app"
fi
