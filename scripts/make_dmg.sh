#!/usr/bin/env bash
# Builds a release Notch.app and packages it as build/Notch-<version>.dmg with
# a drag-to-Applications layout.
#
#   scripts/make_dmg.sh
#   NOTCH_SIGN_IDENTITY="Developer ID Application: …" scripts/make_dmg.sh   # real signing
#
# Without a Developer ID identity the app is ad-hoc signed: it runs on this Mac,
# but on other Macs Gatekeeper asks the user to approve it the first time
# (right-click › Open, or System Settings › Privacy & Security › Open Anyway).
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/bundle.sh release

APP="build/Notch.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="build/Notch-$VERSION.dmg"
IDENTITY="${NOTCH_SIGN_IDENTITY:--}"

# Re-sign inside-out (framework first, then the app) with the chosen identity.
if [[ "$IDENTITY" != "-" ]]; then
    if [[ -d "$APP/Contents/Frameworks/MediaRemoteAdapter.framework" ]]; then
        codesign --force --options runtime --timestamp --sign "$IDENTITY" \
            "$APP/Contents/Frameworks/MediaRemoteAdapter.framework"
    fi
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
fi
codesign --verify --deep --strict "$APP"

STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

rm -f "$DMG"
hdiutil create -quiet -volname "Notch" -srcfolder "$STAGING" -fs HFS+ -format UDZO -ov "$DMG"
hdiutil verify -quiet "$DMG"

if [[ "$IDENTITY" != "-" ]]; then
    codesign --force --sign "$IDENTITY" "$DMG"
fi

echo "Built $DMG ($(du -h "$DMG" | cut -f1 | xargs))"
