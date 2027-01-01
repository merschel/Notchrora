#!/bin/sh
# Draws the app icon (scripts/app-icon.swift) and writes Resources/Notchrora.icns. Up to 64 pixels it uses the simpler drawing.
set -e
cd "$(dirname "$0")/.."
WORK="$(mktemp -d)"
SET="$WORK/Notchrora.iconset"
mkdir -p "$SET"
swiftc -O -parse-as-library scripts/app-icon.swift -o "$WORK/app-icon"
"$WORK/app-icon" Resources
picture() { if [ "$1" -le 64 ]; then SRC=Resources/Notchrora-Symbol-klein.png; else SRC=Resources/Notchrora-Symbol.png; fi; sips -z "$1" "$1" "$SRC" --out "$SET/$2.png" >/dev/null; }
for s in 16 32 128 256 512; do
    # macOS 26 puts pictures of 16 and 32 pixels on a grey tile, whatever their shape. Left out, it scales a larger one down.
    [ "$s" -le 32 ] || picture $s "icon_${s}x${s}"
    picture $((s * 2)) "icon_${s}x${s}@2x"
done
iconutil -c icns "$SET" -o Resources/Notchrora.icns
echo "Resources/Notchrora.icns"
