#!/bin/bash
# Builds, signs, notarizes and publishes a Muffle release from this Mac.
#
# Usage: ./release.sh 1.2.0              build + notarize + tag v1.2.0 + GitHub release
#        ./release.sh 1.2.0 --no-publish build + notarize only (dist/Muffle-1.2.0.dmg)
#
# One-time setup:
#   - "Developer ID Application" certificate in the login keychain
#   - notarytool credentials:  xcrun notarytool store-credentials muffle-notary \
#                                --apple-id <email> --team-id <TEAMID> --password <app-specific>
#   - gh auth login
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${1:-}"
PUBLISH=1
[ "${2:-}" = "--no-publish" ] && PUBLISH=0
NOTARY_PROFILE="${NOTARY_PROFILE:-muffle-notary}"
TAG="v$VERSION"
DMG="dist/Muffle-$VERSION.dmg"

die() { echo "release: $*" >&2; exit 1; }
step() { printf '\n==> %s\n' "$*"; }

# --- checks -----------------------------------------------------------------
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "usage: ./release.sh X.Y.Z [--no-publish]"
security find-identity -v -p codesigning | grep -q "Developer ID Application" \
    || die "no Developer ID Application certificate in the keychain"
xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1 \
    || die "notarytool profile '$NOTARY_PROFILE' missing (see setup in this file)"
if [ $PUBLISH = 1 ]; then
    [ -z "$(git status --porcelain)" ] || die "working tree has uncommitted changes"
    [ "$(git branch --show-current)" = "main" ] || die "release from main"
    git fetch --quiet --tags origin
    [ -z "$(git tag -l "$TAG")" ] || die "tag $TAG already exists"
    [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || die "main isn't pushed / up to date with origin"
    gh auth status >/dev/null 2>&1 || die "gh isn't logged in"
fi

notarize() {   # notarize <file>
    local out id
    out="$(xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait 2>&1)" || true
    echo "$out" | grep -E "^ *(id|status): " | sort -u | sed "s/^ */    /"
    if ! echo "$out" | grep -q "status: Accepted"; then
        id="$(echo "$out" | sed -n 's/^ *id: //p' | head -1)"
        [ -n "$id" ] && xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" >&2
        die "notarization failed for $1"
    fi
}

# --- build + sign -----------------------------------------------------------
step "Building Muffle $VERSION"
VERSION="$VERSION" ./build.sh

# --- notarize the app -------------------------------------------------------
step "Notarizing Muffle.app"
mkdir -p dist
ZIP="$(mktemp -d)/Muffle.zip"
ditto -c -k --keepParent build/Muffle.app "$ZIP"
notarize "$ZIP"
xcrun stapler staple -q build/Muffle.app

# --- DMG --------------------------------------------------------------------
step "Packaging $DMG"
STAGE="$(mktemp -d)/Muffle"
mkdir -p "$STAGE"
cp -R build/Muffle.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -quiet -volname "Muffle" -srcfolder "$STAGE" -fs HFS+ -format UDZO "$DMG"
SIGN_ID="$(security find-identity -v -p codesigning \
    | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)"
codesign --force --timestamp --sign "$SIGN_ID" "$DMG"

step "Notarizing $DMG"
notarize "$DMG"
xcrun stapler staple -q "$DMG"

# --- verify -----------------------------------------------------------------
step "Verifying with Gatekeeper"
spctl --assess --type execute -vv build/Muffle.app 2>&1 | sed 's/^/    /'
spctl --assess --type open --context context:primary-signature -vv "$DMG" 2>&1 | sed 's/^/    /'
SHA="$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
echo "    sha256: $SHA"

if [ $PUBLISH = 0 ]; then
    echo; echo "Done (not published): $DMG"
    exit 0
fi

# --- publish ----------------------------------------------------------------
step "Publishing $TAG"
git tag -a "$TAG" -m "Muffle $VERSION"
git push --quiet origin "$TAG"
NOTES_ARGS=(--generate-notes)
PREV="$(git describe --tags --abbrev=0 "$TAG^" 2>/dev/null || true)"
[ -n "$PREV" ] && NOTES_ARGS+=(--notes-start-tag "$PREV")
gh release create "$TAG" "$DMG" \
    --title "Muffle $VERSION" \
    "${NOTES_ARGS[@]}" \
    --notes "Download **Muffle-$VERSION.dmg**, open it and drag Muffle to Applications.

Signed with Developer ID and notarized by Apple. Requires macOS 14 or later.

SHA-256: \`$SHA\`"
echo; echo "Published: $(gh release view "$TAG" --json url -q .url)"
