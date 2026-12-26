#!/bin/sh
# Entfernt Lotse: beendet die App, nimmt die Hooks aus Claude Code und den anderen Coding-KIs und löscht die App.
# Einstellungen, Protokoll und Mitschnitte bleiben liegen – die Pfade stehen am Ende.
APP=/Applications/Lotse.app
osascript -e 'quit app "Lotse"' 2>/dev/null || true
sleep 1
if [ -x "$APP/Contents/MacOS/Lotse" ]; then
    # Alles in einem Aufruf: Eine ältere Lotse-Fassung kennt nur den ersten Schalter und übergeht den Rest.
    "$APP/Contents/MacOS/Lotse" --disconnect-claude --disconnect-codex --disconnect-copilot --disconnect-grok --disconnect-antigravity \
        || echo "Hinweis: Hooks aus der oben genannten Datei bitte von Hand entfernen."
fi
rm -rf "$APP"
cat <<'TXT'
Lotse ist entfernt. Liegen geblieben (bei Bedarf selbst löschen):
  ~/Library/Application Support/Lotse      Hook-Skripte, Filterregeln, Spotify-Anmeldung
  ~/Library/Logs/Lotse.log, Lotse.log.1    Protokoll
  ~/.claude/settings.json.vor-lotse        Sicherung von vor dem Verbinden
  ~/Documents/Lotse Mitschnitte            deine Aufnahmen
  Einstellungen:  defaults delete local.lotse.app
  Zertifikat „Lotse Dev“ in der Schlüsselbundverwaltung (Anmeldung)
TXT
