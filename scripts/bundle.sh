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
# The app was called Notch before; each NOTCH_* name still works as a fallback.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-debug}"
SIGN_ID="${MOCHI_LOCAL_SIGN_IDENTITY:-${NOTCH_LOCAL_SIGN_IDENTITY:--}}"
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
    codesign --force --sign "$SIGN_ID" "$APP/Contents/Frameworks/MediaRemoteAdapter.framework" >/dev/null
else
    echo "warning: MediaRemote adapter not bundled; now playing is limited to Music and Spotify" >&2
fi

codesign --force --sign "$SIGN_ID" "$APP" >/dev/null

echo "Built $APP ($CONFIG, $(lipo -archs "$APP/Contents/MacOS/Mochi"))"
