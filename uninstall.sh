#!/bin/sh
# Entfernt Notchbeacon: beendet die App, nimmt die Hooks aus Claude Code und den anderen Coding-KIs und löscht die App.
# Einstellungen, Protokoll und Mitschnitte bleiben liegen – die Pfade stehen am Ende.
APP=/Applications/Notchbeacon.app
[ -d "$APP" ] && { osascript -e 'quit app "Notchbeacon"' 2>/dev/null || true; }
sleep 1
if [ -x "$APP/Contents/MacOS/Notchbeacon" ]; then
    # Alles in einem Aufruf: Eine ältere Notchbeacon-Fassung kennt nur den ersten Schalter und übergeht den Rest.
    "$APP/Contents/MacOS/Notchbeacon" --disconnect-claude --disconnect-codex --disconnect-copilot --disconnect-grok --disconnect-antigravity \
        || echo "Hinweis: Hooks aus der oben genannten Datei bitte von Hand entfernen."
fi
rm -rf "$APP"
cat <<'TXT'
Notchbeacon ist entfernt. Liegen geblieben (bei Bedarf selbst löschen):
  ~/Library/Application Support/Notchbeacon      Hook-Skripte, Filterregeln, Spotify-Anmeldung
  ~/Library/Logs/Notchbeacon.log           Protokoll (dazu Notchbeacon.log.1)
  ~/.claude/settings.json.vor-notchbeacon        Sicherung von vor dem Verbinden
  ~/Documents/Notchbeacon Mitschnitte            deine Aufnahmen
  Einstellungen:  defaults delete local.notchbeacon.app
  Zertifikat „Notchbeacon Dev“ in der Schlüsselbundverwaltung (Anmeldung)
TXT
