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
#   NOTCH_ARCHS="arm64 x86_64"  architectures to build. Release defaults to both
#                             (a universal binary for Apple silicon and Intel);
#                             debug defaults to this Mac's own, which is faster.
#   NOTCH_LOCAL_SIGN_IDENTITY=<identity or SHA-1>  sign with this certificate
#                             instead of ad-hoc (e.g. a free "Apple Development"
#                             one). An ad-hoc signature changes with every build,
#                             so macOS treats each build as a new app and asks
#                             again for the Keychain (Gemini key) and other
#                             permissions; a real certificate keeps "Always Allow".
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-debug}"
SIGN_ID="${NOTCH_LOCAL_SIGN_IDENTITY:--}"
SCRATCH="${NOTCH_SCRATCH_PATH:-.build}"
if [[ "$CONFIG" == "release" ]]; then
    ARCHS="${NOTCH_ARCHS:-arm64 x86_64}"
else
    ARCHS="${NOTCH_ARCHS:-}"
fi
ARCH_FLAGS=()
for arch in $ARCHS; do ARCH_FLAGS+=(--arch "$arch"); done

# bash 3.2 (macOS) treats an empty array as unbound under `set -u`, hence the ${…+…}.
swift build -c "$CONFIG" --scratch-path "$SCRATCH" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN_DIR="$(swift build -c "$CONFIG" --scratch-path "$SCRATCH" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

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
    codesign --force --sign "$SIGN_ID" "$APP/Contents/Frameworks/MediaRemoteAdapter.framework" >/dev/null
else
    echo "warning: MediaRemote adapter not bundled; now playing is limited to Music and Spotify" >&2
fi

codesign --force --sign "$SIGN_ID" "$APP" >/dev/null

echo "Built $APP ($CONFIG, $(lipo -archs "$APP/Contents/MacOS/Notch"))"
