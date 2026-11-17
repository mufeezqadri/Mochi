#!/usr/bin/env bash
# Builds the Swift package and wraps the binary in build/Notch.app, together
# with the MediaRemote adapter (universal now playing):
#
#   Contents/Frameworks/MediaRemoteAdapter.framework        loaded by /usr/bin/perl, never linked
#   Contents/Resources/mediaremote-adapter/mediaremote-adapter.pl
#   Contents/Resources/mediaremote-adapter/LICENSE, VERSION (BSD-3-Clause notice)
#
# Usage: scripts/bundle.sh [debug|release]
#   NOTCH_SCRATCH_PATH=<dir>  use a different SwiftPM scratch path (default .build)
#   NOTCH_SKIP_ADAPTER=1      leave the adapter out (Notch falls back to AppleScript)
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-debug}"
SCRATCH="${NOTCH_SCRATCH_PATH:-.build}"
swift build -c "$CONFIG" --scratch-path "$SCRATCH"
BIN_DIR="$(swift build -c "$CONFIG" --scratch-path "$SCRATCH" --show-bin-path)"

APP="build/Notch.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Notch" "$APP/Contents/MacOS/Notch"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# App icon (regenerate with: swift scripts/make_icon.swift Resources).
if [[ -f Resources/AppIcon.icns ]]; then
    cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
else
    echo "warning: Resources/AppIcon.icns missing; the app will use the generic icon" >&2
fi

# MediaRemote adapter. A failure here must not break the app build: without
# the adapter Notch still works through AppleScript (Music and Spotify).
ADAPTER_SRC="Vendor/mediaremote-adapter"
ADAPTER_OUT="$SCRATCH/mediaremote-adapter"
if [[ "${NOTCH_SKIP_ADAPTER:-0}" != "1" ]] && "$ADAPTER_SRC/build.sh" "$ADAPTER_OUT"; then
    mkdir -p "$APP/Contents/Frameworks" "$APP/Contents/Resources/mediaremote-adapter"
    # -R keeps the framework's symlinks (Versions/Current) intact.
    cp -R "$ADAPTER_OUT/MediaRemoteAdapter.framework" "$APP/Contents/Frameworks/"
    cp "$ADAPTER_SRC/bin/mediaremote-adapter.pl" "$ADAPTER_SRC/LICENSE" "$ADAPTER_SRC/VERSION" \
        "$APP/Contents/Resources/mediaremote-adapter/"
    codesign --force --sign - "$APP/Contents/Frameworks/MediaRemoteAdapter.framework" >/dev/null
else
    echo "warning: MediaRemote adapter not bundled; now playing is limited to Music and Spotify" >&2
fi

codesign --force --sign - "$APP" >/dev/null

echo "Built $APP ($CONFIG)"
