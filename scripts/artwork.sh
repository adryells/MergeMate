#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p docs build/frames build/MergeMate.iconset
mkdir -p build/artsrc
for source in Sources/MergeMate/*/*.swift; do
  sed '/^import MateCore$/d' "$source" > "build/artsrc/$(basename "$source")"
done
xcrun swiftc -package-name MergeMate -D ARTWORK -module-cache-path build/modules -parse-as-library Sources/MateCore/*.swift build/artsrc/*.swift scripts/Artwork.swift -o build/artwork
build/artwork
for size in 16 32 128 256 512; do
 sips -z "$size" "$size" docs/icon.png --out "build/MergeMate.iconset/icon_${size}x${size}.png" >/dev/null
 sips -z "$((size*2))" "$((size*2))" docs/icon.png --out "build/MergeMate.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns build/MergeMate.iconset -o docs/MergeMate.icns
ffmpeg -loglevel error -y -framerate 10 -i build/frames/%03d.png -filter_complex 'split[a][b];[a]palettegen[p];[b][p]paletteuse' -loop 0 docs/demo.gif
