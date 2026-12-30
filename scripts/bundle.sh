#!/usr/bin/env bash
# Builds the Swift package and wraps the binary in build/Mochi.app, together
# with the MediaRemote adapter (universal now playing):
#
#   Contents/Frameworks/MediaRemoteAdapter.framework        loaded by /usr/bin/perl, never linked
#   Contents/Resources/mediaremote-adapter/mediaremote-adapter.pl
#   Contents/Resources/mediaremote-adapter/LICENSE, VERSION (BSD-3-Clause notice)
#
# Usage: scripts/bundle.sh [debug|release]
#   MOCHI_SCRATCH_PATH=<dir>  use a different SwiftPM scratch path (default .build)
#   MOCHI_SKIP_ADAPTER=1      leave the adapter out (Mochi falls back to AppleScript)
#   MOCHI_ARCHS="arm64 x86_64"  architectures to build. Release defaults to both
#                             (a universal binary for Apple silicon and Intel);
#                             debug defaults to this Mac's own, which is faster.
#   MOCHI_LOCAL_SIGN_IDENTITY=<identity or SHA-1>  sign with this certificate
#                             instead of ad-hoc (e.g. a free "Apple Development"
#                             one). An ad-hoc signature changes with every build,
#                             so macOS treats each build as a new app and asks
#                             again for the Keychain (Gemini key) and other
#                             permissions; a real certificate keeps "Always Allow".
#   MOCHI_SIGN_IDENTITY="Developer ID Application: Name (TEAMID)"  distribution
#                             signing (adds a secure timestamp, as notarization
#                             needs). Wins over MOCHI_LOCAL_SIGN_IDENTITY. Set by
#                             scripts/make_dmg.sh.
# Certificate-signed builds use the hardened runtime and Resources/Mochi.entitlements,
# as notarization requires (ad-hoc builds can't: see SIGN_FLAGS below).
# The app was called Notch before; each NOTCH_* name still works as a fallback.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-debug}"
DIST_ID="${MOCHI_SIGN_IDENTITY:-${NOTCH_SIGN_IDENTITY:-}}"
[[ "$DIST_ID" == "-" ]] && DIST_ID=""
SIGN_ID="${DIST_ID:-${MOCHI_LOCAL_SIGN_IDENTITY:-${NOTCH_LOCAL_SIGN_IDENTITY:--}}}"
SIGN_FLAGS=(--force)
# The hardened runtime only with a real certificate: it lets the app load only
# frameworks from its own team, and an ad-hoc signature has no team, so an
# ad-hoc build with it can't load Sparkle and quits at launch.
[[ "$SIGN_ID" != "-" ]] && SIGN_FLAGS+=(--options runtime)
[[ -n "$DIST_ID" ]] && SIGN_FLAGS+=(--timestamp)
ENTITLEMENTS="Resources/Mochi.entitlements"
SCRATCH="${MOCHI_SCRATCH_PATH:-${NOTCH_SCRATCH_PATH:-.build}}"
SKIP_ADAPTER="${MOCHI_SKIP_ADAPTER:-${NOTCH_SKIP_ADAPTER:-0}}"
if [[ "$CONFIG" == "release" ]]; then
    ARCHS="${MOCHI_ARCHS:-${NOTCH_ARCHS:-arm64 x86_64}}"
else
    ARCHS="${MOCHI_ARCHS:-${NOTCH_ARCHS:-}}"
fi
ARCH_FLAGS=()
for arch in $ARCHS; do ARCH_FLAGS+=(--arch "$arch"); done

# bash 3.2 (macOS) treats an empty array as unbound under `set -u`, hence the ${…+…}.
swift build -c "$CONFIG" --scratch-path "$SCRATCH" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN_DIR="$(swift build -c "$CONFIG" --scratch-path "$SCRATCH" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

APP="build/Mochi.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Mochi" "$APP/Contents/MacOS/Mochi"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# App icon (regenerate with: swift scripts/make_icon.swift Resources).
if [[ -f Resources/AppIcon.icns ]]; then
    cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
else
    echo "warning: Resources/AppIcon.icns missing; the app will use the generic icon" >&2
fi

# Localized strings. SwiftPM compiles Sources/Mochi/Resources/Localizable.xcstrings
# into Mochi_Mochi.bundle (en.lproj/Localizable.strings); the app reads it via
# Bundle.module. Without it the English catalog keys still show.
if [[ -d "$BIN_DIR/Mochi_Mochi.bundle" ]]; then
    cp -R "$BIN_DIR/Mochi_Mochi.bundle" "$APP/Contents/Resources/"
else
    echo "warning: Mochi_Mochi.bundle missing; localized strings will fall back to English keys" >&2
fi

# MediaRemote adapter. A failure here must not break the app build: without
# the adapter Mochi still works through AppleScript (Music and Spotify).
ADAPTER_SRC="Vendor/mediaremote-adapter"
ADAPTER_OUT="$SCRATCH/mediaremote-adapter"
if [[ "$SKIP_ADAPTER" != "1" ]] && "$ADAPTER_SRC/build.sh" "$ADAPTER_OUT"; then
    mkdir -p "$APP/Contents/Frameworks" "$APP/Contents/Resources/mediaremote-adapter"
    # -R keeps the framework's symlinks (Versions/Current) intact.
    cp -R "$ADAPTER_OUT/MediaRemoteAdapter.framework" "$APP/Contents/Frameworks/"
    cp "$ADAPTER_SRC/bin/mediaremote-adapter.pl" "$ADAPTER_SRC/LICENSE" "$ADAPTER_SRC/VERSION" \
        "$APP/Contents/Resources/mediaremote-adapter/"
    codesign "${SIGN_FLAGS[@]}" --sign "$SIGN_ID" "$APP/Contents/Frameworks/MediaRemoteAdapter.framework" >/dev/null
else
    echo "warning: MediaRemote adapter not bundled; now playing is limited to Music and Spotify" >&2
fi

# Sparkle (automatic updates): SwiftPM puts the framework next to the binary.
SPARKLE="$BIN_DIR/Sparkle.framework"
if [[ ! -d "$SPARKLE" ]]; then
    echo "error: $SPARKLE missing (run: swift package resolve)" >&2
    exit 1
fi
mkdir -p "$APP/Contents/Frameworks"
cp -R "$SPARKLE" "$APP/Contents/Frameworks/"
# Inside out, as Sparkle's documentation sets out for re-signing.
SP="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
codesign "${SIGN_FLAGS[@]}" --sign "$SIGN_ID" "$SP/XPCServices/Installer.xpc" >/dev/null
codesign "${SIGN_FLAGS[@]}" --sign "$SIGN_ID" --preserve-metadata=entitlements "$SP/XPCServices/Downloader.xpc" >/dev/null
codesign "${SIGN_FLAGS[@]}" --sign "$SIGN_ID" "$SP/Autoupdate" >/dev/null
codesign "${SIGN_FLAGS[@]}" --sign "$SIGN_ID" "$SP/Updater.app" >/dev/null
codesign "${SIGN_FLAGS[@]}" --sign "$SIGN_ID" "$APP/Contents/Frameworks/Sparkle.framework" >/dev/null

# Character Shadow Clones: Claude Code hook helper + opt-in installer.
HOOK_BIN="$BIN_DIR/mochi-hook"
if [[ -x "$HOOK_BIN" ]]; then
    cp "$HOOK_BIN" "$APP/Contents/MacOS/mochi-hook"
    cp "scripts/install-claude-hooks.sh" "$APP/Contents/Resources/install-claude-hooks.sh"
    chmod +x "$APP/Contents/Resources/install-claude-hooks.sh"
    codesign "${SIGN_FLAGS[@]}" --sign "$SIGN_ID" "$APP/Contents/MacOS/mochi-hook" >/dev/null
else
    echo "warning: $HOOK_BIN missing; Claude hook helper not bundled" >&2
fi

cp THIRD-PARTY-NOTICES.md "$APP/Contents/Resources/THIRD-PARTY-NOTICES.md"
# FreeFlow's dictation engine is compiled in; its MIT licence ships beside the notices.
mkdir -p "$APP/Contents/Resources/freeflow"
cp Vendor/freeflow/LICENSE "$APP/Contents/Resources/freeflow/LICENSE"

codesign "${SIGN_FLAGS[@]}" --entitlements "$ENTITLEMENTS" --sign "$SIGN_ID" "$APP" >/dev/null
codesign --verify --deep --strict "$APP"

echo "Built $APP ($CONFIG, $(lipo -archs "$APP/Contents/MacOS/Mochi"))"
