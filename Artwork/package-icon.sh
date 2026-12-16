#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/NextUp.iconset
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Artwork/NextUp.png --out "build/NextUp.iconset/icon_${size}x${size}.png" >/dev/null
    sips -z "$((size*2))" "$((size*2))" Artwork/NextUp.png --out "build/NextUp.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns build/NextUp.iconset -o NextUp/AppIcon.icns
