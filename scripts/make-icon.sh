#!/bin/bash
# Regenerates Resources/AppIcon.icns from assets/icon.svg. Needs rsvg-convert
# (brew install librsvg). Only needed when the icon changes; the .icns is committed.
set -euo pipefail
cd "$(dirname "$0")/.."

SET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$SET"
for size in 16 32 128 256 512; do
    rsvg-convert -w $size -h $size assets/icon.svg -o "$SET/icon_${size}x${size}.png"
    rsvg-convert -w $((size * 2)) -h $((size * 2)) assets/icon.svg -o "$SET/icon_${size}x${size}@2x.png"
done
iconutil -c icns "$SET" -o Resources/AppIcon.icns
echo "wrote Resources/AppIcon.icns"
