#!/bin/sh
# Entfernt Notchbeacon: beendet die App, nimmt die Hooks aus Claude Code und den anderen Coding-KIs und löscht die App.
# Einstellungen, Protokoll und Mitschnitte bleiben liegen – die Pfade stehen am Ende.
# Meldungen in der Sprache des Macs: Deutsch oder Englisch. Von Hand: BEACON_LANG=de|en
case "${BEACON_LANG:-$(defaults read -g AppleLanguages 2>/dev/null | tr -d ' "()\n' | cut -c1-2)}" in de) DE=1 ;; *) DE=0 ;; esac
t() { if [ "$DE" = 1 ]; then printf '%s\n' "$1"; else printf '%s\n' "$2"; fi; }
APP=/Applications/Notchbeacon.app
[ -d "$APP" ] && { osascript -e 'quit app "Notchbeacon"' 2>/dev/null || true; }
sleep 1
if [ -x "$APP/Contents/MacOS/Notchbeacon" ]; then
    # Alles in einem Aufruf: Eine ältere Notchbeacon-Fassung kennt nur den ersten Schalter und übergeht den Rest.
    "$APP/Contents/MacOS/Notchbeacon" --disconnect-claude --disconnect-codex --disconnect-copilot --disconnect-grok --disconnect-antigravity \
        || t "Hinweis: Hooks aus der oben genannten Datei bitte von Hand entfernen." "Note: please remove the hooks from the file named above by hand."
fi
rm -rf "$APP"
if [ "$DE" = 1 ]; then cat <<'TXT'
Notchbeacon ist entfernt. Liegen geblieben (bei Bedarf selbst löschen):
  ~/Library/Application Support/Notchbeacon      Hook-Skripte, Filterregeln, Spotify-Anmeldung
  ~/Library/Logs/Notchbeacon.log           Protokoll (dazu Notchbeacon.log.1)
  ~/.claude/settings.json.vor-notchbeacon        Sicherung von vor dem Verbinden
  ~/Documents/Notchbeacon Mitschnitte            deine Aufnahmen
  Einstellungen:  defaults delete local.notchbeacon.app
  Zertifikat „Notchbeacon Dev“ in der Schlüsselbundverwaltung (Anmeldung)
TXT
else cat <<'TXT'
Notchbeacon has been removed. Left in place (delete yourself if you like):
  ~/Library/Application Support/Notchbeacon      hook scripts, filter rules, Spotify sign-in
  ~/Library/Logs/Notchbeacon.log, Notchbeacon.log.1    log
  ~/.claude/settings.json.vor-notchbeacon        backup from before connecting
  ~/Documents/Notchbeacon Mitschnitte            your recordings
  Settings:  defaults delete local.notchbeacon.app
  Certificate “Notchbeacon Dev” in Keychain Access (login)
TXT
fi
