#!/usr/bin/env bash
# Builds MediaRemoteAdapter.framework from the vendored sources with plain
# clang (mirrors upstream CMakeLists.txt, so CMake is not required).
#
#   Vendor/mediaremote-adapter/build.sh <output-dir>
#
# Produces <output-dir>/MediaRemoteAdapter.framework. Skips the work when the
# framework is already newer than every source file.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="${1:?usage: build.sh <output-dir>}"
NAME="MediaRemoteAdapter"
FW="$OUT/$NAME.framework"
BIN="$FW/Versions/A/$NAME"

if [[ -f "$BIN" ]] && [[ -z "$(find "$HERE/src" "$HERE/include" "$HERE/build.sh" -newer "$BIN" -print -quit)" ]]; then
    exit 0
fi

rm -rf "$FW"
mkdir -p "$FW/Versions/A/Resources"

SOURCES=()
for dir in adapter private utility; do
    for f in "$HERE/src/$dir"/*.m; do SOURCES+=("$f"); done
done

xcrun clang -dynamiclib -fobjc-arc -fvisibility=default -O2 \
    -arch arm64 -arch x86_64 -mmacosx-version-min=11.0 \
    -I "$HERE/include" -I "$HERE/src" \
    -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
    -install_name "@rpath/$NAME.framework/Versions/A/$NAME" \
    -o "$BIN" "${SOURCES[@]}"

cat > "$FW/Versions/A/Resources/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>$NAME</string>
    <key>CFBundleIdentifier</key><string>com.vandenbe.$NAME</string>
    <key>CFBundleName</key><string>$NAME</string>
    <key>CFBundlePackageType</key><string>FMWK</string>
    <key>CFBundleShortVersionString</key><string>0.7.7</string>
    <key>CFBundleVersion</key><string>0.7.7</string>
</dict>
</plist>
PLIST

ln -s A "$FW/Versions/Current"
ln -s "Versions/Current/$NAME" "$FW/$NAME"
ln -s "Versions/Current/Resources" "$FW/Resources"
codesign --force --sign - "$FW" >/dev/null 2>&1
echo "Built $FW"
