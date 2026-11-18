#!/usr/bin/env bash
# Publishes the DMG and appcast built by `make dmg appcast` as a GitHub release.
# Mochi's update feed is the latest release's appcast.xml, so this is also what
# makes existing users see the update.
#
#   scripts/publish_release.sh [release-notes.md]
#
# MOCHI_RELEASE_REPO   owner/name of the public repo for downloads (default
#                      MufeezQadri/mochi; it must match SUFeedURL in Info.plist).
set -euo pipefail
cd "$(dirname "$0")/.."

REPO="${MOCHI_RELEASE_REPO:-MufeezQadri/mochi}"
NOTES="${1:-}"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
DMG="build/Mochi-$VERSION.dmg"
for f in "$DMG" build/appcast.xml; do
    [[ -f "$f" ]] || { echo "error: $f missing; run: make dmg appcast" >&2; exit 1; }
done
grep -q "releases/download/v$VERSION/Mochi-$VERSION.dmg" build/appcast.xml \
    || { echo "error: build/appcast.xml is not for $VERSION; run: make appcast" >&2; exit 1; }

NOTE_ARGS=(--notes "Mochi $VERSION")
[[ -n "$NOTES" ]] && NOTE_ARGS=(--notes-file "$NOTES")
gh release create "v$VERSION" "$DMG" build/appcast.xml \
    --repo "$REPO" --title "Mochi $VERSION" --latest "${NOTE_ARGS[@]}"
echo "Published: https://github.com/$REPO/releases/tag/v$VERSION"
