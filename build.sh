#!/bin/sh
# Baut Notchbeacon.app und installiert sie nach /Applications.  Aufruf: ./build.sh [--no-install]
set -e
cd "$(dirname "$0")"
# Mit eigenem Zertifikat "Notchbeacon Dev" bleiben die macOS-Freigaben über Neubauten erhalten. Ohne es würde ein Update alle
# Freigaben verlieren: dann nicht installieren (vor dem Bau geprüft, damit niemand umsonst wartet). Nur bauen geht weiter.
IDENTITY="Notchbeacon Dev"
if security find-identity -p codesigning | grep -q "$IDENTITY"; then CERT=1; else CERT=0; fi
if [ "$CERT" = 0 ] && [ "$1" != "--no-install" ]; then
    echo "Zertifikat '$IDENTITY' fehlt. Bitte ./install.sh ausführen: Es legt das Zertifikat an und installiert dann." >&2
    exit 1
fi
swift build -c release > build.log 2>&1 || { tail -40 build.log; echo "BUILD FEHLGESCHLAGEN" >&2; exit 1; }
tail -2 build.log
# Außerhalb von „Dokumente" bauen: Dort hängt der Finder dem Paket Attribute an, an denen die Signatur scheitert.
WORK="${TMPDIR:-/tmp}/notchbeacon-build"
APP="$WORK/Notchbeacon.app"
mkdir -p "$WORK"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/Notchbeacon "$APP/Contents/MacOS/Notchbeacon"
# App-Symbol (neu erzeugen: scripts/make-icon.sh)
mkdir -p "$APP/Contents/Resources"
[ -f Resources/Notchbeacon.icns ] && cp Resources/Notchbeacon.icns "$APP/Contents/Resources/Notchbeacon.icns"
[ -f Resources/Termin.wav ] && cp Resources/Termin.wav "$APP/Contents/Resources/Termin.wav"
[ -f Resources/Geist.woff2 ] && cp Resources/Geist.woff2 Resources/Geist-OFL.txt "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Notchbeacon</string>
    <key>CFBundleDisplayName</key><string>Notchbeacon</string>
    <key>CFBundleIdentifier</key><string>local.notchbeacon.app</string>
    <key>CFBundleExecutable</key><string>Notchbeacon</string>
    <key>CFBundleIconFile</key><string>Notchbeacon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSCalendarsFullAccessUsageDescription</key><string>Notchbeacon zeigt deinen nächsten Termin in der Insel.</string>
    <key>NSMicrophoneUsageDescription</key><string>Notchbeacon nimmt beim Mitschnitt eines Calls auch deine Stimme auf.</string>
    <key>NSSpeechRecognitionUsageDescription</key><string>Notchbeacon schreibt deine Mitschnitte auf diesem Mac mit.</string>
    <key>NSLocationUsageDescription</key><string>Notchbeacon rechnet aus, wann du zu einem Termin losgehen musst.</string>
    <key>NSLocationWhenInUseUsageDescription</key><string>Notchbeacon rechnet aus, wann du zu einem Termin losgehen musst.</string>
    <key>NSLocalNetworkUsageDescription</key><string>Notchbeacon findet deine Sonos-Räume im WLAN, um Musik dorthin zu schicken.</string>
    <key>NSAppleEventsUsageDescription</key><string>Notchbeacon zeigt und steuert die Musik in Spotify.</string>
</dict>
</plist>
EOF
# Fortlaufende Nummer aus der Git-Historie: Daran lässt sich ein Update erkennen.
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(git rev-list --count HEAD 2>/dev/null || echo 1)" "$APP/Contents/Info.plist"
# Die Version steht im letzten Tag (v1.2 → 1.2), siehe docs/release.md. Ohne Tag bleibt es bei 1.0.
VERSION=$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null | sed 's/^v//')
[ -z "$VERSION" ] || /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
xattr -cr "$APP"   # Finder-Attribute würden die Signatur verhindern
if [ "$CERT" = 1 ]; then
    codesign --force --sign "$IDENTITY" "$APP"
else
    echo "Hinweis: Zertifikat '$IDENTITY' fehlt – Ad-hoc-Signatur, nur zum Ausprobieren."
    codesign --force --sign - "$APP"
fi
rm -rf build/Notchbeacon.app && mkdir -p build && cp -R "$APP" build/Notchbeacon.app
echo "Gebaut: build/Notchbeacon.app"
if [ "$1" != "--no-install" ]; then
    [ -d /Applications/Notchbeacon.app ] && { osascript -e 'quit app "Notchbeacon"' 2>/dev/null || true; }
    sleep 1
    rm -rf /Applications/Notchbeacon.app
    cp -R "$APP" /Applications/Notchbeacon.app
    echo "Installiert: /Applications/Notchbeacon.app"
    open /Applications/Notchbeacon.app
fi
