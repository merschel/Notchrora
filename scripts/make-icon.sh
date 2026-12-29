#!/bin/sh
# Schreibt Resources/Notchbeacon.icns aus Notchbeacon-Symbol.png (mit Glaslinse) und Notchbeacon-Symbol-klein.png (bis 64 Pixel: nur der Ring, sonst wird es Matsch).
set -e
cd "$(dirname "$0")/.."
SET="$(mktemp -d)/Notchbeacon.iconset"
mkdir -p "$SET"
bild() { if [ "$1" -le 64 ]; then SRC=Resources/Notchbeacon-Symbol-klein.png; else SRC=Resources/Notchbeacon-Symbol.png; fi; sips -z "$1" "$1" "$SRC" --out "$SET/$2.png" >/dev/null; }
for s in 16 32 128 256 512; do
    bild $s "icon_${s}x${s}"
    bild $((s * 2)) "icon_${s}x${s}@2x"
done
iconutil -c icns "$SET" -o Resources/Notchbeacon.icns
echo "Geschrieben: Resources/Notchbeacon.icns"
