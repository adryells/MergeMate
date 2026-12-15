#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="$PWD/build/MergeMate.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/modules"
swift build -c release "$@"
bin=$(swift build -c release "$@" --show-bin-path)
cp "$bin/MergeMate" "$app/Contents/MacOS/MergeMate"
strip -S -x "$app/Contents/MacOS/MergeMate"
mkdir -p "$app/Contents/Helpers" build/bin
cp "$bin/mergemate-cli" "$app/Contents/Helpers/mergemate"
strip -S -x "$app/Contents/Helpers/mergemate"
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$app/Contents/Helpers/mergemate"
cp "$app/Contents/Helpers/mergemate" build/bin/mergemate
cp docs/MergeMate.icns "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>MergeMate</string>
<key>CFBundleIdentifier</key><string>local.ghpainel.monitor</string>
<key>CFBundleName</key><string>MergeMate</string>
<key>CFBundleIconFile</key><string>MergeMate.icns</string>
<key>CFBundleVersion</key><string>60</string>
<key>CFBundleShortVersionString</key><string>0.6.0</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
 codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$app"
else
 codesign --force --sign - "$app"
fi
codesign --verify --strict --deep "$app"
