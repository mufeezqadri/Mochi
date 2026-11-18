#!/usr/bin/env bash
# Builds a universal release Mochi.app and packages it as build/Mochi-<version>.dmg:
# a styled drag-to-Applications window (background, icon layout, volume icon).
#
#   scripts/make_dmg.sh                       # ad-hoc signed (free, no Apple account)
#
#   MOCHI_SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" \
#   MOCHI_NOTARY_PROFILE=mochi \
#   scripts/make_dmg.sh                       # signed + notarized (paid Developer Program)
#
# MOCHI_SIGN_IDENTITY   codesign identity. Unset means ad-hoc ("-"): the app runs, but
#                       on other Macs Gatekeeper blocks the first launch until the user
#                       clicks Open Anyway in System Settings › Privacy & Security.
# MOCHI_NOTARY_PROFILE  notarytool keychain profile, created once with
#                       `xcrun notarytool store-credentials <name>`. Requires a
#                       Developer ID identity. When set, the DMG is notarized and stapled.
# MOCHI_DMG_PLAIN=1     skip the Finder window styling (it needs Finder automation
#                       permission for your terminal; the build falls back to plain
#                       automatically if Finder can't be scripted).
# The app bundle itself is built (and locally signed) by scripts/bundle.sh, so its
# MOCHI_LOCAL_SIGN_IDENTITY etc. apply too. Every NOTCH_* name from when the app was
# called Notch still works as a fallback.
set -euo pipefail
cd "$(dirname "$0")/.."

IDENTITY="${MOCHI_SIGN_IDENTITY:-${NOTCH_SIGN_IDENTITY:--}}"
NOTARY_PROFILE="${MOCHI_NOTARY_PROFILE:-${NOTCH_NOTARY_PROFILE:-}}"
DMG_PLAIN="${MOCHI_DMG_PLAIN:-${NOTCH_DMG_PLAIN:-0}}"
if [[ -n "$NOTARY_PROFILE" && "$IDENTITY" == "-" ]]; then
    echo "error: MOCHI_NOTARY_PROFILE needs MOCHI_SIGN_IDENTITY set to a Developer ID Application identity" >&2
    exit 1
fi

./scripts/bundle.sh release

APP="build/Mochi.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="build/Mochi-$VERSION.dmg"
VOLNAME="Mochi"

# --- Sign ---------------------------------------------------------------------
# Re-sign inside-out (framework first, then the app) with the chosen identity.
# Hardened runtime + a secure timestamp are what notarization requires.
if [[ "$IDENTITY" != "-" ]]; then
    if [[ -d "$APP/Contents/Frameworks/MediaRemoteAdapter.framework" ]]; then
        codesign --force --options runtime --timestamp --sign "$IDENTITY" \
            "$APP/Contents/Frameworks/MediaRemoteAdapter.framework"
    fi
    codesign --force --options runtime --timestamp \
        --entitlements Resources/Mochi.entitlements --sign "$IDENTITY" "$APP"
fi
codesign --verify --deep --strict "$APP"

# --- Stage --------------------------------------------------------------------
WORK="$(mktemp -d)"
MOUNT=""
cleanup() {
    if [[ -n "$MOUNT" ]]; then hdiutil detach -quiet -force "$MOUNT" 2>/dev/null || true; fi
    rm -rf "$WORK"
}
trap cleanup EXIT

STAGING="$WORK/staging"
mkdir -p "$STAGING/.background"
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

swift scripts/make_dmg_background.swift "$WORK/bg" >/dev/null
tiffutil -cathidpicheck "$WORK/bg/background.png" "$WORK/bg/background@2x.png" \
    -out "$STAGING/.background/background.tiff" 2>/dev/null

# --- Build a writable image, style it in Finder, then compress -----------------
RW="$WORK/rw.dmg"
hdiutil create -quiet -volname "$VOLNAME" -srcfolder "$STAGING" -fs HFS+ \
    -format UDRW -size 64m -ov "$RW"
# Not -nobrowse: Finder can only style a volume it can see.
MOUNT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW" \
    | awk -F'\t' '/\/Volumes\// { print $NF; exit }')"
if [[ -z "$MOUNT" ]]; then
    echo "error: could not mount the writable image" >&2
    exit 1
fi

# Window layout. Coordinates match scripts/make_dmg_background.swift. The bounds
# are 28pt taller than the 640x420 background to make room for the title bar.
# Finder is addressed by the mount path, so another mounted "Mochi" volume
# (an older DMG, say) can't be styled by mistake.
style_window() {
    osascript <<EOF
tell application "Finder"
    set dmgFolder to (POSIX file "$MOUNT" as alias)
    open dmgFolder
    set w to container window of dmgFolder
    set current view of w to icon view
    set toolbar visible of w to false
    set statusbar visible of w to false
    set the bounds of w to {200, 120, 840, 568}
    set opts to the icon view options of w
    set arrangement of opts to not arranged
    set icon size of opts to 112
    set text size of opts to 13
    set background picture of opts to (POSIX file "$MOUNT/.background/background.tiff" as alias)
    set position of item "Mochi.app" of dmgFolder to {170, 200}
    set position of item "Applications" of dmgFolder to {470, 200}
    update dmgFolder without registering applications
    delay 1
    close w
end tell
EOF
}
if [[ "$DMG_PLAIN" == "1" ]]; then
    echo "note: MOCHI_DMG_PLAIN=1, skipping window styling"
elif ! style_window >/dev/null 2>"$WORK/finder.err"; then
    echo "warning: Finder could not style the DMG window, so it will open as a plain folder." >&2
    echo "         Allow your terminal to control Finder in System Settings › Privacy & Security ›" >&2
    echo "         Automation, then run this again. Finder said: $(tr '\n' ' ' < "$WORK/finder.err")" >&2
fi

# Custom volume icon: the icon file plus the "has custom icon" flag on the volume
# root. Added after styling, because Finder drops the file while it rewrites the
# window settings.
if [[ -f Resources/AppIcon.icns ]]; then
    cp Resources/AppIcon.icns "$MOUNT/.VolumeIcon.icns"
    SetFile -a C "$MOUNT" 2>/dev/null || echo "warning: SetFile missing; DMG uses the generic volume icon" >&2
fi

chmod -Rf go-w "$MOUNT" 2>/dev/null || true
sync
hdiutil detach -quiet "$MOUNT" || hdiutil detach -quiet -force "$MOUNT"
MOUNT=""

rm -f "$DMG"
hdiutil convert -quiet "$RW" -format UDZO -imagekey zlib-level=9 -o "$DMG"
hdiutil verify -quiet "$DMG"

# --- Sign, notarize and staple the DMG ------------------------------------------
if [[ "$IDENTITY" != "-" ]]; then
    codesign --force --timestamp --sign "$IDENTITY" "$DMG"
fi
if [[ -n "$NOTARY_PROFILE" ]]; then
    echo "Notarizing $DMG (usually a few minutes)…"
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature --verbose "$DMG"
fi

STATUS="ad-hoc signed, not notarized"
LOCAL_ID="${MOCHI_LOCAL_SIGN_IDENTITY:-${NOTCH_LOCAL_SIGN_IDENTITY:-}}"
if [[ -n "$LOCAL_ID" && "$IDENTITY" == "-" ]]; then
    STATUS="app signed with local identity $LOCAL_ID (not Developer ID), not notarized"
fi
if [[ -n "$NOTARY_PROFILE" ]]; then
    STATUS="Developer ID signed, notarized"
elif [[ "$IDENTITY" != "-" ]]; then
    STATUS="signed with $IDENTITY, not notarized"
fi
echo "Built $DMG ($(du -h "$DMG" | cut -f1 | xargs); $(lipo -archs "$APP/Contents/MacOS/Mochi"); $STATUS)"
