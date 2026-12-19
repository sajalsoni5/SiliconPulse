#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
setdir=.build/SiliconPulse.iconset
mkdir -p "$setdir"
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        suffix=""
        if [ "$scale" = 2 ]; then suffix="@2x"; fi
        sips -Z "$((size * scale))" Shared/app_icon.png --out "$setdir/icon_${size}x${size}${suffix}.png" >/dev/null
    done
done
cp "$setdir"/*.png Shared/Assets.xcassets/AppIcon.appiconset/
iconutil -c icns "$setdir" -o Shared/SiliconPulse.icns
