#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash test.sh
bash build.sh "$@"
python3 -B scripts/smoke.py build/bin/mergemate
app=build/MergeMate.app
archive="build/MergeMate-0.6.0-$(uname -m).zip"
ditto -c -k --keepParent --norsrc "$app" "$archive"
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
 : "${SIGN_IDENTITY:?Developer ID Application identity required}"
 xcrun notarytool submit "$archive" --keychain-profile "$NOTARY_PROFILE" --wait
 xcrun stapler staple "$app"
 xcrun stapler validate "$app"
 ditto -c -k --keepParent --norsrc "$app" "$archive"
fi
shasum -a 256 "$archive" > "$archive.sha256"
