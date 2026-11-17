#!/usr/bin/env bash
# Sets the user-facing version and bumps the build number by one.
#
#   scripts/set_version.sh 0.2.0      (or: make version V=0.2.0)
#
# CFBundleShortVersionString is what people see (and names the DMG);
# CFBundleVersion must only ever go up, so macOS can tell builds apart.
set -euo pipefail
cd "$(dirname "$0")/.."

NEW="${1:-}"
if [[ ! "$NEW" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]; then
    echo "usage: scripts/set_version.sh <major.minor[.patch]>  (e.g. 0.2.0)" >&2
    exit 1
fi

PLIST="Resources/Info.plist"
OLD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
NEXT=$((BUILD + 1))

# Edit in place with sed rather than PlistBuddy, which would reformat the whole file.
sed -i '' \
    -e "/<key>CFBundleShortVersionString<\/key>/{n;s|<string>.*</string>|<string>$NEW</string>|;}" \
    -e "/<key>CFBundleVersion<\/key>/{n;s|<string>.*</string>|<string>$NEXT</string>|;}" \
    "$PLIST"
plutil -lint -s "$PLIST"
echo "Version $OLD ($BUILD) -> $NEW ($NEXT)"
