#!/usr/bin/env bash
# Writes build/appcast.xml, the update feed Mochi checks (SUFeedURL in
# Info.plist), for the DMG that scripts/make_dmg.sh just built.
#
#   scripts/make_appcast.sh [release-notes.md]
#
# The DMG is signed with the private EdDSA key in your login Keychain (made
# once by Sparkle's generate_keys; back it up with `generate_keys -x`). Mochi
# installs an update only if that signature matches SUPublicEDKey.
#
# MOCHI_DOWNLOAD_BASE  where the DMG will be downloadable, without the file name.
#                      Default: this version's GitHub release in MufeezQadri/mochi.
set -euo pipefail
cd "$(dirname "$0")/.."

NOTES="${1:-}"
PLIST="Resources/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
MIN_OS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$PLIST")"
DMG="build/Mochi-$VERSION.dmg"
BASE="${MOCHI_DOWNLOAD_BASE:-https://github.com/MufeezQadri/mochi/releases/download/v$VERSION}"
SIGN_UPDATE=".build/artifacts/sparkle/Sparkle/bin/sign_update"

[[ -f "$DMG" ]] || { echo "error: $DMG missing; run scripts/make_dmg.sh first" >&2; exit 1; }
[[ -x "$SIGN_UPDATE" ]] || swift package resolve >/dev/null

# sparkle:edSignature="…" length="…"
SIGNATURE="$("$SIGN_UPDATE" --account io.github.mufeezqadri.mochi "$DMG")"

DESCRIPTION="<p>Mochi $VERSION</p>"
if [[ -n "$NOTES" ]]; then
    # Plain paragraphs and "- " bullets from a small Markdown file.
    DESCRIPTION="$(awk '
        /^- / { if (!inlist) { print "<ul>"; inlist = 1 } sub(/^- /, ""); print "<li>" $0 "</li>"; next }
        { if (inlist) { print "</ul>"; inlist = 0 } }
        NF { print "<p>" $0 "</p>" }
        END { if (inlist) print "</ul>" }' "$NOTES")"
fi

cat > build/appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Mochi</title>
    <item>
      <title>Mochi $VERSION</title>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MIN_OS</sparkle:minimumSystemVersion>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <description><![CDATA[$DESCRIPTION]]></description>
      <enclosure url="$BASE/Mochi-$VERSION.dmg" $SIGNATURE type="application/x-apple-diskimage"/>
    </item>
  </channel>
</rss>
XML
xmllint --noout build/appcast.xml
echo "Wrote build/appcast.xml for Mochi $VERSION ($BUILD) -> $BASE/Mochi-$VERSION.dmg"
